#!/usr/bin/env python3
"""Exercise the unchanged public updater on a disposable hosted runner."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from packaged_ui import click_control, continue_local, open_vinyl, query, ready_to_click, wait_for


REPO = 'kingoftheseas56/Colosseum'
OLD = os.environ.get('COLOSSEUM_REHEARSAL_FROM', '1.9.0')
NEW = '1.9.1'
# Independently pin the public installers used to create each prior profile.
PRIOR = {
    '1.9.0': {
        'android': '8ee1a2d9f5193cc764330baa4c8aea91c3d80312becbc96ee24dca9d83f713fc',
        'windows': 'ca2ab967ea1b7dc06e02d3c6446653803384bd9be7b66ec62f2f585f83866971',
        'macos': '6df74ea48634d947abae36375f7d9cbdad936e63a88154cb2e734a7316264e53',
        'deb': 'a8cbc508f0739fc5c609c5f49152b1976ddb4740854f989e51a1978dfe0bd460',
        'appimage': '3199cac4f46d2f858c6befcda4348793bd30b6a7dbc88471204e8e9c51ca00da',
    },
    '1.8.1': {
        'android': '5d18812e679fd314368da95f6916ca177cf765c63ea0f502aff8a724d2c133a1',
        'windows': '55a08b071d0eeacc888cd275542067b024d8c039b8037b4d584d97cc58aebb56',
        'macos': 'eb754e3fed5a7275b879e7d8f1e129cafb2289cf9f3849ff2972868bb4de8e20',
        'deb': '5bd70ed12c8e4d96492f4ce893f9c1bae9e171139d37748c15e07c80630d2a07',
        'appimage': 'a3a9b75e30da65708bd78c2df5b20976239e86ecf6b4511f537b7d460bb3dad0',
    },
    '1.8.0': {
        'android': '4f57bac53518caca178bab94bd5aa899bb7aa4890ec797ae12f874c7fc2a183e',
        'windows': '46bfc17a2463ec95c67112ba220502c1fbb3628b18cd92122f77a5717be621c6',
        'macos': '965f3d109602062a2dcdb716b6c192123f775835626b65f7b7988866a8356c1c',
        'deb': '830739bbbf433968c02c86a2bc8b60b210745fd31ab934b8912c95ee23fa46de',
        'appimage': '413635dc7248eaeb09b3ca142bcc46f8936292be000ae55ba899b58ba9d6a05d',
    },
}
FORMATS = {
    'android': ('Colosseum-Android-{}-arm64-v8a.apk', PRIOR[OLD]['android']),
    'windows': ('Colosseum-{}-setup.exe', PRIOR[OLD]['windows']),
    'macos': ('Colosseum-{}-macOS-arm64.dmg', PRIOR[OLD]['macos']),
    'deb': ('Colosseum-{}-linux-amd64.deb', PRIOR[OLD]['deb']),
    'appimage': ('Colosseum-{}-x86_64.AppImage', PRIOR[OLD]['appimage']),
}


def run(*argv, **kwargs):
    return subprocess.run(argv, check=True, **kwargs)


def need(condition, explanation):
    if not condition:
        raise RuntimeError(explanation)


def sha(path, algorithm='sha256'):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, algorithm).hexdigest()


def require_runner(stage):
    need(os.environ.get('GITHUB_ACTIONS') == 'true'
         and os.environ.get('RUNNER_ENVIRONMENT') == 'github-hosted'
         and stage.is_relative_to(Path(os.environ['RUNNER_TEMP']).resolve()),
         'The release rehearsal requires an isolated GitHub-hosted runner')


def receive_prior(stage, kind):
    template, previous_sha = FORMATS[kind]
    prior = template.format(OLD)
    run('gh', 'release', 'download', f'v{OLD}', '--repo', REPO, '--pattern', prior, '--dir', stage)
    need(sha(stage / prior) == previous_sha, f'Published {OLD} package digest mismatch')


def receive(stage, kind, release_id, source_sha, live):
    need(release_id.isdecimal() and re.fullmatch(r'[a-f0-9]{40}', source_sha), 'Require exact release ID and source')
    stage.mkdir()
    route = 'latest' if live else release_id
    release = json.loads(run('gh', 'api', f'repos/{REPO}/releases/{route}', capture_output=True).stdout)
    need(release['id'] == int(release_id) and release['draft'] == (not live)
         and not release['prerelease'] and release['tag_name'] == f'v{NEW}'
         and release['target_commitish'] == source_sha, 'Unexpected release identity')
    receive_prior(stage, kind)
    if live:
        return
    candidate = FORMATS[kind][0].format(NEW)
    schema = 1 if kind == 'windows' else 2
    manifest = f'colosseum-update-v{schema}.json'
    assets = {a['name']: a for a in release['assets']}
    for name in (manifest, manifest + '.sig', candidate):
        asset = assets[name]
        with (stage / name).open('wb') as stream:
            run('gh', 'api', f'repos/{REPO}/releases/assets/{asset["id"]}',
                '-H', 'Accept: application/octet-stream', stdout=stream)
        need(asset['state'] == 'uploaded' and (stage / name).stat().st_size == asset['size']
             and 'sha256:' + sha(stage / name) == asset['digest'], f'Asset mismatch: {name}')
    key_header = run('gh', 'api', f'repos/{REPO}/contents/native/update/UpdatePublicKey.h?ref={source_sha}',
                     '-H', 'Accept: application/vnd.github.raw+json', capture_output=True).stdout
    key = bytes.fromhex(''.join(re.findall(r'0x([0-9a-fA-F]{2})', key_header.decode())))
    need(len(key) == 32, 'Unexpected release key format')
    keyfile = stage / 'release-public.der'
    keyfile.write_bytes(bytes.fromhex('302a300506032b6570032100') + key)
    openssl = ('C:/Program Files/Git/usr/bin/openssl.exe' if os.name == 'nt' else
               '/opt/homebrew/opt/openssl@3/bin/openssl' if sys.platform == 'darwin' else 'openssl')
    run(openssl, 'pkeyutl', '-verify', '-pubin', '-inkey', keyfile, '-keyform', 'DER', '-rawin',
        '-in', stage / manifest, '-sigfile', stage / (manifest + '.sig'))
    data = json.loads((stage / manifest).read_bytes())
    platform_key = {'android':'android-arm64-apk', 'deb':'linux-x64-deb',
                    'appimage':'linux-x64-appimage', 'macos':'macos-arm64-dmg'}
    artifact = data['installer'] if kind == 'windows' else data['downloads'][platform_key[kind]]
    need(data['schemaVersion'] == schema and data['version'] == NEW and data['tag'] == f'v{NEW}'
         and artifact['asset'] == candidate and artifact['size'] == (stage / candidate).stat().st_size
         and artifact['sha256'] == sha(stage / candidate), 'Package does not match signed manifest')


class InstalledApp:
    def __init__(self, stage):
        tag = f'rehearse-{os.getpid()}'
        self.address = fr'\\.\pipe\{tag}' if os.name == 'nt' else str(stage / 'lanista.sock')
        self.environment = {k: v for k, v in os.environ.items()
                            if not k.startswith(('COLOSSEUM_', 'QT_', 'QML_', 'QTWEBENGINE', 'DYLD_', 'LD_'))
                            and k not in ('GH_TOKEN', 'GITHUB_TOKEN')}
        self.environment.update(COLOSSEUM_APPDATA_TAG=tag, COLOSSEUM_LANISTA_DRIVE='1',
                                COLOSSEUM_LANISTA_PIPE=tag if os.name == 'nt' else self.address)
        if sys.platform == 'linux':
            self.environment.update(XDG_CONFIG_HOME=str(stage / 'config'), XDG_DATA_HOME=str(stage / 'data'),
                                    XDG_CACHE_HOME=str(stage / 'cache'), QT_QPA_PLATFORM='xcb',
                                    LIBGL_ALWAYS_SOFTWARE='1')
        self.stage = stage

    def call(self, name, payload=None):
        request = json.dumps({'seq': 1, 'cmd': name, 'payload': payload or {}}).encode() + b'\n'
        if os.name == 'nt':
            import ctypes
            if not ctypes.windll.kernel32.WaitNamedPipeW(self.address, 200):
                raise FileNotFoundError(self.address)
            with open(self.address, 'r+b', buffering=0) as channel:
                channel.write(request)
                reply = json.loads(channel.readline())
        else:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as channel:
                channel.settimeout(10)
                channel.connect(self.address)
                channel.sendall(request)
                with channel.makefile('rb') as response:
                    reply = json.loads(response.readline())
        need(reply.get('type') == 'reply', str(reply))
        return reply

    def launch(self, executable, label):
        with (self.stage / f'{label}.log').open('wb') as log:
            return subprocess.Popen([executable], cwd=executable.parent, env=self.environment,
                                    stdout=log, stderr=subprocess.STDOUT)

    def quit(self, process, executable):
        if sys.platform == 'darwin':
            # The browser may have focus after the download link opens.
            run('open', '-a', executable.parents[2], timeout=15)
        self.call('ui-keypress', {'key': 'Ctrl+Q'})
        need(process.wait(timeout=45) == 0, 'Application did not quit normally')

    def boot(self):
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            try:
                state = self.call('get-state')
                if (any(window.get('visible') for window in state['windows'])
                        and not query(self.call, 'bootSplash').get('visible')):
                    return state
            except (OSError, RuntimeError, ValueError):
                pass
            time.sleep(0.5)
        raise RuntimeError('Installed application did not boot on the isolated connection')

    def update_page(self, state, version, timeout):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            value = self.call('qml-get', {'object': 'colosseumUpdatePage',
                                         'props': ['automationState', 'automationVersion', 'manualDownloadLabels',
                                                   'primaryLabel']})['props']
            if value['automationState'] == state and value['automationVersion'] == version:
                return value
            time.sleep(0.5)
        raise RuntimeError(f'Expected update state {state} / {version}, found {value}')


def install(kind, package, stage, *, upgrade=False):
    if kind == 'windows':
        root = Path(os.environ['LOCALAPPDATA']) / 'Programs/Colosseum'
        need(root.exists() == upgrade, 'Unexpected Windows installation state')
        run(package, '/S', timeout=240)
        return root / 'native/build-msvc/colosseum.exe'
    if kind == 'deb':
        run('sudo', '-n', 'apt-get', 'install', '-y', '--no-install-recommends', package, timeout=240)
        return Path('/usr/bin/colosseum')
    if kind == 'appimage':
        target = stage / 'Colosseum.AppImage'
        shutil.copy2(package, target)
        target.chmod(0o755)
        return target
    target = stage / 'Colosseum.app'
    mount = stage / ('mount-new' if upgrade else 'mount-prior')
    mount.mkdir()
    run('hdiutil', 'attach', '-readonly', '-nobrowse', '-mountpoint', mount, package, timeout=120)
    try:
        copied = stage / 'temporary-Colosseum.app'
        run('ditto', mount / 'Colosseum.app', copied)
        run('codesign', '--verify', '--deep', '--strict', copied)
        if upgrade:
            target.rename(stage / 'original-Colosseum.app')
        copied.rename(target)
    finally:
        run('hdiutil', 'detach', mount)
    return target / 'Contents/MacOS/colosseum'


def verify_offline_vinyl(stage, kind, executable, environment):
    import wave
    if kind == 'macos':
        runtime = executable.parents[1] / 'Resources/colosseum-runtime'
    elif kind == 'appimage':
        runtime = Path(tempfile.gettempdir()) / ('appimage_extracted_' + sha(executable, 'md5'))
    elif kind == 'deb':
        runtime = Path('/opt/colosseum')
    else:
        runtime = executable.parents[2]
    silence = stage / 'silence.wav'
    with wave.open(str(silence), 'wb') as audio:
        audio.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
        audio.writeframes(bytes(2 * 16000 * 35))
    probe = stage / 'queue.qml'
    template = Path(__file__).with_name('installed-vinyl.qml').read_text(encoding='utf-8')
    probe.write_text(template.replace('__VINYL__', (runtime / 'qml/vinyl').as_uri()).replace(
        '__SILENCE__', silence.as_uri()), encoding='utf-8')
    env = dict(environment, COLOSSEUM_APPDATA_TAG=f'queue-{os.getpid()}', QT_FORCE_STDERR_LOGGING='1',
               QT_LOGGING_TO_CONSOLE='1', QT_QUICK_BACKEND='software')
    log = stage / 'queue.log'
    with log.open('wb') as output:
        run(executable, probe, env=env, cwd=executable.parent, stdout=output, stderr=subprocess.STDOUT, timeout=180)
    text = log.read_text(encoding='utf-8', errors='replace')
    need('INSTALLED_VINYL_OK 1000 1' in text and 'INSTALLED_NEXT true 1 1 1' in text,
         'Vinyl did not restore the queue and use the prepared next track')
    print('PASS installed Vinyl queue restore and prepared track handoff')


def verify_stream_transport(stage, kind, executable):
    if kind == 'deb':
        engine = Path('/opt/colosseum/usr/bin/colosseum-stream')
    elif kind == 'appimage':
        extracted = Path(tempfile.gettempdir()) / ('appimage_extracted_' + sha(executable, 'md5'))
        engine = extracted / 'usr/bin/colosseum-stream'
    else:
        engine = executable.with_name('colosseum-stream' + executable.suffix)
    need(engine.is_file(), f'Missing upgraded streaming engine: {engine}')
    env = os.environ.copy()
    if kind in ('appimage', 'deb'):
        env['LD_LIBRARY_PATH'] = str(engine.parent.parent / 'lib')
    script = Path(__file__).resolve().parents[1] / 'streamengine_peer_interop.py'
    with (stage / 'stream-transport.log').open('w') as report:
        run(sys.executable, script, engine, cwd=stage, env=env, stdout=report, timeout=240)
    print((stage / 'stream-transport.log').read_text(), flush=True)


def probe_packaged_resolver(app, kind, executable, archive, track):
    if kind == 'macos':
        runtime = executable.parents[1] / 'Resources/colosseum-runtime/scripts/vinyl'
    elif kind == 'deb':
        runtime = Path('/opt/colosseum/usr/bin/scripts/vinyl')
    else:
        extracted = Path(tempfile.gettempdir()) / ('appimage_extracted_' + sha(executable, 'md5'))
        runtime = extracted / 'usr/bin/scripts/vinyl'
    video = track.get('videoId', '') if isinstance(track, dict) else ''
    if not re.fullmatch(r'[A-Za-z0-9_-]{11}', video):
        video = 'Zi_XLOBDo_Y'  # Public recording used as a resolver control.
    code = '''
import json, runpy, sys
provider = runpy.run_path(sys.argv[1])
try:
    result = provider['resolve'](sys.argv[2])
    print(json.dumps({'resolved': True, 'audio_only': result['audioOnly']}))
except Exception as error:
    detail = str(error).casefold()
    categories = ('sign in', 'bot', '429', '403', 'requested format', 'timed out',
                  'ssl', 'certificate', 'unavailable', 'yt-dlp runtime')
    print(json.dumps({'resolved': False, 'type': type(error).__name__,
                      'categories': [marker for marker in categories if marker in detail]}))
'''
    environment = app.environment | {'COLOSSEUM_VINYL_RESOLVER_ARCHIVE': str(archive)}
    path = app.stage / 'vinyl-resolver-diagnostic.log'
    try:
        result = subprocess.run([runtime / 'runtime/bin/python3', '-I', '-B', '-c', code,
                                 runtime / 'provider.py', video], env=environment,
                                capture_output=True, text=True, timeout=60)
        path.write_text(f'Video {video}, process exit {result.returncode}\n{result.stdout}')
    except (OSError, subprocess.TimeoutExpired) as failure:
        path.write_text(f'Video {video}, packaged runtime: {type(failure).__name__}\n')


def exercise_vinyl(app, profile, kind, executable):
    if kind == 'macos':
        run('open', '-a', executable.parents[2], timeout=15)
    world = open_vinyl(app.call)
    app.call('ui-keypress', {'key': 'Ctrl+Shift+E'})
    action = 'essentialsAction_yt-dlp'
    wait_for(app.call, action, ready_to_click)
    button = app.call('qml-get', {'object': action, 'props': ['text']})['props']
    need(button.get('text') == 'Install', f'Unexpected Essentials action: {button}')
    action_box = query(app.call, action)
    if not action_box.get('clippedByWindow'):
        app.call('ui-click', {'target': action})
        time.sleep(1)
    button = app.call('qml-get', {'object': action, 'props': ['text', 'enabled']})['props']
    if button.get('text') == 'Install' and button.get('enabled') is True:
        app.call('ui-text-input', {'target': action, 'text': ''})
        button = app.call('qml-get', {'object': action, 'props': ['activeFocus']})['props']
        need(button.get('activeFocus') is True, 'The Essentials install button could not receive keyboard focus')
        app.call('ui-keypress', {'key': 'Space'})
    resolver = profile / 'extensions/yt-dlp'
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline:
        store = app.call('qml-get', {'object': 'extensionsStorePage', 'props': ['installError']})['props']
        if store.get('installError'):
            raise RuntimeError(f'Essentials could not install yt-dlp: {store["installError"]}')
        if (resolver / 'installed.json').is_file():
            current = json.loads((resolver / 'installed.json').read_text())['current']
            checksum = current.get('sha256', '')
            if current.get('id') == 'colosseum.vinyl.ytdlp' and re.fullmatch(r'[a-f0-9]{64}', checksum):
                archive = resolver / f'{checksum}.zip'
                if archive.is_file() and sha(archive) == checksum:
                    break
        time.sleep(0.5)
    else:
        button = app.call('qml-get', {'object': action, 'props': ['text', 'enabled']})['props']
        try:
            capture = app.call('get-state', {'grab': {'target': 'window'}})
            path = Path(capture['grabPath']).resolve(strict=True)
            need(path.is_relative_to(profile.resolve()) and path.suffix == '.png',
                 'The Essentials capture was outside the isolated profile')
            shutil.copyfile(path, app.stage / 'vinyl-essentials.png')
        except (KeyError, OSError, RuntimeError):
            pass
        raise RuntimeError(f'Essentials did not install a verified yt-dlp archive: {button}, geometry: {action_box}')

    app.call('ui-keypress', {'key': 'Escape'})
    search = 'topBarSearch_Vinyl'
    wait_for(app.call, search, ready_to_click)
    app.call('ui-click', {'target': search})
    field = 'searchSurfaceInput'
    title = 'Billie Jean'
    wait_for(app.call, field, ready_to_click)
    app.call('ui-text-input', {'target': field, 'text': title})
    app.call('ui-keypress', {'key': 'Return'})
    deadline = time.monotonic() + 60
    match = {}
    while time.monotonic() < deadline:
        if query(app.call, 'searchTopPresentation').get('visible'):
            tree = app.call('dump-ui', {'root': 'searchTopPresentation', 'maxDepth': 1, 'maxItems': 8})
            card = next((item for item in tree['items'] if item['class'].startswith('VinylItemCard')), None)
            if card:
                match = app.call('qml-get', {'object': card['handle'],
                                             'props': ['presentationKind', 'captionTitle']})['props']
                if (match.get('presentationKind') == 'songs'
                        and match.get('captionTitle', '').casefold().startswith(title.casefold())):
                    break
        time.sleep(0.5)
    else:
        raise RuntimeError(f'Vinyl search did not return the expected song. Rendered top match: {match}')
    wait_for(app.call, 'searchTopResultAction', ready_to_click)
    app.call('ui-click', {'target': 'searchTopResultAction'})
    wait_for(app.call, 'vinylSongPage', lambda value: value.get('visible') is True, timeout=60)
    if ready_to_click(query(app.call, 'vinylSongPlay')):
        app.call('ui-click', {'target': 'vinylSongPlay'})
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline:
        bar = app.call('qml-get', {'object': 'vinylPlayerBar', 'props': ['displayedTitle', 'displayedPosition']})['props']
        if (bar.get('displayedTitle', '').casefold().startswith(title.casefold())
                and bar.get('displayedPosition', 0) > 1):
            return dict(world=world, resolver_version=current['version'], resolver_sha256=checksum,
                        playback_title=bar['displayedTitle'], playback_position=bar['displayedPosition'])
        time.sleep(0.5)
    failed_session = app.call('qml-get', {'object': 'vinylLiveSession',
                                         'props': ['sourceState', 'error', 'playingTrack']})['props']
    probe_packaged_resolver(app, kind, executable, archive, failed_session.pop('playingTrack', None))
    raise RuntimeError(f'The selected Vinyl song did not advance its playhead: {bar}, {failed_session}')


def exercise(stage, kind, live):
    if kind == 'android':
        from rehearse_android_upgrade import exercise_android
        return exercise_android(stage, live)
    template, prior_sha = FORMATS[kind]
    prior = stage / template.format(OLD)
    new = stage / template.format(NEW)
    need(sha(prior) == prior_sha, 'Prior package changed before rehearsal')
    executable = install(kind, prior, stage)
    app = InstalledApp(stage)
    if kind == 'appimage':
        app.environment['APPIMAGE_EXTRACT_AND_RUN'] = '1'
    def installed_version():
        args = ('--appimage-extract-and-run', '--version') if kind == 'appimage' else ('--version',)
        version = subprocess.run([executable, *args], cwd=executable.parent, env=app.environment,
                                 capture_output=True, text=True, timeout=90)
        need(version.returncode == 0, f'Could not read the installed version: {version.stderr.strip()}')
        return version.stdout.strip()
    need(installed_version() == f'Colosseum {OLD}', f'Prior install did not start as {OLD}')
    process = app.launch(executable, 'prior')
    try:
        boot = app.boot()
        profile = Path(boot['appDataRoot'])
        need(profile.name.startswith('Colosseum-dltest-'), 'Unexpected profile')
        continue_local(app.call)
        if live:
            wait_for(app.call, 'colosseumTopbarUpdateBadge', lambda value: value.get('visible') is True, timeout=120)
            target = 'colosseumTopbarUpdateButton'
            click_control(app.call, target, wait_for(app.call, target, ready_to_click))
            wait_for(app.call, 'colosseumUpdatePage', lambda value: value.get('visible') is True)
            offer = app.update_page('Available' if kind == 'windows' else 'ManualUpdateRequired', NEW, 60)
            need(bool(offer['primaryLabel']), 'No update action')
            (stage / 'live-discovery.json').write_text(json.dumps(dict(platform=kind, version=NEW, offer=offer)))
            return
        marker = profile / 'update-rehearsal.json'
        marker.write_text(f'saved by the {OLD} rehearsal profile')
        digest = sha(marker)
        app.quit(process, executable)
        executable = install(kind, new, stage, upgrade=True)
        need(installed_version() == f'Colosseum {NEW}', 'Unexpected installed version')
        if OLD == '1.9.0':
            from packaged_players import seed_recent_media
            ffmpeg = executable.with_name('ffmpeg') if kind == 'macos' else None
            seed_recent_media(stage, profile, ffmpeg=ffmpeg)
        process = app.launch(executable, 'upgraded')
        updated = app.boot()
        need(Path(updated['appDataRoot']) == profile and sha(marker) == digest, 'Profile changed during upgrade')
        wait_for(app.call, 'accountHost', lambda value: not value.get('visible'))
    except BaseException:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=30)
        raise
    finally:
        if live and process.poll() is None:
            process.terminate()
            process.wait(timeout=30)
    receipt = dict(status='PASS', platform_package=kind, prior_sha256=sha(prior), candidate_sha256=sha(new),
                   profile_preserved=True, signed_manifest_verified=True, to=NEW)
    receipt['from'] = OLD
    (stage / 'upgrade-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    try:
        # Keep the AppImage running while its extracted helper is inspected.
        if OLD == '1.9.0':
            from packaged_players import exercise_players
            verify_stream_transport(stage, kind, executable)
            players = exercise_players(app.call, stage)
            (stage / 'cinematic-ui.json').write_text(json.dumps(players, indent=2) + '\n')
        if kind in ('macos', 'deb', 'appimage') and os.environ.get('COLOSSEUM_REHEARSAL_UPDATER_ONLY') != 'true':
            vinyl = exercise_vinyl(app, profile, kind, executable)
            (stage / 'vinyl-playback-receipt.json').write_text(json.dumps(vinyl, indent=2) + '\n')
            app.quit(process, executable)
        elif kind == 'windows':
            app.call('ui-keypress', {'key': 'Ctrl+Q'})
        else:
            app.quit(process, executable)
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=30)
    if OLD == '1.9.0':
        verify_offline_vinyl(stage, kind, executable, app.environment)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('phase', choices=('receive', 'exercise'))
    parser.add_argument('--stage', type=Path, required=True)
    parser.add_argument('--format', choices=FORMATS)
    parser.add_argument('--draft-release-id', default='')
    parser.add_argument('--source-sha', default='')
    parser.add_argument('--live', action='store_true')
    args = parser.parse_args()
    stage = args.stage.resolve()
    require_runner(stage)
    if args.phase == 'receive':
        receive(stage, args.format, args.draft_release_id, args.source_sha, args.live)
    else:
        exercise(stage, args.format, args.live)


if __name__ == '__main__':
    main()
