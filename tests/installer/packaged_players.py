"""Exercise the installed comic and video players after upgrading a disposable desktop profile."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time
import zipfile

from packaged_ui import click_control, query, ready_to_click, wait_for


def seed_recent_media(stage, profile, *, ffmpeg=None):
    """Give Open Media a recent comic and a short silent clip in the isolated upgrade profile."""
    archive = stage / 'four-pages.cbz'
    tests = Path(__file__).resolve().parents[1]
    page = tests / 'cinematic-page.png'
    clip = tests / 'lanista_capture/assets/Colosseum.mp4'
    if not clip.is_file():
        raise FileNotFoundError(clip)
    if ffmpeg:
        # Give the Mac VM time to present the first frame and receive the
        # native click. Remux the same audio and video without re-encoding.
        longer = stage / 'local-clip.mp4'
        subprocess.run([ffmpeg, '-nostdin', '-v', 'error', '-stream_loop', '5', '-i', clip,
                        '-c', 'copy', '-y', longer], check=True, timeout=30)
        clip = longer
    with zipfile.ZipFile(archive, 'w') as book:
        for number in range(1, 5):
            book.write(page, f'{number}.png')
    directory = profile / 'vault'
    directory.mkdir(exist_ok=True)
    entry = dict(path=archive.resolve().as_posix(), title='Four pages', kind='comic', vaultId='vault:local-qa')
    video = dict(path=clip.as_posix(), title='Local clip', kind='video', vaultId='vault:video-qa')
    (directory / 'open-recent.json').write_text(json.dumps({'items': [entry, video]}), encoding='utf8')


def exercise_players(call, stage):
    player = 'vaultCinematicPlayer'

    def focus(name):
        call('ui-text-input', {'target': name, 'text': ''})

    def key(sequence):
        call('ui-keypress', {'key': sequence})

    def state(name, props, ready, timeout=60):
        start = time.monotonic()
        deadline = start + timeout
        last = None
        while time.monotonic() < deadline:
            info = call('qml-get', {'object': name, 'props': props})['props']
            if name == 'player' and info != last:
                print(f'Video at {time.monotonic() - start:.2f}s: {info}', flush=True)
                last = info
            if ready(info):
                return info
            time.sleep(0.25)
        if name == 'player':
            frame('video-timeout')
        raise RuntimeError(f'No expected transition in {name}: {info}')

    def frame(label):
        response = call('ping', {'grab': {'target': 'window'}})
        shutil.copyfile(response['grabPath'], stage / f'cinematic-{label}.png')

    def activate_button(name):
        control = wait_for(call, name, ready_to_click)
        if sys.platform != 'darwin':
            click_control(call, name, control)
            return
        # The hosted Mac can acknowledge a synthesized click without delivering
        # it to the player. Use the visible button's own keyboard action.
        children = call('dump-ui', {'root': name, 'maxDepth': 1})['items']
        action, = (child for child in children if child['visible'] and 'KeyboardAction' in child['class'])
        focus(action['handle'])
        state(action['handle'], ['activeFocus'], lambda s: s['activeFocus'], timeout=3)
        key('Return')

    def recent(row):
        # The disclosure arrow is optional. Use the dock action's keyboard menu on all desktops.
        if not ready_to_click(query(call, 'dockShortcut_media')):
            wait_for(call, 'taskbarToggleAction', ready_to_click)
            focus('taskbarToggleAction')
            key('Return')
        wait_for(call, 'dockShortcut_media', ready_to_click)
        time.sleep(0.6)
        focus('dockShortcut_media')
        key('Shift+F10')
        wait_for(call, f'openRecentRow_{row}', ready_to_click)
        # OpenRecentPanel puts keyboard focus on the first available row.
        time.sleep(0.3)
        for _ in range(row):
            key('Tab')
        key('Return')

    recent(0)
    reader = 'comicReaderShell'
    wait_for(call, reader, ready_to_click)
    opened = state(reader, ['seriesId', 'pageCount', 'cinematicAvailable', 'currentPage'],
                   lambda s: s['pageCount'] == 4 and s['cinematicAvailable'])
    wait_for(call, 'readerCommand_cinematic', ready_to_click)
    # The named command holds both its artwork and its interactive keyboard area.
    controls = call('dump-ui', {'root': 'readerCommand_cinematic', 'maxDepth': 1})['items']
    action, = (item for item in controls if 'ComicReaderKeyboardArea' in item['class'] and item['visible'])
    focus(action['handle'])
    key('Return')
    wait_for(call, player, ready_to_click)
    props = ['loaded', 'opening', 'playing', 'paused', 'elapsed', 'index', 'progressId', 'leftToRight',
             'current', 'spread', 'pull', 'flipTo', 'artReady']
    playing = state(player, props, lambda s: s['loaded'] and s['opening'] <= 0 and s['playing'], timeout=180)
    if not opened['seriesId'].startswith('vault:') or playing['progressId'] != 'cinematic:' + opened['seriesId']:
        raise RuntimeError('Cinematic Reading must keep its own progress for the same archive')
    state(player, props, lambda s: s['elapsed'] != playing['elapsed'] or s['index'] != playing['index'])
    frame('playing')
    key('Space')
    paused = state(player, props, lambda s: s['paused'] and s['pull'] == 1 and s['artReady'])
    time.sleep(0.45)
    frame('paused')
    key('Right' if paused['leftToRight'] else 'Left')
    advanced = state(player, props, lambda s: s['paused'] and s['flipTo'] < 0 and s['spread'] > paused['spread']
                     and s['current'] > paused['current'] and s['artReady'])
    time.sleep(0.45)
    frame('spread')
    key('Space')
    resumed = state(player, props, lambda s: s['playing'] and not s['paused'] and s['pull'] == 0
                    and (s['elapsed'] != advanced['elapsed'] or s['index'] != advanced['index']))
    key('Escape')
    wait_for(call, player, lambda s: not s.get('visible'))
    print('PASS installed Cinematic Reading: opened, advanced, paused, turned a page, resumed and exited')
    # Enter PiP as soon as the first frames decode.
    recent(1)
    wait_for(call, 'player', ready_to_click)
    video = ['playerReady', 'playbackStarted', 'playbackPosition', 'pipMode', 'decodedWidth', 'decodedHeight',
             'width', 'height', 'nativeX11Video', 'starting', 'fileReady', 'errored', 'playbackDuration']
    full = state('player', video, lambda s: s['playerReady'] and s['playbackStarted'] and not s['pipMode'])
    if (full['decodedWidth'], full['decodedHeight']) != (1280, 720):
        raise RuntimeError(f'Unexpected fixture dimensions: {full}')
    if sys.platform == 'darwin':
        frame('video-start')
    activate_button('playerPipButton')
    state('player', video, lambda s: s['pipMode'], timeout=6)
    wait_for(call, 'playerPipOverlay', ready_to_click)
    mini = state('player', video, lambda s: s['pipMode'] and s['playerReady'])
    moving = state('player', video, lambda s: s['pipMode'] and s['playerReady']
                   and s['playbackPosition'] > mini['playbackPosition'] + 0.3, timeout=6)
    if not (0 < moving['width'] <= 420 and moving['width'] < full['width'] and
            moving['height'] < full['height'] and abs(moving['height'] - moving['width'] * 9 / 16) <= 1):
        raise RuntimeError(f'Video did not shrink to a 16:9 mini player: {moving}')
    frame('mini')
    print('PASS installed picture-in-picture: decoded video continued playing inside Colosseum')
    # The native video window can hold keyboard focus on X11. Close the player
    # through its own control before sending the quit shortcut to the shell.
    overlay = 'playerPipOverlay'
    if not call('qml-get', {'object': overlay, 'props': ['showActions']})['props']['showActions']:
        click_control(call, overlay, query(call, overlay))
        state(overlay, ['showActions'], lambda s: s['showActions'], timeout=5)
    controls = call('dump-ui', {'root': overlay, 'maxDepth': 1})['items']
    close, = (item for item in controls if 'RoundButton' in item['class'] and item['visible']
              and call('qml-get', {'object': item['handle'], 'props': ['actionLabel']})['props']['actionLabel'] == 'Close')
    activate_button(close['handle'])
    wait_for(call, 'player', lambda s: not s.get('visible'), timeout=10)
    print('PASS installed mini player closed')
    return dict(reader=opened, playing=playing, paused=paused, advanced=advanced, resumed=resumed,
                full=full, mini=mini, moving=moving, miniClosed=True)
