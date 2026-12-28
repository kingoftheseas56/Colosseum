"""Run a Feria UI journey and require the application to exit cleanly."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scenario', nargs='?', default='tests/lanista_scenarios/feria_browser_entry.json')
    parser.add_argument('--focus-window', choices=['feriaDesktopHost', 'feriaDeveloperTools'],
                        help='Require this window to have focus when sending Ctrl+Q')
    args = parser.parse_args()
    source = root / args.scenario
    journey = json.loads(source.read_text(encoding='utf-8-sig'))
    # Offscreen windows do not reliably receive the launcher's WM_CLOSE.
    # Quit through the shell, leaving time for WebEngine and the app to drain.
    payload = {'key': 'Ctrl+Q'}
    if args.focus_window:
        payload['focusWindow'] = args.focus_window
    journey['steps'].append({
        'cmd': 'ui-keypress', 'label': 'Quit through the application',
        'payload': payload,
        'expect': [{'path': 'pressed', 'op': '==', 'value': 'Ctrl+Q'}],
    })
    journey['steps'].extend({'presentation_wait_ms': 20000, 'label': 'Allow clean shutdown'}
                            for _ in range(3))
    env = os.environ.copy()
    env.pop('COLOSSEUM_DEV', None)
    env['QT_QPA_PLATFORM'] = 'offscreen'
    env['QT_FORCE_STDERR_LOGGING'] = '1'
    build = root / 'native/build-msvc'
    with TemporaryDirectory(prefix='feria-shutdown-') as tmp:
        scenario = Path(tmp) / source.name
        scenario.write_text(json.dumps(journey), encoding='utf-8')
        result = subprocess.run(
            [str(build / 'lanista.exe'), 'session', 'run', str(scenario),
             '--exe', str(build / 'colosseum-developer.exe'), '--qml', str(root / 'qml/Main.qml'),
             '--drive', '--ready-ms', '240000', '--timings'],
            cwd=root, env=env, capture_output=True, text=True, encoding='utf-8',
            errors='replace', timeout=600)
    print(result.stdout, end='')
    print(result.stderr, end='', file=sys.stderr)
    match = re.search(r'\(manifest: (.+?/session\.json)\)', result.stdout)
    if result.returncode or not match:
        return 1
    manifest = json.loads((root / match[1]).read_text(encoding='utf-8'))
    log = (root / manifest['stderrPath']).read_text(encoding='utf-8', errors='replace')
    clean = (manifest['killReason'] == 'graceful'
             and manifest['exitCode'] == 0 and not manifest['crashed']
             and '[quit] Feria drained' in log
             and 'QSqlDatabase requires a QCoreApplication' not in log)
    print('SHUTDOWN', 'PASS' if clean else 'FAIL',
          manifest['killReason'], 'exitCode=' + str(manifest['exitCode']))
    return 0 if clean else 1


if __name__ == '__main__':
    sys.exit(main())
