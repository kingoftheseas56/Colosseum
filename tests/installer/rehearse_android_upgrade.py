"""Exercise the published Android updater against the signed release draft."""
import csv
import io
import json
import os
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ElementTree

from rehearse_release_update import FORMATS, NEW, OLD, need, sha


PACKAGE = 'world.getcolosseum.app'


def adb(*args, timeout=45):
    return subprocess.run(['adb', '-s', os.environ['ANDROID_SERIAL'], *args],
                          check=True, capture_output=True, timeout=timeout).stdout


def shell(*args):
    return adb('shell', *args).decode(errors='replace').strip()


def package_identity():
    info = shell('dumpsys', 'package', PACKAGE)
    fields = {}
    for field in ('versionName', 'versionCode', 'userId', 'dataDir'):
        field_match = re.search(fr'\b{field}=([^\s]+)', info)
        need(field_match, f'Android Package Manager omitted {field}')
        fields[field] = field_match[1]
    return fields


def open_app():
    activity = shell('cmd', 'package', 'resolve-activity', '--brief', PACKAGE).splitlines()[-1]
    need(activity.startswith(PACKAGE + '/'), 'Android did not resolve ColosseumÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢s launcher activity')
    started = adb('shell', 'am', 'start', '-W', '-n', activity, timeout=90).decode(errors='replace')
    need('Status: ok' in started, started)


def screen_nodes(stage, step):
    try:
        response = adb('exec-out', 'uiautomator', 'dump', '--compressed', '/dev/tty', timeout=65)
    except subprocess.TimeoutExpired:
        # The emulator's accessibility dump can stall during Home startup.
        # Clear the abandoned probe so the next poll can request a fresh tree.
        shell('pkill -x uiautomator || true')
        return ()
    start, end = response.find(b'<?xml'), response.rfind(b'</hierarchy>')
    if start < 0 or end < 0:
        return ()
    xml = response[start:end + len(b'</hierarchy>')]
    (stage / f'android-{step}.xml').write_bytes(xml)
    return ElementTree.fromstring(xml).iter('node')


def bounds_of(node):
    bounds = [int(value) for value in re.findall(r'-?\d+', node.get('bounds', ''))]
    if len(bounds) == 4 and bounds[2] > bounds[0] and bounds[3] > bounds[1]:
        return bounds
    return None


def scroll_account_form(nodes):
    username = next((bounds_of(node) for node in nodes
                     if node.get('resource-id', '').endswith('.accountSignInUsername')
                     and bounds_of(node)), None)
    scrollbar = next((bounds_of(node) for node in reversed(nodes)
                      if node.get('scrollable') == 'true'
                      and 'ScrollBar' in node.get('resource-id', '')
                      and bounds_of(node)), None)
    if username and scrollbar:
        x = min(username[2] + 24, scrollbar[0] - 24)
        top, bottom = scrollbar[1], scrollbar[3]
        start, end = top + 4 * (bottom - top) // 5, top + (bottom - top) // 4
        shell('input', 'swipe', str(x), str(start), str(x), str(end), '480')
        return True
    return False


def wait_for_label(stage, step, labels, *, click=False, timeout=90, scroll_account=False):
    deadline = time.monotonic() + timeout
    labels = {label.casefold() for label in labels}
    scrolls = 0
    while time.monotonic() < deadline:
        nodes = list(screen_nodes(stage, step))
        for node in nodes:
            names = {node.get(key, '').split(',', 1)[0].strip().casefold() for key in ('text', 'content-desc')}
            if not labels.intersection(names):
                continue
            if click:
                bounds = bounds_of(node)
                if not bounds:
                    continue
                x, y = (bounds[0] + bounds[2]) // 2, (bounds[1] + bounds[3]) // 2
                shell('input', 'tap', str(x), str(y))
            return
        if scroll_account and scrolls < 3 and scroll_account_form(nodes):
            scrolls += 1
        time.sleep(1)
    raise RuntimeError(f'Android screen did not contain {step}')


def tap_visible_label(stage, step, label):
    # Qt can paint the portrait picker before Android exposes its accessibility tree.
    # Match a whole visible line and tap its actual coordinates in the captured frame.
    deadline = time.monotonic() + 100
    while time.monotonic() < deadline:
        frame = stage / f'android-{step}.png'
        frame.write_bytes(adb('exec-out', 'screencap', '-p'))
        from PIL import Image
        # Convert bright UI lettering on the dark picker to black on white.
        text_frame = stage / f'android-{step}-text.png'
        with Image.open(frame) as source:
            source.convert('L').point(lambda x: 0 if x > 165 else 255).save(text_frame)
        tsv = subprocess.check_output(['tesseract', str(text_frame), 'stdout', '--psm', '11', 'tsv'],
                                      stderr=subprocess.DEVNULL, text=True)
        lines = {}
        for word in csv.DictReader(io.StringIO(tsv), delimiter='\t'):
            if word['level'] == '5' and word['text'].strip():
                lines.setdefault((word['block_num'], word['par_num'], word['line_num']), []).append(word)
        wanted = label.casefold().split()
        matches = []
        for words in lines.values():
            tokens = [w['text'].strip().casefold() for w in words]
            matches.extend(words[i:i+len(wanted)] for i in range(len(words))
                           if tokens[i:i+len(wanted)] == wanted)
        (stage / f'{step}-ocr.log').write_text(tsv)
        if len(matches) == 1:
            word = matches[0][0]
            shell('input', 'tap', str(int(word['left']) + int(word['width']) // 2),
                  str(int(word['top']) + int(word['height']) // 2))
            return
        time.sleep(1)
    raise RuntimeError(f'Could not locate visible {label!r} in {step}')


def apk_view_target(activities, url):
    # Android 12 abbreviates HTTPS paths in logcat. The activity record
    # contains the full intent. Require the exact data field on a VIEW.
    for line in activities.splitlines():
        fields = line.split()
        if 'act=android.intent.action.VIEW' in fields and f'dat={url}' in fields:
            for field in fields:
                if field.startswith('cmp='):
                    return field[4:]
    return None


def vinyl_cards(stage, tab, exclude=()):
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline:
        # VinylItemCard exposes the track title and artist as "Title. Artist".
        labels = {node.get('content-desc', '') for node in screen_nodes(stage, f'vinyl-{tab}-cards')
                  if node.get('package') == PACKAGE and node.get('clickable') == 'true'
                  and re.fullmatch(r'.+\. \S.+', node.get('content-desc', ''))} - set(exclude)
        if len(labels) >= 3:
            (stage / f'android-vinyl-{tab}.png').write_bytes(adb('exec-out', 'screencap', '-p'))
            return sorted(labels)
        time.sleep(2)
    raise RuntimeError(f'Android Vinyl {tab} did not expose three track cards')


def exercise_android(stage: Path, live: bool):
    serial = os.environ.get('ANDROID_SERIAL', '')
    need(bool(re.fullmatch(r'emulator-\d+', serial)) and shell('getprop', 'ro.kernel.qemu') == '1',
         'The Android rehearsal is for one disposable emulator')
    adb('root')
    adb('wait-for-device')
    need(shell('id', '-u') == '0', 'Emulator image does not allow isolated fixture setup')
    need('arm64-v8a' in shell('getprop', 'ro.product.cpu.abilist').split(','),
         'Emulator cannot run the shipped ARM64 APK')
    template, prior_digest = FORMATS['android']
    old, new = stage / template.format(OLD), stage / template.format(NEW)
    need(sha(old) == prior_digest, 'Android baseline digest mismatch')
    try:
        shell('wm', 'size', '720x1280')
        shell('wm', 'density', '220')
        adb('install', '-g', old, timeout=180)
        before = package_identity()
        need(before['versionName'] == OLD, 'Android did not install the public baseline')
        open_app()
        wait_for_label(stage, 'continue-locally', ('Continue without an account', 'Continue without account'),
                       click=True, scroll_account=True, timeout=150)
        sentinel = before['dataDir'] + '/files/colosseum-update-rehearsal'
        need(sentinel == f'/data/user/0/{PACKAGE}/files/colosseum-update-rehearsal',
             'Unexpected Android profile directory')
        marker = f'existing-profile-{OLD}'
        shell(f'mkdir -p {before["dataDir"]}/files && echo {marker} > {sentinel}')
        if live:
            wait_for_label(stage, 'home', ('Open Colosseum taskbar', 'Update available', 'Updates'), timeout=150)
            labels = {n.get('content-desc', '') for n in screen_nodes(stage, 'home-layout')}
            if 'Open Colosseum taskbar' in labels and not labels.intersection({'Update available', 'Updates'}):
                wait_for_label(stage, 'taskbar', ('Open Colosseum taskbar',), click=True)
            # Both 1.8 releases expose the live offer in the accessibility tree.
            # The portrait row can move even when the screen size is unchanged.
            wait_for_label(stage, 'update-badge', ('Update available',), click=True)
            try:
                wait_for_label(stage, 'download-apk', ('Download APK',), click=True, timeout=12)
            except RuntimeError:
                tap_visible_label(stage, 'download-apk', 'Download APK')
            url = f'https://github.com/kingoftheseas56/Colosseum/releases/download/v{NEW}/{new.name}'
            deadline = time.monotonic() + 45
            while not (target := apk_view_target(shell('dumpsys', 'activity', 'activities'), url)):
                need(time.monotonic() < deadline, 'Update button did not open the published APK')
                time.sleep(0.25)
            (stage / 'live-discovery.json').write_text(json.dumps(
                dict(platform='android', version=NEW, url=url, target=target)))
            return
        adb('install', '-r', new, timeout=180)
        after = package_identity()
        need(after['versionName'] == NEW and int(after['versionCode']) > int(before['versionCode'])
             and after['userId'] == before['userId'] and after['dataDir'] == before['dataDir']
             and shell('cat', sentinel) == marker, 'Android update did not preserve the installed profile')
        if OLD == '1.9.0':
            from android_package_media import exercise
            exercise(stage, NEW)
            need(shell('cat', sentinel) == marker, 'Android media checks lost the prior profile')
        open_app()
        # The new app follows device rotation. On a narrow portrait Home,
        # Updates is a utility inside the taskbar rather than a top-bar item.
        wait_for_label(stage, 'updated-home', ('Open Colosseum taskbar', 'Updates', 'Update available'), timeout=210)
        (stage / 'upgrade-receipt.json').write_text(json.dumps({
            'status': 'PASS', 'platform_package': 'android', 'from': OLD, 'to': NEW,
            'prior_sha256': prior_digest, 'candidate_sha256': sha(new),
            'profile_preserved': True, 'signed_manifest_verified': True, 'environment': 'Android emulator',
        }, indent=2) + '\n')
        if os.environ.get('COLOSSEUM_REHEARSAL_UPDATER_ONLY') == 'true':
            return
        wait_for_label(stage, 'vinyl', ('Vinyl',), click=True)
        # The shared tab strip is keyboard-navigable and has no labelled
        # accessibility nodes for its pills in the candidate.
        for _ in range(3):
            if any(node.get('content-desc') == 'Choose category'
                   for node in screen_nodes(stage, 'vinyl-discover-entry')):
                break
            shell('input', 'keyevent', 'KEYCODE_DPAD_RIGHT')
        wait_for_label(stage, 'vinyl-discover', ('Choose category',), timeout=20)
        discover = vinyl_cards(stage, 'discover')
        shell('input', 'keyevent', 'KEYCODE_DPAD_RIGHT')
        explore = vinyl_cards(stage, 'explore', exclude=discover)
        (stage / 'vinyl-catalogue-receipt.json').write_text(json.dumps({
            'discover': discover, 'explore': explore,
        }, indent=2) + '\n')
    finally:
        runtime = f'/data/user/0/{PACKAGE}/code_cache/vinyl-runtime'
        (stage / 'android-runtime-abi.log').write_text(
            shell('getprop', 'ro.product.cpu.abilist') + '\n' +
            shell(f'if [ -d {runtime} ]; then find {runtime} -maxdepth 2 -name .ready; fi') + '\n')
        (stage / 'android-screen.png').write_bytes(adb('exec-out', 'screencap', '-p'))
        (stage / 'android-device.log').write_bytes(adb('logcat', '-d'))
