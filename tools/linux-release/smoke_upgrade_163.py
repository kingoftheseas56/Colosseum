#!/usr/bin/env python3
"""Test manual package replacement on a disposable Linux runner, without live credentials."""
import argparse
import json
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / 'tests/installer'))
from packaged_ui import continue_local, query, ready_to_click, wait_for
from rehearse_release_update import InstalledApp, install, need, sha

OLD, NEW = '1.6.1', '1.6.3'
SOURCE = 'e8312689e0adeb0dee57e0ee8089fd7308b53940'
BASELINE = {
    'deb': ('Colosseum-1.6.1-linux-amd64.deb', '7e04c1bafc8816fda33f0be2309431bdc4174ef9c242839059f7e9d94b453cc8'),
    'appimage': ('Colosseum-1.6.1-x86_64.AppImage', '7b61dca0606d4bc5545681900c76110a4b2678ce5d67323da670f323967a67c6'),
}


def version(app, executable, expected):
    result = subprocess.run([executable, '--version'], cwd=executable.parent,
                            env=app.environment, text=True, capture_output=True, timeout=90, check=True)
    need(result.stdout.strip() == f'Colosseum {expected}', f'Unexpected binary version: {result.stdout!r}')
    return result.stdout.strip()


def snapshot(app, output):
    subprocess.run(['import', '-window', 'root', str(output)], check=True, env=app.environment, timeout=20)
    need(output.stat().st_size > 1024, 'Screenshot missing or invalid')


def with_app(app, executable, label, fn):
    process = app.launch(executable, label)
    try:
        state = app.boot()
        need(process.poll() is None, f'{label} app no longer running')
        result = fn(state)
        app.quit(process, executable)
        return result
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=12)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=12)


def test(kind, candidate, expected_hash, evidence, receipt):
    name, baseline_hash = BASELINE[kind]
    prior = evidence / name
    subprocess.run(['curl', '--fail', '--location', '--retry', '3', '--max-time', '300', '-o', str(prior),
                    'https://github.com/kingoftheseas56/Colosseum/releases/download/v1.6.1/' + name], check=True)
    try:
        need(sha(prior) == baseline_hash, 'Public 1.6.1 digest mismatch')
        need(sha(candidate) == expected_hash, 'Candidate digest mismatch')
        receipt['baseline'] = {'file': name, 'sha256': baseline_hash, 'bytes': prior.stat().st_size}
        receipt['candidate'] = {'file': candidate.name, 'sha256': expected_hash, 'bytes': candidate.stat().st_size}
        if kind == 'deb':
            for k, expect in (('Version', NEW), ('Architecture', 'amd64')):
                value = subprocess.check_output(['dpkg-deb', '-f', candidate, k], text=True).strip()
                need(value == expect, f'DEB {k} mismatch: {value!r}')
        else:
            with candidate.open('rb') as stream:
                header = stream.read(20)
            need(header[:5] == b'\x7fELF\x02' and header[8:11] == b'AI\x02'
                 and int.from_bytes(header[18:20], 'little') == 62, 'Not a type-2 x86-64 AppImage')

        with tempfile.TemporaryDirectory(prefix='c163-', dir='/tmp') as path:
            stage = Path(path)
            app = InstalledApp(stage)
            if kind == 'appimage':
                app.environment['APPIMAGE_EXTRACT_AND_RUN'] = '1'
            executable = install(kind, prior, stage)
            receipt['version_before'] = version(app, executable, OLD)

            def seed(state):
                profile = Path(state['appDataRoot']).resolve()
                need(profile.is_relative_to(stage / 'data'), 'Baseline used a non-disposable profile')
                continue_local(app.call)
                wait_for(app.call, 'colosseumTopbarAccountButton', ready_to_click, timeout=40)
                snapshot(app, evidence / '01-baseline-local.png')
                marker = profile / 'release-qualification-sentinel.json'
                marker.write_text('{"state":"created before the manual 1.6.1 to 1.6.3 upgrade"}\n')
                receipt['persisted_app_state'] = '1.6.1 onboarding completed in local-only mode'
                return profile, marker, sha(marker)

            profile, marker, marker_hash = with_app(app, executable, 'upgrade-baseline', seed)
            (evidence / 'baseline.log').write_bytes((stage / 'upgrade-baseline.log').read_bytes())
            executable = install(kind, candidate, stage, upgrade=True)
            receipt['version_after'] = version(app, executable, NEW)

            def upgraded(state):
                need(Path(state['appDataRoot']).resolve() == profile, 'App changed the profile root')
                need(sha(marker) == marker_hash, 'Sentinel file was altered by the upgrade')
                need(not query(app.call, 'accountHost').get('visible'), '1.6.1 onboarding state not restored')
                wait_for(app.call, 'colosseumTopbarAccountButton', ready_to_click, timeout=40)
                snapshot(app, evidence / '02-upgraded-local.png')
                receipt['upgrade'] = 'PASS: same profile, unchanged sentinel and actual local-only onboarding state retained'
                receipt['sign_in'] = 'Account button present'
                app.call('ui-click', {'target':'colosseumTopbarAccountButton'})
                wait_for(app.call, 'accountFlyout', lambda state: state.get('visible') is True, timeout=20)
                wait_for(app.call, 'accountFlyoutSessionAction', ready_to_click, timeout=20)
                receipt['sign_in'] = 'Local account flyout presented Sign in'
                app.call('ui-click', {'target':'accountFlyoutSessionAction'})
                for item in ('accountSignIn', 'accountSignInUsername', 'accountSignInPassword'):
                    wait_for(app.call, item, lambda state: state.get('visible') is True, timeout=20)
                submit = app.call('qml-get', {'object':'accountSignInSubmit','props':['visible','enabled']})['props']
                need(submit.get('visible') is True, 'Sign-in submit button missing')
                snapshot(app, evidence / '03-sign-in.png')
                receipt['sign_in'] = 'PASS: form and username/password fields and submit control rendered; nothing submitted'

            try:
                with_app(app, executable, 'upgrade-candidate', upgraded)
            finally:
                (evidence / 'candidate.log').write_bytes((stage / 'upgrade-candidate.log').read_bytes())
    finally:
        prior.unlink(missing_ok=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('kind', choices=tuple(BASELINE))
    ap.add_argument('candidate', type=Path)
    ap.add_argument('digest')
    ap.add_argument('evidence', type=Path)
    a = ap.parse_args()
    evidence = a.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    receipt = dict(status='FAIL', application_source_commit=SOURCE, format=a.kind,
                   os_release=Path('/etc/os-release').read_text(), machine=platform.machine(),
                   profile_scope='Local-only onboarding plus sentinel; no large or Vinyl-history fixture and no authentication submission',
                   upgrade_mode='manual apt installation' if a.kind == 'deb' else 'manual file replacement, extract-and-run')
    try:
        test(a.kind, a.candidate.resolve(), a.digest, evidence, receipt)
        receipt['status'] = 'PASS'
    except Exception as exc:
        receipt['error'] = str(exc)
    output = json.dumps(receipt, indent=2) + '\n'
    (evidence / 'upgrade-receipt.json').write_text(output)
    print(output)
    return 0 if receipt['status'] == 'PASS' else 1


if __name__ == '__main__':
    raise SystemExit(main())
