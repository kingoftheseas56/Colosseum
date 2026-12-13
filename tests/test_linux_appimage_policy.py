import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import sys

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('package_appimage', ROOT / 'tools/linux-release/package_appimage.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
sys.path.insert(0, str(ROOT / 'tools/linux-release'))
from check_package import baseline_library_name
from assemble import HOST_NSS, system_library


class AppImageIdentityTests(unittest.TestCase):
    def test_higher_compression_is_opt_in(self):
        self.assertEqual(module.compression_arguments(False), ['--comp', 'zstd'])
        self.assertEqual(module.compression_arguments(True),
                         ['--comp', 'zstd', '--mksquashfs-opt=-b', '--mksquashfs-opt=1M',
                          '--mksquashfs-opt=-Xcompression-level', '--mksquashfs-opt=19'])

    def test_arch_absolute_loader_remains_system_baseline(self):
        self.assertTrue(baseline_library_name('ld-linux-x86-64.so.2'))
        self.assertTrue(baseline_library_name('/lib64/ld-linux-x86-64.so.2'))
        self.assertTrue(baseline_library_name('/usr/lib64/ld-linux-x86-64.so.2'))

    def test_absolute_nonbaseline_and_untrusted_loader_paths_rejected(self):
        for name in ['/usr/lib/libssl.so.3', '/tmp/ld-linux-x86-64.so.2', '/lib64/not-the-loader.so', 'usr/lib64/ld-linux-x86-64.so.2']:
            self.assertFalse(baseline_library_name(name), name)

    def test_nss_libraries_and_runtime_modules_are_host_provided(self):
        for name in ('libnss3.so', 'libnssutil3.so', 'libsmime3.so', 'libnspr4.so',
                     'libplc4.so', 'libplds4.so', 'libsoftokn3.so', 'libfreeblpriv3.so',
                     'libfreebl3.so', 'libnssckbi.so', 'libssl3.so.1'):
            with self.subTest(name=name):
                self.assertTrue(system_library(name))
                self.assertTrue(baseline_library_name(name))
                self.assertIsNotNone(HOST_NSS.fullmatch(name))
        for name in ('libssl.so.3', 'libnss_resolve.so.2', 'libfreebl3.so.backup'):
            self.assertFalse(system_library(name), name)

    def test_changed_or_missing_original_file_rejected(self):
        original = {'AppRun': {'sha256': 'original', 'mode': 493}}
        for final in [{}, {'AppRun': {'sha256': 'changed', 'mode': 493}}, {'AppRun': {'sha256': 'original', 'mode': 420}}]:
            with self.assertRaisesRegex(RuntimeError, 'payload changed'):
                module.assert_unchanged(original, final)

    def test_only_packaging_additions_allowed(self):
        original = {'AppRun': {'sha256': 'original', 'mode': 493}}
        module.assert_unchanged(original, dict(original, **{'colosseum.desktop': {}, 'colosseum.svg': {}, '.DirIcon': {}, 'APPIMAGE-PACKAGING.json': {}}))
        with self.assertRaisesRegex(RuntimeError, 'Unexpected'):
            module.assert_unchanged(original, dict(original, **{'usr/bin/other-runtime': {}}))

    def test_cross_source_qml_or_abi_drift_rejected(self):
        baseline = dict(status='PASS', source_commit='source', executable_sha256='binary', qml_fingerprint='qml', elf_count=503,
                        required_symbol_versions_max={'GLIBC': '2.38', 'GLIBCXX': '3.4.32', 'CXXABI': '1.3.13'})
        module.assert_audit(baseline, baseline)
        for key, value in [('status', 'FAIL'), ('source_commit', 'other'), ('qml_fingerprint', 'other'), ('executable_sha256', 'other'), ('elf_count', 502), ('required_symbol_versions_max', {'GLIBC': '2.40'})]:
            changed = dict(baseline)
            changed[key] = value
            with self.assertRaisesRegex(RuntimeError, 'audit differs'):
                module.assert_audit(changed, baseline)

    def test_real_inventory_detects_changed_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'AppRun').write_text('original')
            original = module.inventory(root)
            (root / 'AppRun').write_text('changed')
            with self.assertRaises(RuntimeError):
                module.assert_unchanged(original, module.inventory(root))

    def test_pins_keep_same_checked_source_and_floor(self):
        pins = module.PINS
        self.assertEqual(pins['version'], '1.6.0')
        self.assertEqual(pins['application_source_commit'], 'b100ac11dfcfdb842409eaf7b2d0883505c0eaef')
        self.assertEqual(pins['appdir_run'], '47342759297')
        self.assertEqual(pins['supported_glibc_floor'], '2.39')
        self.assertEqual(pins['appdir_sha256'], '8bddba062d6ff616d979eb014439c41c0ff673d51f2356a62953fd4ced13b938')
        for key in ['appimagetool', 'runtime']:
            self.assertRegex(pins[key]['sha256'], r'^[0-9a-f]{64}$')


if __name__ == '__main__':
    unittest.main()
