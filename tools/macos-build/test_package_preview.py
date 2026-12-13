#!/usr/bin/env python3
"""Portable adverse fixtures for the Mac packaging boundary; no Mac build claim."""
import importlib.util
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import zipfile
import stat
import json
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, call, patch

spec = importlib.util.spec_from_file_location('package_preview', Path(__file__).with_name('package-preview.py'))
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)


class PackagingBoundary(unittest.TestCase):
    def release_inputs(self, root, version='1.4.0'):
        identity = dict(version=version, source_sha='a' * 40)
        receipt = root / 'build-receipt.json'
        receipt.write_text(json.dumps(identity))
        (root / 'BUILD-IDENTITY.json').write_text(json.dumps(identity))
        resources = root / 'Colosseum.app/Contents/Resources'
        resources.mkdir(parents=True)
        (resources / 'BUILD-IDENTITY.json').write_text(json.dumps(identity))
        executable = resources.parent / 'MacOS/colosseum'
        executable.parent.mkdir()
        executable.write_bytes(b'\xcf\xfa\xed\xfe')
        archive = root / f'Colosseum-{version}-macOS-arm64-preview.zip'
        archive.write_bytes(b'checked archive')
        return receipt, archive

    def test_160_dmg_rejects_a_bundle_without_the_vinyl_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            receipt, _ = self.release_inputs(root, '1.6.0')
            with patch.object(package, 'verify_archive'), patch.object(package, 'run'), \
                    patch.object(package, 'create_dmg', side_effect=AssertionError('DMG creation started')):
                with self.assertRaisesRegex(RuntimeError, 'Vinyl runtime'):
                    package.release_dmg(receipt, root)

    def test_release_dmg_rejects_stale_source_and_version_before_packaging(self):
        self.assertTrue(callable(getattr(package, 'release_dmg', None)))
        for field, value in [('source_sha', 'b' * 40), ('version', '1.2.0')]:
            with self.subTest(field=field), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                receipt, _ = self.release_inputs(root)
                identity = json.loads((root / 'BUILD-IDENTITY.json').read_text())
                identity[field] = value
                (root / 'BUILD-IDENTITY.json').write_text(json.dumps(identity))
                with patch.object(package, 'create_dmg') as create:
                    with self.assertRaisesRegex(RuntimeError, 'identity'):
                        package.release_dmg(receipt, root)
                    create.assert_not_called()

    def test_release_dmg_checks_embedded_identity_and_smokes_mounted_copy(self):
        self.assertTrue(callable(getattr(package, 'release_dmg', None)))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            receipt, archive = self.release_inputs(root)
            dmg = root / 'Colosseum-1.4.0-macOS-arm64.dmg'
            with patch.object(package, 'run', return_value='arm64') as run, \
                    patch.object(package, 'verify_archive') as audit, \
                    patch.object(package, 'create_dmg', side_effect=lambda app, image: image.write_bytes(b'dmg')) as create, \
                    patch.object(package, 'smoke') as smoke:
                package.release_dmg(receipt, root)
            audit.assert_called_once_with(archive)
            create.assert_called_once_with(root / 'Colosseum.app', dmg)
            smoke.assert_called_once_with(root, archive=archive, dmg=dmg)
            self.assertTrue((root / (dmg.name + '.sha256')).read_text().endswith('  ' + dmg.name + '\n'))
            app = root / 'Colosseum.app'
            self.assertEqual(run.call_args_list, [
                call('lipo', app / 'Contents/MacOS/colosseum', '-archs'),
                call('codesign', '--verify', '--deep', '--strict', '--verbose=2', app),
            ])

    def test_release_dmg_rejects_unthinned_bundle(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            receipt, _ = self.release_inputs(root)
            with patch.object(package, 'verify_archive'), \
                    patch.object(package, 'run', return_value='x86_64 arm64'), \
                    patch.object(package, 'create_dmg') as create:
                with self.assertRaisesRegex(RuntimeError, 'Expected arm64 only'):
                    package.release_dmg(receipt, root)
                create.assert_not_called()

    def test_thinning_preserves_arm64_files_and_replaces_only_verified_slice(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            helper = app / 'Frameworks/QtWebEngineProcess.app/QtWebEngineProcess'
            helper.parent.mkdir(parents=True)
            helper.write_bytes(b'universal helper')
            helper.chmod(0o755)
            mode = stat.S_IMODE(helper.stat().st_mode)
            executable = app / 'colosseum'
            executable.write_bytes(b'arm64')

            def lipo(tool, path, option, *args):
                self.assertEqual(tool, 'lipo')
                if option == '-archs':
                    return 'x86_64 arm64' if path == helper else 'arm64'
                self.assertEqual((path, option, args[:2]), (helper, '-thin', ('arm64', '-output')))
                args[2].write_bytes(b'arm64 slice')
                return ''

            with patch.object(package, 'run', side_effect=lipo) as run:
                thinned = package.thin_bundle_to_arm64(app, [executable, helper])
            self.assertEqual(thinned, [dict(path=str(helper.relative_to(app)), before_bytes=16, after_bytes=11)])
            self.assertEqual(executable.read_bytes(), b'arm64')
            self.assertEqual(helper.read_bytes(), b'arm64 slice')
            self.assertEqual(stat.S_IMODE(helper.stat().st_mode), mode)
            self.assertEqual(list(helper.parent.iterdir()), [helper])
            self.assertEqual(run.call_count, 4)

    def test_thinning_leaves_original_if_lipo_output_fails_architecture_check(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            app.mkdir()
            helper = app / 'QtWebEngineProcess'
            helper.write_bytes(b'universal helper')

            def lipo(tool, path, option, *args):
                if option == '-archs':
                    return 'x86_64 arm64' if path == helper else 'x86_64'
                args[2].write_bytes(b'wrong slice')
                return ''

            with patch.object(package, 'run', side_effect=lipo):
                with self.assertRaisesRegex(RuntimeError, 'Expected arm64 only'):
                    package.thin_bundle_to_arm64(app, [helper])
            self.assertEqual(helper.read_bytes(), b'universal helper')
            self.assertEqual(list(app.iterdir()), [helper])

    def test_thinning_rejects_non_arm64_inputs_before_replacing_files(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory)
            image = app / 'plugin.dylib'
            image.write_bytes(b'binary')
            with patch.object(package, 'run', return_value='x86_64') as run:
                with self.assertRaisesRegex(RuntimeError, 'Unexpected Mach-O architectures'):
                    package.thin_bundle_to_arm64(app, [image])
            run.assert_called_once_with('lipo', image, '-archs')
            self.assertEqual(image.read_bytes(), b'binary')

    def test_release_dmg_uses_signed_app_and_ad_hoc_signs_compressed_image(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app = root / 'Colosseum.app'
            dmg = root / 'Colosseum-1.2.0-macOS-arm64.dmg'
            with patch.object(package, 'run') as run, patch.object(Path, 'symlink_to') as link:
                package.create_dmg(app, dmg)
            stage = run.call_args_list[0].args[-1].parent
            self.assertEqual(run.call_args_list, [
                call('ditto', app, stage / 'Colosseum.app'),
                call('hdiutil', 'create', '-volname', 'Colosseum', '-srcfolder', stage,
                     '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-fs', 'HFS+', dmg),
                call('codesign', '--sign', '-', '--identifier', 'world.getcolosseum.Colosseum.dmg', dmg),
                call('codesign', '--verify', '--strict', dmg),
                call('hdiutil', 'verify', dmg),
            ])
            link.assert_called_once_with('/Applications')

    def test_dmg_smoke_copies_verified_app_and_detaches_on_audit_failure(self):
        for symlinks in (2, 1):
            with self.subTest(symlinks=symlinks), tempfile.TemporaryDirectory() as directory:
                cwd = Path(directory)
                dmg = cwd / 'release.dmg'
                mount = cwd / 'mounted'
                mounted_app = mount / 'Colosseum.app'

                def fake_run(*args):
                    if args[:2] == ('hdiutil', 'attach'):
                        mounted_app.mkdir()
                        (mount / 'Applications').touch()

                with patch.object(package, 'run', side_effect=fake_run) as run, \
                        patch.object(Path, 'is_symlink', return_value=True), \
                        patch.object(package.os, 'readlink', return_value='/Applications'), \
                        patch.object(Path, 'rglob', return_value=[mount / 'link'] * symlinks):
                    if symlinks == 2:
                        report = package.copy_dmg_app(dmg, cwd, expected_symlinks=2)
                        self.assertEqual(report['symlinks'], 2)
                        run.assert_any_call('codesign', '--verify', '--deep', '--strict', '--verbose=2', mounted_app)
                        run.assert_any_call('ditto', mounted_app, cwd / 'Colosseum.app')
                    else:
                        with self.assertRaisesRegex(RuntimeError, 'symlink count'):
                            package.copy_dmg_app(dmg, cwd, expected_symlinks=2)
                        self.assertFalse(any(c.args[0] == 'ditto' for c in run.call_args_list))
                self.assertEqual(run.call_args_list[0],
                                 call('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', mount, dmg))
                self.assertEqual(run.call_args_list[-1], call('hdiutil', 'detach', mount))

    @unittest.skipUnless(sys.platform == 'darwin', 'requires actual Xcode Mach-O tools')
    def test_real_xcode_macho_inspection_tool_contract(self):
        with tempfile.TemporaryDirectory(prefix='colosseum-macho-contract-') as directory:
            root = Path(directory)
            source = root / 'contract.c'
            binary = root / 'contract-arm64'
            source.write_text('int main(void) { return 0; }\n')
            subprocess.run(['xcrun', 'clang', '-arch', 'arm64', '-arch', 'x86_64', '-mmacosx-version-min=26.1',
                            '-x', 'c', str(source), '-o', str(binary)], check=True,
                           capture_output=True, text=True)
            self.assertEqual(package.macho_architectures(binary), {'arm64', 'x86_64'})
            self.assertEqual(len(package.thin_bundle_to_arm64(root, [binary])), 1)
            package.require_arm64_only(binary)
            dependencies, rpaths, minimums = package.inspect_macho(binary)
            self.assertTrue(minimums)
            self.assertTrue(all(package.version(value) <= package.version('26.1') for value in minimums))
            self.assertIn('/usr/lib/libSystem.B.dylib', dependencies)
            self.assertTrue(all(package.system_path(dependency) for dependency in dependencies))
            self.assertEqual(rpaths, [])

    def test_sqlite_only_deployment_retains_required_driver_and_audits_omissions(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            drivers = app / 'Contents/PlugIns/sqldrivers'
            drivers.mkdir(parents=True)
            for name in ('libqsqlite.dylib', 'libqsqlpsql.dylib', 'libqsqlmimer.dylib', 'libqsqlodbc.dylib'):
                (drivers / name).write_bytes(name.encode())
            report = package.select_sqlite_driver(app)
            self.assertEqual(report['retained'], ['libqsqlite.dylib'])
            self.assertEqual(len(report['omitted']), 3)
            self.assertEqual(list(drivers.iterdir()), [drivers / 'libqsqlite.dylib'])
            self.assertEqual((drivers / 'libqsqlite.dylib').read_bytes(), b'libqsqlite.dylib')

    def test_sqlite_policy_fails_closed_without_required_plugin_or_on_unexpected_entry(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            with self.assertRaises(RuntimeError):
                package.select_sqlite_driver(app)
            drivers = app / 'Contents/PlugIns/sqldrivers'
            drivers.mkdir(parents=True)
            (drivers / 'libqsqlpsql.dylib').write_bytes(b'postgres')
            with self.assertRaises(RuntimeError):
                package.select_sqlite_driver(app)
            self.assertTrue((drivers / 'libqsqlpsql.dylib').exists())
            (drivers / 'libqsqlite.dylib').write_bytes(b'sqlite')
            (drivers / 'unreviewed.dylib').write_bytes(b'unknown')
            with self.assertRaises(RuntimeError):
                package.select_sqlite_driver(app)
            self.assertTrue((drivers / 'libqsqlpsql.dylib').exists())

    def test_archive_crc_paths_and_contained_framework_symlinks(self):
        with tempfile.TemporaryDirectory() as directory:
            archive = Path(directory) / 'preview.zip'
            with zipfile.ZipFile(archive, 'w') as z:
                z.writestr('Colosseum.app/Contents/MacOS/colosseum', b'executable')
                z.writestr('Colosseum.app/Contents/Frameworks/QtCore.framework/Versions/A/QtCore', b'dylib')
                link = zipfile.ZipInfo('Colosseum.app/Contents/Frameworks/QtCore.framework/Versions/Current')
                link.create_system = 3
                link.external_attr = (stat.S_IFLNK | 0o777) << 16
                z.writestr(link, 'A')
                alias = zipfile.ZipInfo('Colosseum.app/Contents/Frameworks/QtCore.framework/QtCore')
                alias.create_system = 3
                alias.external_attr = (stat.S_IFLNK | 0o777) << 16
                z.writestr(alias, 'Versions/Current/QtCore')
                z.writestr('__MACOSX/Colosseum.app/Contents/._Info.plist', b'resource-fork')
            result = package.verify_archive(archive)
            self.assertEqual(result['status'], 'PASS')
            self.assertEqual(result['members'], 5)
            self.assertEqual(result['symlinks'], 2)

    def test_archive_rejects_unsafe_members_and_symlink_escapes(self):
        cases = [('/tmp/escape', b'x', False), ('../escape', b'x', False),
                 ('Colosseum.app/../escape', b'x', False), ('wrong.app/file', b'x', False),
                 ('Colosseum.app/Contents/link', b'../../../outside', True),
                 ('Colosseum.app/Contents/link', b'/tmp/outside', True),
                 ('Colosseum.app/Contents/link', b'..\\..\\outside', True)]
        for name, value, symbolic in cases:
            with self.subTest(name=name, value=value), tempfile.TemporaryDirectory() as directory:
                archive = Path(directory) / 'preview.zip'
                with zipfile.ZipFile(archive, 'w') as z:
                    entry = zipfile.ZipInfo(name)
                    if symbolic:
                        entry.create_system = 3
                        entry.external_attr = (stat.S_IFLNK | 0o777) << 16
                    z.writestr(entry, value)
                with self.assertRaises(RuntimeError):
                    package.verify_archive(archive)

    def test_archive_rejects_collisions_and_children_below_symlinks(self):
        for names in [('Colosseum.app/File', 'Colosseum.app/file'),
                      ('Colosseum.app/File', 'Colosseum.app/File'),
                      ('Colosseum.app/Contents/link', 'Colosseum.app/Contents/link/child')]:
            with self.subTest(names=names), tempfile.TemporaryDirectory() as directory:
                archive = Path(directory) / 'preview.zip'
                with zipfile.ZipFile(archive, 'w') as z:
                    for name in names:
                        entry = zipfile.ZipInfo(name)
                        if name.endswith('/link'):
                            entry.create_system = 3
                            entry.external_attr = (stat.S_IFLNK | 0o777) << 16
                        z.writestr(entry, b'other')
                with self.assertRaises(RuntimeError):
                    package.verify_archive(archive)

    def test_archive_resolves_symlink_chains_before_parent_traversal(self):
        cases = [
            {'Colosseum.app/B': '.', 'Colosseum.app/Contents/Frameworks/A': '../../B/../outside'},
            {'Colosseum.app/A': 'B', 'Colosseum.app/B': 'A'},
        ]
        for links in cases:
            with self.subTest(links=links), tempfile.TemporaryDirectory() as directory:
                archive = Path(directory) / 'preview.zip'
                with zipfile.ZipFile(archive, 'w') as z:
                    z.writestr('Colosseum.app/Contents/MacOS/colosseum', b'executable')
                    for name, target in links.items():
                        entry = zipfile.ZipInfo(name)
                        entry.create_system = 3
                        entry.external_attr = (stat.S_IFLNK | 0o777) << 16
                        z.writestr(entry, target)
                with self.assertRaises(RuntimeError):
                    package.verify_archive(archive)

    def test_archive_checks_crc(self):
        with tempfile.TemporaryDirectory() as directory:
            archive = Path(directory) / 'preview.zip'
            with zipfile.ZipFile(archive, 'w', zipfile.ZIP_STORED) as z:
                z.writestr('Colosseum.app/file', b'UNIQUE-PAYLOAD')
            archive.write_bytes(archive.read_bytes().replace(b'UNIQUE-PAYLOAD', b'CORRUPT-BYTES!'))
            with self.assertRaises(RuntimeError):
                package.verify_archive(archive)

    def test_window_capture_requires_png_inside_isolated_run_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            data = root / 'profile'
            run = data / 'lanista/runs/test'
            run.mkdir(parents=True)
            image = run / 'frame.png'
            image.write_bytes(b'\x89PNG\r\n\x1a\n' + (13).to_bytes(4, 'big') + b'IHDR'
                              + (1280).to_bytes(4, 'big') + (720).to_bytes(4, 'big'))
            state = dict(appDataRoot=str(data), runDir=str(run), grabPath=str(image))
            output = root / 'output'
            output.mkdir()
            record = package.copy_window_capture(state, output)
            self.assertEqual(record['status'], 'PASS')
            self.assertEqual((output / 'runtime-window.png').read_bytes(), image.read_bytes())
            outside = root / 'outside.png'
            outside.write_bytes(image.read_bytes())
            with self.assertRaises(RuntimeError):
                package.copy_window_capture(dict(state, grabPath=str(outside)), output)
            alias = run / 'alias.png'
            alias.symlink_to(outside)
            with self.assertRaises(RuntimeError):
                package.copy_window_capture(dict(state, grabPath=str(alias)), output)
            image.write_bytes(b'not PNG')
            with self.assertRaises(RuntimeError):
                package.copy_window_capture(state, output)

    def test_smoke_requires_actual_tagged_roots(self):
        tag = 'mac-preview-123'
        name = 'Colosseum-dltest-' + tag
        library = Path(tempfile.gettempdir()) / 'Library'
        valid = {'appDataRoot': str(library / 'Application Support' / name),
                 'cacheRoot': str(library / 'Caches' / name)}
        self.assertTrue(package.isolated_roots(valid, tag))
        for key in valid:
            for wrong in ('', 'relative/' + name, str(library / 'Colosseum'),
                          str(library / name / 'personal')):
                changed = dict(valid, **{key: wrong})
                self.assertFalse(package.isolated_roots(changed, tag))

    def test_smoke_persists_failed_version_gate(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            result = subprocess.CompletedProcess([], 1, stdout='', stderr='dyld failure')
            with patch.object(package, 'verify_archive', return_value={'status': 'PASS'}), \
                    patch.object(package, 'run'), patch.object(package.subprocess, 'run', return_value=result), \
                    self.assertRaises(RuntimeError):
                package.smoke(output)
            report = json.loads((output / 'runtime-smoke.json').read_text())
            self.assertEqual(report['version'], 'FAIL')
            self.assertEqual(report['gui'], 'NOT RUN')
            self.assertIn('dyld failure', report['error'])

    def webengine_fixture(self, root):
        app = root / 'Colosseum.app'
        helper = app / 'Contents/Frameworks/QtWebEngineCore.framework/Helpers/QtWebEngineProcess.app'
        expected_path = helper / 'Contents/Resources/QtWebEngineProcess.entitlements'
        expected_path.parent.mkdir(parents=True)
        expected = {'com.apple.security.cs.allow-jit': True}
        expected_path.write_bytes(plistlib.dumps(expected))
        return app, helper, expected_path, expected, root / 'signing-entitlements.json'

    def test_webengine_entitlements_preserve_sdk_values_and_deduplicate_helpers(self):
        with tempfile.TemporaryDirectory() as directory:
            app, helper, _, expected, report_path = self.webengine_fixture(Path(directory))
            actual = dict(expected, **{'another.existing.sdk.key': True})
            result = subprocess.CompletedProcess([], 0, stdout=plistlib.dumps(actual),
                                                 stderr=b'Executable=QtWebEngineProcess\n')
            with patch.object(Path, 'rglob', return_value=[helper, helper]), patch.object(package.subprocess, 'run', return_value=result) as execute:
                report = package.verify_webengine_entitlements(app, report_path)
            self.assertEqual(report['status'], 'PASS')
            self.assertEqual(len(report['helpers']), 1)
            self.assertEqual(report['helpers'][0]['expected'], expected)
            self.assertEqual(report['helpers'][0]['actual'], actual)
            execute.assert_called_once_with(['codesign', '--display', '--entitlements', '-', '--xml', str(helper.resolve())],
                                            check=False, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertIn('"status": "PASS"', report_path.read_text())

    def test_webengine_entitlements_fail_missing_changed_or_invalid_signed_values(self):
        values = (b'', b'not a plist', plistlib.dumps({}),
                  plistlib.dumps({'com.apple.security.cs.allow-jit': True}, fmt=plistlib.FMT_BINARY),
                  plistlib.dumps({'some.other.entitlement': True}),
                  plistlib.dumps({'com.apple.security.cs.allow-jit': False}),
                  plistlib.dumps({'com.apple.security.cs.allow-jit': 1}))
        for value in values:
            with self.subTest(value=value), tempfile.TemporaryDirectory() as directory:
                app, _, _, _, report_path = self.webengine_fixture(Path(directory))
                result = subprocess.CompletedProcess([], 0, stdout=value, stderr=b'codesign diagnostic\n')
                with patch.object(package.subprocess, 'run', return_value=result), self.assertRaises(Exception):
                    package.verify_webengine_entitlements(app, report_path)
                self.assertIn('"status": "FAIL"', report_path.read_text())

    def test_webengine_entitlements_require_valid_nonempty_sdk_plist(self):
        for value in (None, b'', b'invalid', plistlib.dumps({})):
            with self.subTest(value=value), tempfile.TemporaryDirectory() as directory:
                app, _, expected_path, _, report_path = self.webengine_fixture(Path(directory))
                if value is None:
                    expected_path.unlink()
                else:
                    expected_path.write_bytes(value)
                with patch.object(package.subprocess, 'run') as execute, self.assertRaises(Exception):
                    package.verify_webengine_entitlements(app, report_path)
                execute.assert_not_called()
                self.assertIn('"status": "FAIL"', report_path.read_text())

    def test_webengine_entitlements_require_helper_and_successful_codesign(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app, _, _, expected, report_path = self.webengine_fixture(root)
            result = subprocess.CompletedProcess(['codesign'], 1, stdout=plistlib.dumps(expected), stderr=b'unsigned\n')
            with patch.object(package.subprocess, 'run', return_value=result), self.assertRaises(subprocess.CalledProcessError):
                package.verify_webengine_entitlements(app, report_path)
            with self.assertRaisesRegex(RuntimeError, 'No QtWebEngineProcess.app'):
                package.verify_webengine_entitlements(root / 'absent.app', report_path)
            self.assertIn('"status": "FAIL"', report_path.read_text())

    def test_qt_license_case_aliases_are_copied_once(self):
        qt = MagicMock()
        directories = [MagicMock() for _ in range(3)]
        for directory in directories:
            directory.is_dir.return_value = True
            directory.stat.return_value = SimpleNamespace(st_dev=1, st_ino=42)
        qt.__truediv__.side_effect = directories
        with patch.object(package.shutil, 'copytree') as copy:
            package.copy_qt_license_directories(qt, Path('/notices'))
            copy.assert_called_once_with(directories[0], Path('/notices/Qt-licenses-1'))
        # Distinct source directories retain their contents under unique names.
        qt.__truediv__.side_effect = directories
        directories[2].stat.return_value = SimpleNamespace(st_dev=1, st_ino=43)
        with patch.object(package.shutil, 'copytree') as copy:
            package.copy_qt_license_directories(qt, Path('/notices'))
            self.assertEqual(copy.call_count, 2)
            self.assertEqual(copy.call_args.args[1], Path('/notices/Qt-licenses-2'))

    def test_homebrew_provenance_selects_only_installed_runtime_closure(self):
        def formula(name, dependencies=(), aliases=(), installed=True):
            return dict(name=name, dependencies=list(dependencies), aliases=list(aliases),
                        installed=[{'version': '1'}] if installed else [])
        metadata = [formula('mpv', ('ffmpeg',)), formula('ffmpeg', ('ssl-alias',)),
                    formula('openssl@3', ('mpv',), ('ssl-alias',)),
                    formula('python'), formula('llvm'), formula('old-keg', installed=False)]
        selected = package.runtime_formula_closure(metadata, roots=('mpv',))
        self.assertEqual([entry['name'] for entry in selected], ['ffmpeg', 'mpv', 'openssl@3'])
        with self.assertRaisesRegex(RuntimeError, 'absent from installed'):
            package.runtime_formula_closure(metadata, roots=('old-keg',))
        metadata[1]['dependencies'].append('missing-runtime')
        with self.assertRaisesRegex(RuntimeError, 'missing-runtime'):
            package.runtime_formula_closure(metadata, roots=('mpv',))

    def test_gui_requires_visible_window_and_completed_boot_splash(self):
        state = {'windows': [{'visible': True, 'width': 1280, 'height': 720}]}
        for splash in ({}, {'props': {}}, {'props': {'visible': True}}, {'props': {'visible': 'false'}}):
            self.assertFalse(package.startup_ready(state, splash))
        completed = {'props': {'visible': False}}
        self.assertTrue(package.startup_ready(state, completed))
        self.assertFalse(package.startup_ready({'windows': []}, completed))
        state['windows'][0]['visible'] = False
        self.assertFalse(package.startup_ready(state, completed))

    def test_audit_traverses_helper_context_and_rejects_newer_minimum(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            helper_app = app / 'Contents/Frameworks/Engine.app'
            main = app / 'Contents/MacOS/colosseum'
            helper = helper_app / 'Contents/MacOS/engine'
            library = app / 'Contents/Frameworks/libshared.dylib'
            for path in (main, helper, library):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b'\xcf\xfa\xed\xfe' + b'fixture')
            for bundle, name in ((app, 'colosseum'), (helper_app, 'engine')):
                with (bundle / 'Contents/Info.plist').open('wb') as stream:
                    plistlib.dump({'CFBundleExecutable': name}, stream)
            metadata = {}
            for path in (main, helper, library):
                anchor = '@loader_path/' + os.path.relpath(library.parent, path.parent)
                metadata[path.resolve()] = (['@rpath/libshared.dylib'] if path != library else [], [anchor], ['26.1'])
            def header(*args):
                return 'EXECUTE' if Path(args[-1]).resolve() in (main.resolve(), helper.resolve()) else 'DYLIB'
            with patch.object(package, 'inspect_macho', side_effect=lambda path: metadata[path.resolve()]), patch.object(package, 'run', side_effect=header):
                report = package.audit(app)
                self.assertEqual(report['executable_count'], 2)
                self.assertEqual(report['macho_count'], 3)
                self.assertEqual({edge['executable'] for edge in report['edges']},
                                 {str(main.relative_to(app)), str(helper.relative_to(app))})
                metadata[library.resolve()] = ([], metadata[library.resolve()][1], ['26.2'])
                with self.assertRaisesRegex(RuntimeError, 'incompatible macOS minimum'):
                    package.audit(app)
                metadata[library.resolve()] = ([], metadata[library.resolve()][1], [])
                with self.assertRaisesRegex(RuntimeError, 'Missing'):
                    package.audit(app)

    def test_load_commands_distinguish_id_and_dependency(self):
        commands = '''Load command 0
          cmd LC_ID_DYLIB
         name /opt/homebrew/lib/libself.dylib (offset 24)
Load command 1
          cmd LC_LOAD_DYLIB
         name @rpath/libchild.dylib (offset 24)
Load command 2
          cmd LC_RPATH
         path @loader_path/../Frameworks (offset 12)
Load command 3
          cmd LC_BUILD_VERSION
     platform 1
        minos 26.1
          sdk 26.2
'''
        self.assertEqual(package.parse_load_commands(commands),
                         (['@rpath/libchild.dylib'], ['@loader_path/../Frameworks'], ['26.1']))
        self.assertGreater(package.version('26.2'), package.version('26.1'))
        with self.assertRaisesRegex(RuntimeError, 'Non-macOS'):
            package.parse_load_commands(commands.replace('platform 1', 'platform 2'))

    def test_closure_rejects_missing_external_and_ambiguous_dependencies(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Colosseum.app'
            loader = app / 'Contents/MacOS/colosseum'
            loader.parent.mkdir(parents=True)
            loader.touch()
            frameworks = app / 'Contents/Frameworks'
            frameworks.mkdir()
            child = frameworks / 'libchild.dylib'
            child.touch()
            resolve = lambda name, paths=(frameworks,): package.resolve_dependency(name, loader, loader, paths, app)
            self.assertEqual(resolve('@rpath/libchild.dylib'), child.resolve())
            self.assertIsNone(resolve('/usr/lib/libSystem.B.dylib'))
            for name in ('/opt/homebrew/lib/libchild.dylib', '@rpath/missing.dylib',
                         '/usr/lib/../../opt/homebrew/lib/libchild.dylib',
                         '@loader_path/../../../outside.dylib', 'libchild.dylib'):
                with self.subTest(name=name), self.assertRaises(RuntimeError):
                    resolve(name)
            second = app / 'Contents/other'
            second.mkdir()
            (second / child.name).touch()
            with self.assertRaisesRegex(RuntimeError, 'ambiguous'):
                resolve('@rpath/libchild.dylib', (frameworks, second))

    def test_nested_executable_path_uses_helper_context(self):
        app = Path('/bundle/Colosseum.app')
        helper = app / 'Contents/Frameworks/QtWebEngineCore.framework/Helpers/QtWebEngineProcess.app/Contents/MacOS/QtWebEngineProcess'
        loader = app / 'Contents/Frameworks/libshared.dylib'
        self.assertEqual(package.expand_anchor('@executable_path/../Frameworks', loader, helper), helper.parent / '../Frameworks')
        self.assertNotEqual(package.expand_anchor('@executable_path/../Frameworks', loader, helper), loader.parent / '../Frameworks')

    def test_resource_stage_preserves_qml_and_only_selected_data(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, app = root / 'source', root / 'Colosseum.app'
            for name in ('qml', 'assets', 'resources', 'data'):
                (source / name).mkdir(parents=True)
            (source / 'qml/Main.qml').write_bytes(b'import QtQuick\nItem {}\n')
            (source / 'qml/helper.js').write_text('function value() { return 1; }')
            (source / 'resources/reader-vendor.html').write_text('reader')
            (source / 'data/title-identities-v1.json').write_text('{}')
            (source / 'data/private.db').write_text('never package')
            macos = app / 'Contents/MacOS'
            (macos / 'scripts/vinyl').mkdir(parents=True)
            (macos / 'colosseum').touch()
            (macos / 'qml-build.manifest').write_text('schema=1\n')
            (macos / 'scripts/vinyl/provider.py').write_text('provider')
            runtime = package.stage_runtime(source, app)
            self.assertEqual((runtime / 'qml/Main.qml').read_bytes(), (source / 'qml/Main.qml').read_bytes())
            self.assertTrue((runtime / 'qml/helper.js').is_file())
            self.assertTrue((runtime / 'scripts/vinyl/provider.py').is_file())
            self.assertEqual([path.name for path in (runtime / 'data').iterdir()], ['title-identities-v1.json'])
            self.assertEqual([path.name for path in macos.iterdir()], ['colosseum'])
            self.assertFalse((app / 'Contents/Resources/qml/Main.qml').exists())


if __name__ == '__main__':
    unittest.main()
