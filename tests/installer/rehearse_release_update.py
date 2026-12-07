#!/usr/bin/env python3
"""Exercise the unchanged public updater on a disposable hosted runner."""

import argparse
import base64
from contextlib import contextmanager
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

from packaged_ui import continue_local, open_vinyl, query, ready_to_click, wait_for


REPO = 'kingoftheseas56/Colosseum'
OLD, NEW = '1.6.0', '1.6.1'
FORMATS = {
    'android': ('Colosseum-Android-{}-arm64-v8a.apk', '209af86a01e2809ceaa03144ac19a0dfb14a722130c1849df3ec6dc658d025b1'),
    'windows': ('Colosseum-{}-setup.exe', 'e6185f0856f9dfbbf7119dba231d2d37d192daf553307f155aeb87d3087e0b63'),
    'macos': ('Colosseum-{}-macOS-arm64.dmg', 'b958a714d0074be11c145a9fbdb181dc74d31a00e8cd4fc816e927203284126b'),
    'deb': ('Colosseum-{}-linux-amd64.deb', 'cf67b8e6c9d20175fa09ba96b43fc3e7bc6ec2713fb2920f904a2e5c44f0f8cd'),
    'appimage': ('Colosseum-{}-x86_64.AppImage', '8fb355c5fdefb220b4aab7ae45e84ed6f829eac591bce3765713da5e179346ec'),
}
MANIFESTS = [f'colosseum-update-v{schema}.json{extension}'
             for schema in (1, 2) for extension in ('', '.sig')]
DOWNLOAD_PREFIX = f'/{REPO}/releases/download/v{NEW}/'
FEED_HOST = 'getcolosseum.world'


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


def receive_windows_artifact(stage, run_id, source_sha, manifest_b64, signature_b64):
    """Read exact signed v1 bytes for a private Windows-only rehearsal."""
    need(run_id.isdecimal() and re.fullmatch(r'[a-f0-9]{40}', source_sha), 'Windows artifact run and source pin required')
    build = json.loads(run('gh', 'api', f'repos/{REPO}/actions/runs/{run_id}',
                           capture_output=True).stdout)
    need(build['name'] == 'release-installer-smoke' and build['conclusion'] == 'success'
         and build['head_sha'] == source_sha, 'Windows build did not qualify from the requested source')
    stage.mkdir()
    run('gh', 'run', 'download', run_id, '--repo', REPO, '--name', f'Colosseum-{NEW}-setup', '--dir', stage)
    manifest_bytes = base64.b64decode(manifest_b64, validate=True)
    signature = base64.b64decode(signature_b64, validate=True)
    manifest = json.loads(manifest_bytes)
    installer = stage / FORMATS['windows'][0].format(NEW)
    need(manifest.get('schemaVersion') == 1 and manifest.get('tag') == f'v{NEW}'
         and manifest.get('installer') == {'asset': installer.name, 'size': installer.stat().st_size,
                                          'sha256': sha(installer)}
         and len(signature) == 64, 'Windows rehearsal bytes do not match the signed manifest')
    (stage / MANIFESTS[0]).write_bytes(manifest_bytes)
    (stage / MANIFESTS[1]).write_bytes(signature)
    assets = [dict(name=path.name, size=path.stat().st_size, digest='sha256:' + sha(path),
                   browser_download_url=f'https://github.com{DOWNLOAD_PREFIX}{path.name}')
              for path in (installer, stage / MANIFESTS[0], stage / MANIFESTS[1])]
    (stage / 'envelope.json').write_text(json.dumps({'tag_name': f'v{NEW}', 'draft': False,
                                                   'prerelease': False, 'assets': assets}))
    receive_prior(stage, 'windows')


def receive(stage, kind, release_id, source_sha):
    need(release_id.isdecimal(), 'Numeric draft release ID required')
    need(re.fullmatch(r'[a-f0-9]{40}', source_sha), 'Full pinned candidate source SHA required')
    stage.mkdir()
    release = json.loads(run('gh', 'api', f'repos/{REPO}/releases/{release_id}',
                             capture_output=True).stdout)
    need(release.get('draft') and release.get('tag_name') == f'v{NEW}'
         and release.get('target_commitish') == source_sha,
         f'Draft does not name the pinned {NEW} source')
    asset_map = {asset['name']: asset for asset in release['assets']}
    candidate = FORMATS[kind][0].format(NEW)
    metadata = MANIFESTS[:2] if kind == 'windows' else MANIFESTS
    for name in metadata + [candidate]:
        asset = asset_map[name]
        path = stage / name
        with path.open('wb') as stream:
            run('gh', 'api', f'repos/{REPO}/releases/assets/{asset["id"]}',
                '-H', 'Accept: application/octet-stream', stdout=stream)
        need(path.stat().st_size == asset['size'] and 'sha256:' + sha(path) == asset['digest'],
             f'Draft asset digest or size mismatch: {name}')
    receive_prior(stage, kind)
    # The draft URLs contain GitHub's temporary untagged slug. The rehearsal
    # serves the public URLs the same assets will have after publication.
    envelope = {'tag_name': f'v{NEW}', 'draft': False, 'prerelease': False, 'assets': []}
    for asset in release['assets']:
        entry = {key: asset[key] for key in ('name', 'size', 'digest')}
        entry['browser_download_url'] = f'https://github.com{DOWNLOAD_PREFIX}{asset["name"]}'
        envelope['assets'].append(entry)
    (stage / 'envelope.json').write_text(json.dumps(envelope))


def certificate(stage):
    openssl = shutil.which('openssl')
    if not openssl and os.name == 'nt':
        openssl = 'C:/Program Files/Git/usr/bin/openssl.exe'
    need(openssl, 'OpenSSL is required for the disposable TLS origin')
    ca, key = stage / 'qa-root.crt', stage / 'qa-root.key'
    config = stage / 'root.cnf'
    config.write_text('[req]\ndistinguished_name=dn\nx509_extensions=ext\n[dn]\n'
                      '[ext]\nbasicConstraints=critical,CA:TRUE\n'
                      'keyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\n')
    with (stage / 'certificate.log').open('wb') as log:
        run(openssl, 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2',
            '-subj', '/CN=Colosseum Hosted Release Rehearsal', '-config', config,
            '-keyout', key, '-out', ca, stdout=log, stderr=subprocess.STDOUT)
        run(openssl, 'req', '-new', '-newkey', 'rsa:2048', '-nodes', '-subj', f'/CN={FEED_HOST}',
            '-keyout', stage / 'server.key', '-out', stage / 'server.csr', stdout=log, stderr=subprocess.STDOUT)
        extensions = stage / 'server.cnf'
        extensions.write_text(f'subjectAltName=DNS:{FEED_HOST},DNS:github.com\n'
                              'extendedKeyUsage=serverAuth\nbasicConstraints=critical,CA:FALSE\n')
        run(openssl, 'x509', '-req', '-in', stage / 'server.csr', '-CA', ca, '-CAkey', key,
            '-CAcreateserial', '-days', '2', '-extfile', extensions, '-out', stage / 'server.crt',
            stdout=log, stderr=subprocess.STDOUT)
    return ca


@contextmanager
def private_origin(stage):
    ca = certificate(stage)
    thumbprint = hashlib.sha1(ssl.PEM_cert_to_DER_cert(ca.read_text())).hexdigest()
    if os.name == 'nt':
        hosts = Path(os.environ['SystemRoot']) / 'System32/drivers/etc/hosts'
        # The Current User root store asks for confirmation on a desktop the
        # hosted runner cannot interact with. Use this disposable VM's store.
        trust = ['certutil', '-f', '-addstore', 'Root', str(ca)]
        untrust = ['certutil', '-delstore', 'Root', thumbprint]
    elif sys.platform == 'darwin':
        hosts = Path('/etc/hosts')
        trust = ['sudo', '-n', 'security', 'add-trusted-cert', '-d', '-r', 'trustRoot',
                 '-k', '/Library/Keychains/System.keychain', str(ca)]
        untrust = ['sudo', '-n', 'security', 'delete-certificate', '-Z', thumbprint,
                   '/Library/Keychains/System.keychain']
    else:
        hosts = Path('/etc/hosts')
        trusted_file = '/usr/local/share/ca-certificates/colosseum-release-ci.crt'
        need(not Path(trusted_file).exists(), 'The hosted runner already has a rehearsal CA')
        trust = ['sudo', '-n', 'install', '-m', '0644', str(ca), trusted_file]
        untrust = ['sudo', '-n', 'rm', '--', trusted_file]
    original_hosts = hosts.read_bytes()
    for line in original_hosts.decode(errors='ignore').splitlines():
        need(not set(line.split('#', 1)[0].split()).intersection({FEED_HOST, 'github.com'}),
             'The updater rehearsal must start with an ordinary hosts file')

    def set_hosts(data):
        if os.name == 'nt':
            hosts.write_bytes(data)
        else:
            run('sudo', '-n', 'tee', hosts, input=data, stdout=subprocess.DEVNULL)

    server = None
    trusted = False
    try:
        run(*trust, timeout=30)
        trusted = True
        if sys.platform == 'linux':
            run('sudo', '-n', 'update-ca-certificates')
        launcher = [sys.executable, __file__, 'serve', '--stage', stage]
        if os.name != 'nt':
            launcher = ['sudo', '-n', 'env', 'GITHUB_ACTIONS=true', 'RUNNER_ENVIRONMENT=github-hosted',
                        f'RUNNER_TEMP={os.environ["RUNNER_TEMP"]}', *launcher]
        with (stage / 'server.log').open('wb') as log:
            server = subprocess.Popen(launcher, stdout=log, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + 15
        while not (stage / 'server-ready').is_file():
            need(server.poll() is None and time.monotonic() < deadline, 'Private HTTPS origin failed to start')
            time.sleep(0.25)
        set_hosts(original_hosts + f'\n127.0.0.1 {FEED_HOST} github.com\n'.encode())
        for domain in (FEED_HOST, 'github.com'):
            need(socket.gethostbyname(domain) == '127.0.0.1', f'Private origin did not bind {domain} to loopback')
        yield ca
    finally:
        set_hosts(original_hosts)
        if server is not None and server.poll() is None:
            if os.name == 'nt':
                server.terminate()
            else:
                subprocess.run(['sudo', '-n', 'kill', str(server.pid)], check=False)
            server.wait(timeout=10)
        if trusted:
            subprocess.run(untrust, check=False, timeout=30)
        if sys.platform == 'linux' and trusted:
            subprocess.run(['sudo', '-n', 'update-ca-certificates', '--fresh'], check=False)


def serve(stage):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            host, path = self.headers.get('Host'), urlsplit(self.path).path
            if host == FEED_HOST and path == '/updates/stable.json':
                file = stage / 'envelope.json'
            elif host == 'github.com' and path.startswith(DOWNLOAD_PREFIX):
                name = path.removeprefix(DOWNLOAD_PREFIX)
                if not name or '/' in name or '\\' in name or name.startswith('.'):
                    self.send_error(404)
                    return
                file = stage / name
                if name not in MANIFESTS and name not in [template.format(NEW) for template, _ in FORMATS.values()]:
                    self.send_error(404)
                    return
            else:
                self.send_error(404)
                return
            if not file.is_file():
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header('Content-Length', str(file.stat().st_size))
            self.send_header('Content-Type', 'application/json' if file.suffix == '.json' else 'application/octet-stream')
            self.end_headers()
            with file.open('rb') as source:
                shutil.copyfileobj(source, self.wfile)

    server = ThreadingHTTPServer(('127.0.0.1', 443), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(stage / 'server.crt', stage / 'server.key')
    server.socket = context.wrap_socket(server.socket, server_side=True)
    (stage / 'server-ready').touch()
    server.serve_forever()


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
        need(not root.exists(), 'Windows install already exists on the rehearsal runner')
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


def verify_windows_book_and_vault_qml(executable, stage):
    """Verify the enabled production QML inside the upgraded installation."""
    qml = executable.parents[2] / 'qml'
    expected = {
        'Main.qml': 'e27ea9c4ed307f2112190aad3e6d762e5f614fe897cb4af654ea52f7bbadc7d3',
        'VaultLibraryPage.qml': '3ae69ca4bbd79d223bbebcabf77c6b6a26cc6cd9cc8d879e08181ec487a37d47',
        'VaultFolderImport.qml': '55d502f78ddbaa83ae13c738dccc090c6d1e434ddaf8912fb11ad6820354e54f',
        'VaultStorageSheet.qml': '54987333640c521eb05ad73869787122d14a2195e14a273163f382978c0122a9',
        'BiblioBook.qml': '86e58a1ec23e886c511b843c5e533685c6979336874a97502d6c9c347e6f4346',
    }
    actual = {
        name: hashlib.sha256((qml / name).read_bytes().replace(b'\r\n', b'\n')).hexdigest()
        for name in expected
    }
    need(actual == expected, 'Packaged Biblio or Vault QML differs from the approved release source')
    need(not (qml / 'VaultScanPresentation.qml').exists(),
         'The Windows package contains the excluded full-screen Vault loading component')
    (stage / 'windows-packaged-qml.json').write_text(json.dumps({
        'status': 'PASS',
        'vault_presentation': 'guided folder import and previous rescan UI',
        'full_screen_vault_loading_component': False,
        'normalized_qml_sha256': actual,
    }, indent=2) + '\n')


def exercise_windows_vault(app, stage):
    """Add and rescan a fixture folder through the installed Vault UI."""
    fixture_root = Path(__file__).resolve().parents[1] / 'fixtures'
    source = stage / 'Vault Test Library'
    source.mkdir()
    shutil.copyfile(fixture_root / 'vault/real/tiny-book.epub', source / 'Test Book.epub')

    def click(name):
        wait_for(app.call, name, ready_to_click)
        app.call('ui-click', {'target': name})

    def onscreen(value):
        return ready_to_click(value) and value.get('clippedByWindow') is False

    def import_state(count):
        wait_for(app.call, 'vaultImportHeading', lambda value: value.get('visible') is True)
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            state = app.call('qml-get', {'object': 'vaultFolderImport',
                                         'props': ['folder', 'fileCount', 'scanning', 'outcome']})['props']
            need(state['outcome'] not in ('failed', 'cancelled'), f'Vault scan failed: {state}')
            if not state['scanning'] and state['fileCount'] == count:
                need(Path(state['folder']).resolve() == source.resolve(), f'Vault selected the wrong folder: {state}')
                return state
            time.sleep(0.25)
        raise RuntimeError(f'Vault import did not reach {count} files: {state}')

    app.call('ui-keypress', {'key': 'Escape'})
    click('taskbarVaultDoor')
    click('vaultSidebarAddFolder')
    field = 'vaultFolderChooserPath'
    wait_for(app.call, field, ready_to_click)
    app.call('ui-click', {'target': field})
    app.call('ui-keypress', {'key': 'Ctrl+A'})
    app.call('ui-text-input', {'target': field, 'text': source.as_posix()})
    click('vaultAddThisFolder')
    click('vaultConfirmFolderSelection')
    imported = import_state(1)
    click('vaultsourcesTile')
    wait_for(app.call, 'vaultSourcesViewFolder', onscreen)
    items = app.call('dump-ui', {'root': 'vaultSourcesFolderList',
                                'maxDepth': 8, 'maxItems': 200})['items']
    # Downloads can also have a Rescan button. Only the imported folder
    # has its own View in library action beside that button.
    folder_action = next(item for item in items if item['objectName'] == 'vaultSourcesViewFolder')
    rescan = next(item for item in items if item['objectName'] == 'vaultSourcesRescan'
                  and item['parentHandle'] == folder_action['parentHandle'])
    shutil.copyfile(fixture_root / 'vault/real/tiny-book.epub', source / 'Second Test Book.epub')
    wait_for(app.call, rescan['handle'], onscreen)
    app.call('ui-click', {'target': rescan['handle']})
    click('vaultSourcesClose')
    rescanned = import_state(2)
    (stage / 'windows-vault-import.json').write_text(json.dumps({
        'status': 'PASS', 'added': imported, 'rescanned': rescanned,
    }, indent=2) + '\n')


def exercise(stage, kind):
    if kind == 'android':
        from rehearse_android_upgrade import exercise_android
        return exercise_android(stage)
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
    with private_origin(stage) as ca:
        if sys.platform == 'linux':
            tools = stage / 'browser'
            tools.mkdir()
            browser = tools / 'xdg-open'
            browser.write_text('#!/bin/sh\nexec curl -fsS --noproxy "*" --cacert '
                               + shlex.quote(str(ca)) + ' -o /dev/null "$1"\n')
            browser.chmod(0o755)
            app.environment.update(PATH=f'{tools}:{app.environment["PATH"]}', BROWSER=str(browser))
        process = app.launch(executable, 'prior')
        try:
            boot = app.boot()
            profile = Path(boot['appDataRoot'])
            need(profile.name.startswith('Colosseum-dltest-'), 'Upgrade did not create an isolated profile')
            continue_local(app.call)
            state_file = profile / 'update-rehearsal.json'
            state_file.write_text('{"preserve": "existing profile across a real installer replacement"}\n')
            state_digest = sha(state_file)
            wait_for(app.call, 'colosseumTopbarUpdateBadge', lambda value: value.get('visible') is True, timeout=120)
            wait_for(app.call, 'colosseumTopbarUpdateButton', ready_to_click)
            app.call('ui-click', {'target': 'colosseumTopbarUpdateButton'})
            wait_for(app.call, 'colosseumUpdatePage', lambda value: value.get('visible') is True)
            offered = app.update_page('Available' if kind == 'windows' else 'ManualUpdateRequired', NEW, 30)
            if kind == 'windows':
                app.call('ui-click', {'target': 'colosseumUpdatePrimaryAction'})
                ready = app.update_page('Ready', NEW, 180)
                need(ready['primaryLabel'] == 'Restart and update', 'Downloaded installer could not be applied')
                try:
                    app.call('ui-click', {'target': 'colosseumUpdatePrimaryAction'})
                except (OSError, ValueError):
                    pass  # The production process closes this IPC connection as it exits.
                need(process.wait(timeout=90) == 0, 'Old Windows app did not exit normally for the updater')
            else:
                format_name = {'deb': '.deb', 'appimage': 'AppImage', 'macos': 'DMG'}[kind]
                labels = offered['manualDownloadLabels']
                index = next((i for i, label in enumerate(labels) if format_name.lower() in label.lower()), -1)
                need(index in (0, 1), f'Update page offered an unexpected package: {labels}')
                action = 'colosseumUpdatePrimaryAction' if index == 0 else 'colosseumUpdateAlternateDownload'
                app.call('ui-click', {'target': action})
                deadline = time.monotonic() + 90
                while f'GET {DOWNLOAD_PREFIX}{new.name} ' not in (stage / 'server.log').read_text(errors='replace'):
                    need(time.monotonic() < deadline, 'App did not open the advertised OS download link')
                    time.sleep(0.5)
                app.quit(process, executable)
                executable = install(kind, new, stage, upgrade=True)
                process = app.launch(executable, 'upgraded')
            updated = app.boot()
            need(installed_version() == f'Colosseum {NEW}', f'The installed app is not the offered {NEW} version')
            if kind == 'windows':
                verify_windows_book_and_vault_qml(executable, stage)
            need(Path(updated['appDataRoot']) == profile and sha(state_file) == state_digest,
                 'The update changed the existing profile or its saved state')
            wait_for(app.call, 'accountHost', lambda value: not value.get('visible'))
            wait_for(app.call, 'colosseumTopbarUpdateBadge', lambda value: not value.get('visible'))
            app.call('ui-click', {'target': 'colosseumTopbarUpdateButton'})
            wait_for(app.call, 'colosseumUpdatePage', lambda value: value.get('visible') is True)
            app.update_page('UpToDate', NEW, 120)
        except BaseException:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=30)
            raise
    receipt = {'status': 'PASS', 'platform_package': kind, 'from': OLD, 'to': NEW,
               'prior_sha256': sha(prior), 'candidate_sha256': sha(new), 'offered': offered,
               'profile_preserved': True, 'badge_cleared': True}
    (stage / 'upgrade-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    try:
        if kind in ('macos', 'deb', 'appimage'):
            app.call('ui-keypress', {'key': 'Escape'})
            vinyl = exercise_vinyl(app, profile, kind, executable)
            (stage / 'vinyl-playback-receipt.json').write_text(json.dumps(vinyl, indent=2) + '\n')
            app.quit(process, executable)
        else:
            exercise_windows_vault(app, stage)
            app.call('ui-keypress', {'key': 'Ctrl+Q'})
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=30)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('phase', choices=('receive', 'serve', 'exercise'))
    parser.add_argument('--stage', type=Path, required=True)
    parser.add_argument('--format', choices=FORMATS)
    parser.add_argument('--draft-release-id', default='')
    parser.add_argument('--source-sha', default='')
    parser.add_argument('--windows-run-id', default='')
    args = parser.parse_args()
    stage = args.stage.resolve()
    require_runner(stage)
    if args.phase == 'receive':
        if args.windows_run_id:
            need(args.format == 'windows' and not args.draft_release_id, 'Choose a draft or a Windows rehearsal artifact')
            receive_windows_artifact(stage, args.windows_run_id, args.source_sha,
                                     os.environ['WINDOWS_MANIFEST_B64'], os.environ['WINDOWS_SIGNATURE_B64'])
        else:
            receive(stage, args.format, args.draft_release_id, args.source_sha)
    elif args.phase == 'serve':
        serve(stage)
    else:
        exercise(stage, args.format)


if __name__ == '__main__':
    main()
