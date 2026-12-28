#!/usr/bin/env python3
"""Stage and audit an ad-hoc signed arm64 preview. Requires Apple's command-line tools.

Application resources deliberately live outside Qt's deployment-owned Resources/qml.
Any unresolved/ambiguous dyld reference or newer deployment minimum aborts packaging.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import posixpath
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import stat
import zipfile

MACH_MAGICS = {b'\xfe\xed\xfa\xce', b'\xce\xfa\xed\xfe', b'\xfe\xed\xfa\xcf',
               b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca',
               b'\xca\xfe\xba\xbf', b'\xbf\xba\xfe\xca'}
LOAD_COMMANDS = {'LC_LOAD_DYLIB', 'LC_LOAD_WEAK_DYLIB', 'LC_REEXPORT_DYLIB',
                 'LC_LOAD_UPWARD_DYLIB', 'LC_LAZY_LOAD_DYLIB'}
RUNTIME_FORMULAE = ('mpv', 'ffmpeg', 'libtorrent-rasterbar', 'boost', 'openssl@3')
VINYL_DIRECTORY = Path('Contents/Resources/colosseum-runtime/scripts/vinyl')


def run(*args):
    print('+', ' '.join(map(str, args)), flush=True)
    result = subprocess.run(list(map(str, args)), check=False, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(result.stdout, end='', flush=True)
    result.check_returncode()
    return result.stdout


def within(path, root):
    return path.resolve().is_relative_to(root.resolve())


def system_path(path):
    return posixpath.normpath(path).startswith(('/System/Library/', '/usr/lib/'))


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def macho_files(app):
    result = []
    for path in sorted(app.rglob('*')):
        if path.is_file() and not path.is_symlink():
            with path.open('rb') as stream:
                if stream.read(4) in MACH_MAGICS:
                    result.append(path)
    if not result:
        raise RuntimeError('No Mach-O files in bundle')
    return result


def parse_load_commands(text):
    dependencies, rpaths, minimums = [], [], []
    for block in re.split(r'Load command \d+\n', text)[1:]:
        match = re.search(r'^\s*cmd (\S+)', block, re.M)
        if not match:
            continue
        cmd = match[1]
        if cmd in LOAD_COMMANDS:
            dependencies.append(re.search(r'^\s*name (.+) \(offset \d+\)', block, re.M)[1])
        elif cmd == 'LC_RPATH':
            rpaths.append(re.search(r'^\s*path (.+) \(offset \d+\)', block, re.M)[1])
        elif cmd in ('LC_BUILD_VERSION', 'LC_VERSION_MIN_MACOSX'):
            if cmd == 'LC_BUILD_VERSION':
                platform = re.search(r'^\s*platform (\S+)', block, re.M)
                if not platform or platform[1] not in ('1', 'MACOS', 'macos'):
                    raise RuntimeError('Non-macOS Mach-O platform')
            minimums.append(re.search(r'^\s*(?:minos|version) ([\d.]+)', block, re.M)[1])
    return dependencies, rpaths, minimums


def version(value):
    parts = tuple(map(int, value.split('.')))
    return parts + (0,) * (3 - len(parts))


def expand_anchor(value, loader, executable):
    if value == '@loader_path' or value.startswith('@loader_path/'):
        return loader.parent / value[len('@loader_path'):].lstrip('/')
    if value == '@executable_path' or value.startswith('@executable_path/'):
        return executable.parent / value[len('@executable_path'):].lstrip('/')
    if value.startswith('/'):
        return Path(value)
    raise RuntimeError(f'Unsupported dyld anchor {value!r} in {loader}')


def resolve_dependency(name, loader, executable, rpaths, app):
    if system_path(name):
        return None  # Apple shared-cache libraries need not exist on disk.
    if name.startswith('@rpath/'):
        candidates = [base / name[len('@rpath/'):] for base in rpaths]
    else:
        candidates = [expand_anchor(name, loader, executable)]
    for candidate in candidates:
        if not within(candidate, app):
            raise RuntimeError(f'External dependency candidate: {loader}: {name}: {candidate}')
    matches = {candidate.resolve() for candidate in candidates if candidate.is_file()}
    if len(matches) != 1:
        raise RuntimeError(f'Unresolved or ambiguous dependency: {loader}: {name}: {sorted(map(str, matches))}')
    return matches.pop()


def macho_architectures(path):
    return set(run('lipo', path, '-archs').split())


def require_arm64_only(path):
    architectures = macho_architectures(path)
    if architectures != {'arm64'}:
        raise RuntimeError(f'Expected arm64 only: {path}: {sorted(architectures)}')


def thin_bundle_to_arm64(app, files):
    thinned = []
    for path in files:
        architectures = macho_architectures(path)
        if architectures == {'arm64'}:
            continue
        if architectures != {'arm64', 'x86_64'}:
            raise RuntimeError(f'Unexpected Mach-O architectures: {path}: {sorted(architectures)}')
        before = path.stat().st_size
        # lipo extracts the existing arm64 slice, including its embedded signing
        # metadata. Replace the staged file only after checking the result.
        with tempfile.TemporaryDirectory(prefix='.arm64-', dir=path.parent) as directory:
            candidate = Path(directory) / path.name
            run('lipo', path, '-thin', 'arm64', '-output', candidate)
            require_arm64_only(candidate)
            after = candidate.stat().st_size
            if after >= before:
                raise RuntimeError(f'Thinned Mach-O did not shrink: {path}: {before} -> {after}')
            shutil.copystat(path, candidate)
            candidate.replace(path)
        thinned.append(dict(path=str(path.relative_to(app)), before_bytes=before, after_bytes=after))
    return thinned


def inspect_macho(path):
    run('lipo', path, '-verify_arch', 'arm64')
    return parse_load_commands(run('otool', '-arch', 'arm64', '-l', path))


def executable_context(path, app):
    """The nearest enclosing .app owns a nested helper's executable_path."""
    vinyl_runtime = app / VINYL_DIRECTORY / 'runtime'
    if path.is_relative_to(vinyl_runtime):
        return (vinyl_runtime / 'bin/python3').resolve()
    for parent in path.parents:
        if parent.suffix == '.app':
            with (parent / 'Contents/Info.plist').open('rb') as stream:
                name = plistlib.load(stream)['CFBundleExecutable']
            return (parent / 'Contents/MacOS' / name).resolve()
        if parent == app:
            break
    raise RuntimeError(f'Mach-O has no application executable context: {path}')


def normalize_rpaths(app, files):
    frameworks = app / 'Contents/Frameworks'
    vinyl_runtime = app / VINYL_DIRECTORY / 'runtime'
    for path in files:
        if path.is_relative_to(vinyl_runtime):
            # Keep the standalone interpreter's private, already-relocatable paths.
            continue
        executable = executable_context(path, app)
        _, rpaths, _ = inspect_macho(path)
        for value in rpaths:
            # Never translate a missing dependency by basename. Only discard search
            # paths outside this bundle; macdeployqt must already have rewritten IDs.
            try:
                internal = within(expand_anchor(value, path, executable), app)
            except RuntimeError:
                raise RuntimeError(f'Unsupported RPATH requiring review: {path}: {value}')
            if not internal:
                run('install_name_tool', '-delete_rpath', value, path)
        anchor = '@loader_path/' + os.path.relpath(frameworks, path.parent)
        if anchor not in rpaths:
            run('install_name_tool', '-add_rpath', anchor, path)


def audit(app, maximum='26.1'):
    app = app.resolve()
    for path in app.rglob('*'):
        if path.is_symlink() and not within(path, app):
            raise RuntimeError(f'External bundle symlink: {path}')
    files = macho_files(app)
    metadata = {path.resolve(): inspect_macho(path) for path in files}
    executables = []
    for path in files:
        _, _, minimums = metadata[path.resolve()]
        if not minimums or any(version(value) > version(maximum) for value in minimums):
            raise RuntimeError(f'Missing or incompatible macOS minimum: {path}: {minimums}')
        if re.search(r'\bEXECUTE\b', run('otool', '-arch', 'arm64', '-hv', path)):
            executables.append(path.resolve())
    main = (app / 'Contents/MacOS/colosseum').resolve()
    if main not in executables:
        raise RuntimeError('Main executable missing from Mach-O inventory')
    # Audit every plugin/dylib, including dynamically loaded files not reachable
    # from a static load graph. Traverse every nested executable in its own dyld
    # context throughout its dependency graph.
    queue = [(path, executable_context(path, app)) for path in metadata]
    queue += [(path, path) for path in executables]
    seen, edges = set(), []
    while queue:
        path, executable = queue.pop()
        # Every image received its own Frameworks anchor before this audit. Use
        # that image's paths plus this executable's paths, independently of load
        # order; do not accept closure that relies on an accidental caller stack.
        key = (path, executable)
        if key in seen:
            continue
        seen.add(key)
        if path not in metadata:
            raise RuntimeError(f'Non-Mach-O dependency: {path}')
        dependencies, raw_rpaths, _ = metadata[path]
        own = tuple(expand_anchor(value, path, executable).resolve() for value in raw_rpaths)
        if any(not within(base, app) for base in own):
            raise RuntimeError(f'External RPATH: {path}: {own}')
        executable_paths = tuple(expand_anchor(value, executable, executable).resolve()
                                 for value in metadata[executable][1])
        if any(not within(base, app) for base in executable_paths):
            raise RuntimeError(f'External executable RPATH: {executable}')
        rpaths = tuple(dict.fromkeys(own + executable_paths))
        for name in dependencies:
            target = resolve_dependency(name, path, executable, rpaths, app)
            edges.append(dict(loader=str(path.relative_to(app)), dependency=name,
                              executable=str(executable.relative_to(app)),
                              resolved=str(target.relative_to(app)) if target else 'Apple system'))
            if target:
                queue.append((target, executable))
    return dict(status='PASS', architecture='arm64', maximum_macos_minimum=maximum,
                macho_count=len(files), executable_count=len(executables), edges=edges)


def stage_runtime(source, app):
    runtime = app / 'Contents/Resources/colosseum-runtime'
    runtime.mkdir(parents=True, exist_ok=False)
    for directory in ('qml', 'assets', 'resources'):
        shutil.copytree(source / directory, runtime / directory, symlinks=False)
    (runtime / 'data').mkdir()
    shutil.copy2(source / 'data/title-identities-v1.json', runtime / 'data/title-identities-v1.json')
    macos = app / 'Contents/MacOS'
    shutil.move(str(macos / 'qml-build.manifest'), runtime / 'qml-build.manifest')
    shutil.move(str(macos / 'scripts'), runtime / 'scripts')
    # macdeployqt attempts to sign every regular file in MacOS. Reject unexpected
    # non-executables rather than silently ship a build output or local state.
    for path in macos.iterdir():
        if not path.is_file() or path.name != 'colosseum':
            raise RuntimeError(f'Unexpected pre-deployment MacOS entry: {path}')
    return runtime


def copy_qt_license_directories(qt, notices):
    seen = set()
    for name in ('Licenses', 'LICENSES', 'licenses'):
        directory = qt / name
        if directory.is_dir():
            stat = directory.stat()
            identity = (stat.st_dev, stat.st_ino)
            if identity in seen:
                continue
            seen.add(identity)
            # Numbered destinations also avoid case collisions if distinct
            # source directories came from a case-sensitive volume.
            shutil.copytree(directory, notices / ('Qt-licenses-' + str(len(seen))))


def runtime_formula_closure(formulae, roots=RUNTIME_FORMULAE):
    by_name = {}
    for formula in formulae:
        if not formula.get('installed'):
            continue
        for name in (formula['name'], formula.get('full_name', formula['name']), *formula.get('aliases', [])):
            by_name[name] = formula
    selected, pending = {}, list(roots)
    while pending:
        name = pending.pop()
        if name not in by_name:
            raise RuntimeError(f'Runtime dependency absent from installed Homebrew metadata: {name}')
        formula = by_name[name]
        if formula['name'] in selected:
            continue
        selected[formula['name']] = formula
        pending.extend(formula.get('dependencies', []))
    return [selected[name] for name in sorted(selected)]


def startup_ready(state, splash):
    return (any(window.get('visible') and window.get('width', 0) > 0
                and window.get('height', 0) > 0 for window in state.get('windows', []))
            and splash.get('props', {}).get('visible') is False)


def verify_webengine_entitlements(app, report_path):
    """Check preserved SDK helper metadata, without claiming functional rendering."""
    report = dict(status='FAIL', scope='QtWebEngine helper signing metadata only', helpers=[])
    try:
        helpers, seen = [], set()
        for candidate in sorted(app.rglob('QtWebEngineProcess.app')):
            helper = candidate.resolve(strict=True)
            if not helper.is_dir() or not within(helper, app):
                raise RuntimeError(f'Invalid QtWebEngine helper bundle: {candidate}')
            stat = helper.stat()
            identity = (stat.st_dev, stat.st_ino)
            if identity not in seen:
                seen.add(identity)
                helpers.append(helper)
        if not helpers:
            raise RuntimeError('No QtWebEngineProcess.app helper found')
        for helper in helpers:
            record = dict(helper=str(helper.relative_to(app.resolve())), status='FAIL')
            report['helpers'].append(record)
            try:
                expected_path = helper / 'Contents/Resources/QtWebEngineProcess.entitlements'
                if not within(expected_path, app):
                    raise RuntimeError('QtWebEngine SDK entitlement file escapes bundle')
                expected = plistlib.loads(expected_path.read_bytes())
                if not isinstance(expected, dict) or not expected:
                    raise RuntimeError('QtWebEngine SDK entitlement plist must be a nonempty dictionary')
                record['expected'] = expected
                # Apple TN3125 documents --xml because the default display is
                # a human-readable DER representation on current macOS.
                command = ['codesign', '--display', '--entitlements', '-', '--xml', str(helper)]
                print('+', ' '.join(command), flush=True)
                # codesign diagnostics belong to stderr; merging them with the
                # plist would corrupt the actual entitlement evidence.
                result = subprocess.run(command, check=False, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                print(result.stderr.decode('utf-8', errors='replace'), end='', flush=True)
                result.check_returncode()
                actual = plistlib.loads(result.stdout, fmt=plistlib.FMT_XML)
                if not isinstance(actual, dict) or not actual:
                    raise RuntimeError('Signed QtWebEngine entitlements must be a nonempty dictionary')
                record['actual'] = actual
                mismatches = [key for key, value in expected.items()
                              if key not in actual or type(actual[key]) is not type(value) or actual[key] != value]
                if mismatches:
                    raise RuntimeError('SDK QtWebEngine entitlements missing or changed: ' + ', '.join(mismatches))
                record['status'] = 'PASS'
            except Exception as error:
                record['error'] = str(error)
                raise
        report['status'] = 'PASS'
        return report
    except Exception as error:
        report['error'] = str(error)
        raise
    finally:
        report_path.write_text(json.dumps(report, indent=2))


def select_sqlite_driver(app):
    # All application QSqlDatabase::addDatabase sites select QSQLITE. Qt's SDK
    # also deploys optional server drivers whose client libraries are not part
    # of Colosseum (Postgres.app, Mimer and iODBC). Do not ship those plugins or
    # weaken the dependency audit to tolerate their developer-machine paths.
    directory = app / 'Contents/PlugIns/sqldrivers'
    required = 'libqsqlite.dylib'
    omitted = {'libqsqlpsql.dylib', 'libqsqlmimer.dylib', 'libqsqlodbc.dylib'}
    if directory.is_symlink() or not directory.is_dir():
        raise RuntimeError('Required SQLite plugin directory is absent or a symlink')
    entries = sorted(directory.iterdir())
    if not (directory / required).is_file() or (directory / required).is_symlink():
        raise RuntimeError('Required libqsqlite.dylib is absent or a symlink')
    for path in entries:
        if path.name not in omitted | {required} or not path.is_file() or path.is_symlink():
            raise RuntimeError(f'Unreviewed SQL driver entry: {path.name}')
    removed = []
    for path in entries:
        if path.name in omitted:
            removed.append(dict(file=path.name, sha256=sha256_file(path)))
            path.unlink()
    return dict(status='PASS', supported_qsql_drivers=['QSQLITE'], retained=[required],
                omitted=removed, reason='Application SQL stores use SQLite only; unused SDK server drivers are excluded')


def release_version(identity):
    # Versionless receipts belong to the original 1.3.0 workflow.
    value = identity.get('version', '1.3.0')
    if not isinstance(value, str) or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', value):
        raise RuntimeError('Invalid release version in the build identity')
    return value


def require_vinyl_bundle(app, app_version):
    if version(app_version) < (1, 6, 0):
        return None
    vinyl = app / VINYL_DIRECTORY
    if not all((vinyl / filename).is_file() for filename in
               ('provider.py', 'runtime/bin/python3', 'runtime/vinyl-python.json')):
        raise RuntimeError('The 1.6.0 and newer Mac packages require the Vinyl runtime')
    return vinyl


def package(receipt_path, output):
    receipt = json.loads(receipt_path.read_text())
    app_version = release_version(receipt)
    source, original = Path(receipt['source']), Path(receipt['bundle'])
    if not receipt['bundle'] or not original.is_dir():
        raise RuntimeError('Receipt does not describe a built .app')
    actual_sha = run('git', '-C', source, 'rev-parse', 'HEAD').strip()
    if actual_sha != receipt['source_sha']:
        raise RuntimeError('Source HEAD changed after compilation')
    if run('git', '-C', source, 'status', '--porcelain', '--untracked-files=normal').strip():
        raise RuntimeError('Source checkout is no longer clean')
    app = output / 'Colosseum.app'
    if app.exists():
        raise RuntimeError('Refusing to overwrite staged application')
    run('ditto', original, app)
    runtime = stage_runtime(source, app)
    vinyl = require_vinyl_bundle(app, app_version)
    universe_art_manifest = os.environ.get('COLOSSEUM_UNIVERSE_ART_MANIFEST')
    if (runtime / 'assets/content-starter/universe-art.json').is_file():
        run('python3', source / 'scripts/stage_api_content.py', '--stage', runtime, '--apply',
            '--packaged-universe-art')
    elif universe_art_manifest:
        run('python3', source / 'scripts/stage_api_content.py', '--stage', runtime, '--apply',
            '--universe-art-manifest', universe_art_manifest, '--build-cache',
            Path(receipt['build']) / 'CMakeCache.txt')
    info_path = app / 'Contents/Info.plist'
    with info_path.open('rb') as stream:
        info = plistlib.load(stream)
    info.update(CFBundleName='Colosseum', CFBundleDisplayName='Colosseum',
                CFBundleIdentifier='world.getcolosseum.Colosseum', CFBundleExecutable='colosseum',
                CFBundleVersion=app_version, CFBundleShortVersionString=app_version, LSMinimumSystemVersion='26.1')
    with info_path.open('wb') as stream:
        plistlib.dump(info, stream)
    notices = app / 'Contents/Resources/licenses'
    notices.mkdir()
    for name in ('LICENSE', 'THIRD_PARTY_NOTICES.md'):
        shutil.copy2(source / name, notices / name)
    qt = Path(receipt['qt_prefix'])
    for license_path in qt.iterdir():
        if license_path.is_file() and re.match(r'^(?:LICENSE|LICENCE|COPYING|COPYRIGHT|NOTICE)(?:[._-]|$)', license_path.name, re.I):
            destination = notices / 'Qt-top-level' / license_path.name
            destination.parent.mkdir(exist_ok=True)
            shutil.copy2(license_path, destination)
    copy_qt_license_directories(qt, notices)
    # Preserve available Homebrew license/copyright files without copying caches
    # or a second dependency runtime. Include transitive dependency provenance.
    native_provenance = json.loads(run('brew', 'info', '--json=v2', '--installed'))
    formulae = runtime_formula_closure(native_provenance['formulae'])
    active_prefixes = {}
    for formula in formulae:
        # Resolve Homebrew's active opt symlink, never enumerate old Cellar kegs.
        prefix = Path(run('brew', '--prefix', formula['name']).strip()).resolve(strict=True)
        active_prefixes[formula['name']] = str(prefix)
        for license_path in prefix.rglob('*'):
            if license_path.is_file() and re.fullmatch(r'(?:LICENSE|LICENCE|COPYING|COPYRIGHT|NOTICE)(?:[._-].*)?', license_path.name, re.I):
                destination = notices / 'Homebrew' / formula['name'] / license_path.relative_to(prefix)
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(license_path, destination)
    (notices / 'homebrew-runtime.json').write_text(json.dumps(
        dict(roots=RUNTIME_FORMULAE, formulae=formulae, active_prefixes=active_prefixes), indent=2))
    for name in ('ecm', 'mpvqt'):
        source_dir = Path(receipt['work']) / (name + '-source')
        if (source_dir / 'LICENSES').is_dir():
            shutil.copytree(source_dir / 'LICENSES', notices / name)
        for license_path in source_dir.iterdir():
            if license_path.is_file() and re.match(r'^(?:LICENSE|LICENCE|COPYING|COPYRIGHT|NOTICE)(?:[._-]|$)', license_path.name, re.I):
                destination = notices / (name + '-top-level') / license_path.name
                destination.parent.mkdir(exist_ok=True)
                shutil.copy2(license_path, destination)
    (notices / 'build-receipt.json').write_text(json.dumps(receipt, indent=2))
    for name in ('ffmpeg', 'ffprobe'):
        binary = Path(run('brew', '--prefix', 'ffmpeg').strip()) / 'bin' / name
        run('lipo', binary, '-verify_arch', 'arm64')
        shutil.copy2(binary, app / 'Contents/MacOS' / name)
    shutil.copy2(Path(receipt['work']) / 'app/colosseum-stream', app / 'Contents/MacOS/colosseum-stream')
    shutil.copytree(Path(receipt['work']) / 'app/cinematic', app / 'Contents/Resources/cinematic')
    reader = Path(receipt['work']) / 'reader-pack'
    shutil.copytree(reader / 'notices', notices / 'Reader')
    # Homebrew ICU loads its data relative to libicuuc. macdeployqt can miss
    # that sibling after relocating libicuuc into the bundle.
    frameworks = app / 'Contents/Frameworks'
    frameworks.mkdir(exist_ok=True)
    icu = Path(run('brew', '--prefix', 'icu4c').strip()) / 'lib'
    for library in icu.glob('libicudata.*.dylib'):
        if re.fullmatch(r'libicudata\.\d+\.dylib', library.name):
            shutil.copy2(library, frameworks / library.name)
    deploy = qt / 'bin/macdeployqt'
    run(deploy, app, '-libpath=' + str(reader / 'ort/lib'), '-qmldir=' + str(source / 'qml'),
        '-executable=' + str(app / 'Contents/MacOS/ffmpeg'),
        '-executable=' + str(app / 'Contents/MacOS/ffprobe'),
        '-executable=' + str(app / 'Contents/MacOS/colosseum-stream'), '-codesign=-', '-verbose=2')
    if not any((app / 'Contents/Frameworks').glob('libonnxruntime*.dylib')):
        raise RuntimeError('Read Along runtime missing from the app bundle')
    sql_policy = select_sqlite_driver(app)
    (output / 'sql-driver-policy.json').write_text(json.dumps(sql_policy, indent=2))
    files = macho_files(app)
    thinned = thin_bundle_to_arm64(app, files)
    normalize_rpaths(app, files)
    report = audit(app)
    report['arm64_only'] = True
    report['thinned_binaries'] = thinned
    (output / 'dependency-audit.json').write_text(json.dumps(report, indent=2))
    identity = dict(version=app_version, source_sha=actual_sha, architecture='arm64',
                    minimum_macos='26.1', signing='ad-hoc', developer_id=False, notarized=False,
                    runtime_status='UNVERIFIED', receipt=receipt,
                    qml_manifest_sha256=hashlib.sha256((runtime / 'qml-build.manifest').read_bytes()).hexdigest())
    if vinyl is not None:
        identity['vinyl_runtime'] = json.loads((vinyl / 'runtime/vinyl-python.json').read_text())
        for binary in macho_files(vinyl / 'runtime'):
            run('codesign', '--force', '--sign', '-', binary)
    (app / 'Contents/Resources/BUILD-IDENTITY.json').write_text(json.dumps(identity, indent=2))
    run('codesign', '--force', '--deep', '--sign', '-',
        '--preserve-metadata=identifier,entitlements', app)
    run('codesign', '--verify', '--deep', '--strict', '--verbose=2', app)
    verify_webengine_entitlements(app, output / 'signing-entitlements.json')
    run('codesign', '--display', '--verbose=4', app)
    archive = output / f'Colosseum-{app_version}-macOS-arm64-preview.zip'
    if archive.exists():
        raise RuntimeError('Refusing to overwrite archive')
    partial = archive.with_suffix('.zip.partial')
    run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, partial)
    archive_audit = verify_archive(partial)
    (output / 'archive-audit.json').write_text(json.dumps(archive_audit, indent=2))
    partial.rename(archive)
    digest = sha256_file(archive)
    (output / (archive.name + '.sha256')).write_text(digest + '  ' + archive.name + '\n')
    (output / 'BUILD-IDENTITY.json').write_text(json.dumps(identity, indent=2))


def verify_archive(archive):
    """Verify bytes and extraction paths without weakening Qt framework symlinks."""
    try:
        with zipfile.ZipFile(archive) as zipped:
            members = zipped.infolist()
            seen, links, paths = set(), {}, []
            for item in members:
                name = item.filename.rstrip('/')
                parts = name.split('/')
                if (not name or item.orig_filename != item.filename or '\\' in name
                        or name.startswith('/') or any(part in ('', '.', '..') for part in parts)
                        or parts[0] not in ('Colosseum.app', '__MACOSX')):
                    raise RuntimeError(f'Unsafe archive member: {item.filename!r}')
                key = name.casefold()
                if key in seen:
                    raise RuntimeError(f'Archive path collision: {name}')
                seen.add(key)
                paths.append(name)
                kind = stat.S_IFMT(item.external_attr >> 16)
                if kind not in (0, stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK):
                    raise RuntimeError(f'Unsupported archive member type: {name}')
                if kind == stat.S_IFLNK:
                    target = zipped.read(item).decode('utf-8')
                    resolved = posixpath.normpath(posixpath.join(posixpath.dirname(name), target))
                    if (not target or target.startswith('/') or '\\' in target or '\x00' in target
                            or parts[0] != 'Colosseum.app'
                            or not (resolved == 'Colosseum.app' or resolved.startswith('Colosseum.app/'))):
                        raise RuntimeError(f'Unsafe archive symlink: {name}: {target!r}')
                    links[key] = target
            if not any(path.startswith('Colosseum.app/') for path in paths):
                raise RuntimeError('Archive has no application contents')
            for name in paths:
                components = name.casefold().split('/')
                if any('/'.join(components[:i]) in links for i in range(1, len(components))):
                    raise RuntimeError(f'Archive member descends through symlink: {name}')
            # Resolve before collapsing '..': a lexically contained target can
            # otherwise escape through an intermediate symlink to a parent.
            for name in links:
                pending, resolved, hops = name.split('/'), [], 0
                while pending:
                    part = pending.pop(0)
                    if part in ('', '.'):
                        continue
                    if part == '..':
                        if len(resolved) <= 1:
                            raise RuntimeError(f'Archive symlink chain escapes application: {name}')
                        resolved.pop()
                        continue
                    resolved.append(part)
                    key = '/'.join(resolved).casefold()
                    if key in links:
                        hops += 1
                        if hops > 40:
                            raise RuntimeError(f'Archive symlink chain cycles or is too deep: {name}')
                        resolved.pop()
                        pending = links[key].split('/') + pending
            bad = zipped.testzip()
            if bad:
                raise RuntimeError(f'Archive CRC failure: {bad}')
            return dict(status='PASS', members=len(members), symlinks=len(links), crc='PASS')
    except (zipfile.BadZipFile, UnicodeError) as error:
        raise RuntimeError(f'Invalid preview archive: {error}') from error


def isolated_roots(state, tag):
    expected = 'Colosseum-dltest-' + tag
    return all(isinstance(state.get(key), str) and Path(state[key]).is_absolute()
               and Path(state[key]).name == expected for key in ('appDataRoot', 'cacheRoot'))


def copy_window_capture(state, output):
    for key in ('appDataRoot', 'runDir', 'grabPath'):
        if not isinstance(state.get(key), str) or not Path(state[key]).is_absolute():
            raise RuntimeError(f'Missing absolute rendered-window evidence path: {key}')
    data = Path(state['appDataRoot']).resolve(strict=True)
    directory = Path(state['runDir']).resolve(strict=True)
    captured = Path(state['grabPath']).resolve(strict=True)
    if (data not in directory.parents or directory not in captured.parents
            or captured.suffix.lower() != '.png' or not captured.is_file()):
        raise RuntimeError('Rendered-window evidence is outside the isolated run directory')
    if captured.stat().st_size > 50 * 1024 * 1024:
        raise RuntimeError('Rendered-window PNG exceeds evidence size limit')
    with captured.open('rb') as stream:
        header = stream.read(24)
    if (len(header) != 24 or header[:8] != b'\x89PNG\r\n\x1a\n'
            or header[12:16] != b'IHDR'
            or not int.from_bytes(header[16:20], 'big')
            or not int.from_bytes(header[20:24], 'big')):
        raise RuntimeError('Rendered-window evidence has no valid PNG dimensions')
    destination = output / 'runtime-window.png'
    shutil.copy2(captured, destination)
    return dict(status='PASS', file=destination.name, sha256=sha256_file(destination),
                width=int.from_bytes(header[16:20], 'big'), height=int.from_bytes(header[20:24], 'big'),
                scope='Qt application window scene grab; not desktop pixels or physical M1 proof')


def create_dmg(app, dmg):
    with tempfile.TemporaryDirectory(prefix='colosseum-dmg-') as directory:
        stage = Path(directory)
        run('ditto', app, stage / 'Colosseum.app')
        (stage / 'Applications').symlink_to('/Applications')
        run('hdiutil', 'create', '-volname', 'Colosseum', '-srcfolder', stage,
            '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-fs', 'HFS+', dmg)
    run('codesign', '--sign', '-', '--identifier', 'world.getcolosseum.Colosseum.dmg', dmg)
    run('codesign', '--verify', '--strict', dmg)
    run('hdiutil', 'verify', dmg)


def copy_dmg_app(dmg, cwd, expected_symlinks):
    mount = cwd / 'mounted'
    mount.mkdir()
    run('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', mount, dmg)
    try:
        app = mount / 'Colosseum.app'
        applications = mount / 'Applications'
        if not app.is_dir() or not applications.is_symlink() or os.readlink(applications) != '/Applications':
            raise RuntimeError('DMG must contain Colosseum.app and a shortcut to /Applications')
        visible_entries = {path.name for path in mount.iterdir() if not path.name.startswith('.')}
        if visible_entries != {'Colosseum.app', 'Applications'}:
            raise RuntimeError(f'Unexpected DMG root entries: {sorted(visible_entries)}')
        run('codesign', '--verify', '--deep', '--strict', '--verbose=2', app)
        symlinks = sum(path.is_symlink() for path in app.rglob('*'))
        if symlinks != expected_symlinks:
            raise RuntimeError(f'DMG app symlink count {symlinks} differs from ZIP audit {expected_symlinks}')
        run('ditto', app, cwd / 'Colosseum.app')
    finally:
        run('hdiutil', 'detach', mount)
    return dict(status='PASS', symlinks=symlinks, applications='/Applications', detached=True)


def smoke(output, *, archive=None, dmg=None):
    environment = {key: value for key, value in os.environ.items()
                   if not key.startswith(('QT', 'QML', 'COLOSSEUM_', 'DYLD_', 'MACOSX_'))}
    report = dict(archive='NOT RUN', version='NOT RUN', gui='NOT RUN', normal_quit='NOT RUN',
                  rendered_window='NOT RUN',
                  profile_isolation='NOT RUN', physical_m1_playback_gpu_audio='NOT RUN')
    try:
        identity_path = output / 'BUILD-IDENTITY.json'
        app_version = release_version(json.loads(identity_path.read_text()) if identity_path.is_file() else {})
        with tempfile.TemporaryDirectory(prefix='colosseum-smoke-') as directory:
            cwd = Path(directory)
            # Exercise the actual archive from a fresh path outside source/build.
            if archive is None:
                archive = output / f'Colosseum-{app_version}-macOS-arm64-preview.zip'
            report['archive'] = 'FAIL'
            report['archive_audit'] = verify_archive(archive)
            report['archive'] = 'PASS'
            if dmg is None:
                run('ditto', '-x', '-k', archive, cwd)
            else:
                report['dmg_mount'] = 'FAIL'
                report['dmg_mount'] = copy_dmg_app(dmg, cwd, report['archive_audit']['symlinks'])
            app = cwd / 'Colosseum.app'
            run('codesign', '--verify', '--deep', '--strict', '--verbose=2', app)
            executable = app / 'Contents/MacOS/colosseum'
            report['version'] = 'FAIL'
            result = subprocess.run([str(executable), '--version'], cwd=cwd, env=environment,
                                    capture_output=True, text=True, timeout=30)
            if result.returncode or result.stdout.strip() != f'Colosseum {app_version}':
                raise RuntimeError(f'--version failed: {result}')
            report['version'] = 'PASS'
            if tuple(map(int, app_version.split('.'))) >= (1, 9, 1):
                fixture = Path(__file__).resolve().parents[2] / 'tests/cinematic-page.png'
                result = subprocess.run([str(executable), '--check-cinematic', str(fixture)], cwd=cwd,
                                        env=environment, capture_output=True, text=True, timeout=150)
                if result.returncode or 'Cinematic Reading:' not in result.stdout:
                    raise RuntimeError(f'Installed Cinematic Reading failed: {result}')
                report['cinematic'] = result.stdout.strip()
                print(report['cinematic'])
                checker = fixture.parent / 'installer/packaged_media.py'
                report['read_along'] = subprocess.check_output(
                    [sys.executable, str(checker), '--app', str(executable),
                     '--engine', str(executable.with_name('colosseum-stream'))],
                    cwd=cwd, env=environment, text=True, timeout=390).strip()
                print(report['read_along'])
            vinyl = require_vinyl_bundle(app, app_version)
            if vinyl is not None:
                verifier = Path(__file__).parents[2] / 'scripts/vinyl/unix-runtime.py'
                command = [sys.executable, str(verifier), 'verify', str(vinyl)]
                if dmg is not None:
                    command.append('--catalogue')
                with (output / 'vinyl-catalogue.log').open('w') as log:
                    subprocess.run(command, cwd=cwd, env=environment, check=True,
                                   stdout=log, stderr=subprocess.STDOUT)
                report['vinyl_catalogue'] = 'PASS: live search' if dmg is not None else 'PASS: bundled runtime'
            # A console user alone does not prove GUI operation, but no console
            # session is an explicit infrastructure block rather than app failure.
            console = subprocess.check_output(['stat', '-f', '%Su', '/dev/console'], text=True).strip()
            if console in ('root', 'loginwindow', ''):
                report['gui'] = report['normal_quit'] = report['rendered_window'] = 'BLOCKED: no logged-in GUI console session'
                if dmg is not None:
                    raise RuntimeError('DMG release smoke requires a logged-in GUI console session')
            else:
                report['gui'] = 'FAIL'
                address = cwd / 'lanista.sock'
                tag = 'mac-preview-' + str(os.getpid())
                environment.update(COLOSSEUM_LANISTA_PIPE=str(address), COLOSSEUM_LANISTA_DRIVE='1',
                                   COLOSSEUM_APPDATA_TAG=tag)
                with (output / 'runtime-startup.log').open('w') as log:
                    process = subprocess.Popen([str(executable)], cwd=cwd, env=environment, stdout=log, stderr=log)
                    try:
                        deadline = time.monotonic() + 120
                        reply, splash = {}, {}
                        while time.monotonic() < deadline and process.poll() is None:
                            try:
                                reply = lanista(address, 'get-state')
                                splash = lanista(address, 'qml-get', {'object': 'bootSplash', 'props': ['visible']})
                                if startup_ready(reply, splash):
                                    break
                            except (OSError, ValueError, RuntimeError):
                                pass
                            time.sleep(1)
                        (output / 'runtime-get-state.json').write_text(json.dumps(reply, indent=2))
                        (output / 'runtime-boot-splash.json').write_text(json.dumps(splash, indent=2))
                        if not startup_ready(reply, splash):
                            raise RuntimeError('Normal launch did not report a visible window and completed boot splash within 120 seconds')
                        report['app_data_root'] = reply.get('appDataRoot')
                        report['cache_root'] = reply.get('cacheRoot')
                        report['profile_isolation'] = 'FAIL'
                        if not isolated_roots(reply, tag):
                            raise RuntimeError('Resolved application/cache roots do not match isolated profile tag')
                        report['profile_isolation'] = 'PASS'
                        report['gui'] = 'PASS: visible window and completed boot splash reported by Lanista only'
                        report['rendered_window'] = 'FAIL'
                        captured = lanista(address, 'get-state', {'grab': {'target': 'window'}})
                        if not isolated_roots(captured, tag):
                            raise RuntimeError('Rendered-window reply changed isolated storage roots')
                        report['rendered_window'] = copy_window_capture(captured, output)
                        if vinyl is not None:
                            sys.path.insert(0, str(Path(__file__).parents[2] / 'tests/installer'))
                            from packaged_ui import open_vinyl

                            report['vinyl_page'] = open_vinyl(lambda name, payload: lanista(address, name, payload))
                        report['normal_quit'] = 'FAIL'
                        lanista(address, 'ui-keypress', {'key': 'Ctrl+Q'})
                        if process.wait(timeout=45) != 0:
                            raise RuntimeError('Application normal quit returned nonzero')
                        report['normal_quit'] = 'PASS'
                    finally:
                        if process.poll() is None:
                            process.terminate()
                            try:
                                process.wait(timeout=10)
                            except subprocess.TimeoutExpired:
                                process.kill()
    except Exception as error:
        report['error'] = str(error)
        raise
    finally:
        (output / 'runtime-smoke.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))


def lanista(address, command, payload=None):
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(5)
        client.connect(str(address))
        client.sendall(json.dumps(dict(seq=1, cmd=command, payload=payload or {})).encode() + b'\n')
        data = b''
        while b'\n' not in data:
            block = client.recv(65536)
            if not block or len(data) > 4 * 1024 * 1024:
                raise RuntimeError('Missing or oversized Lanista reply')
            data += block
        reply = json.loads(data.split(b'\n')[0])
        if reply.get('type') != 'reply':
            raise RuntimeError(str(reply))
        return reply


def release_dmg(receipt_path, output):
    """Package only the signed application built from this release's receipt."""
    receipt = json.loads(receipt_path.read_text())
    app_version = release_version(receipt)
    identity = json.loads((output / 'BUILD-IDENTITY.json').read_text())
    app = output / 'Colosseum.app'
    embedded = json.loads((app / 'Contents/Resources/BUILD-IDENTITY.json').read_text())
    if (not re.fullmatch(r'[0-9a-f]{40}', receipt.get('source_sha', ''))
            or identity.get('source_sha') != receipt['source_sha']
            or identity.get('version') != app_version or embedded != identity):
        raise RuntimeError('Release application identity does not match the source receipt/version')
    require_vinyl_bundle(app, app_version)
    archive = output / f'Colosseum-{app_version}-macOS-arm64-preview.zip'
    verify_archive(archive)
    for binary in macho_files(app):
        require_arm64_only(binary)
    run('codesign', '--verify', '--deep', '--strict', '--verbose=2', app)
    dmg = output / f'Colosseum-{app_version}-macOS-arm64.dmg'
    if dmg.exists():
        raise RuntimeError('Refusing to overwrite a release image')
    create_dmg(app, dmg)
    smoke(output, archive=archive, dmg=dmg)
    (output / (dmg.name + '.sha256')).write_text(sha256_file(dmg) + '  ' + dmg.name + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('package', 'smoke', 'release-dmg'))
    parser.add_argument('--receipt', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    try:
        if args.mode in ('package', 'release-dmg'):
            if args.receipt is None:
                parser.error('--receipt is required for package/release-dmg')
            if args.mode == 'package':
                package(args.receipt, args.output)
            else:
                release_dmg(args.receipt, args.output)
        else:
            smoke(args.output)
    except Exception as error:
        (args.output / (args.mode + '-failure.json')).write_text(json.dumps(dict(status='FAIL', error=str(error)), indent=2))
        raise


if __name__ == '__main__':
    main()
