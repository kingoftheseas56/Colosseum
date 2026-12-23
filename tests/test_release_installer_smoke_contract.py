from pathlib import Path
import re
import unittest

from scripts.update.generate_update_manifest import load_presentation

ROOT = Path(__file__).resolve().parents[1]


class ReleaseInstallerSmokeContract(unittest.TestCase):
    def test_development_version_keeps_published_1_3_smoke_default(self):
        cmake = (ROOT / 'native/CMakeLists.txt').read_text(encoding='utf-8')
        workflow = (ROOT / '.github/workflows/release-installer-smoke.yml').read_text(encoding='utf-8')
        version = re.search(r'^project\(colosseum VERSION (\d+)\.(\d+)\.(\d+) ', cmake, re.MULTILINE)
        self.assertIsNotNone(version)
        self.assertGreaterEqual(tuple(map(int, version.groups())), (1, 5, 0))
        # Published installer qualification still defaults to the approved 1.3.0;
        # development candidates do not publish or rewrite that release record.
        self.assertIn("default: \"1.3.0\"", workflow)
        for relative in ('native/update/UpdateReleaseClient.cpp', 'native/update/UpdateDownload.cpp', 'native/main.cpp'):
            source = (ROOT / relative).read_text(encoding='utf-8')
            self.assertNotIn('Colosseum/1.1.4', source, relative)
        self.assertTrue((ROOT / 'docs/release-notes/v1.3.0.md').is_file())
        current = load_presentation(ROOT / 'release/presentation/1.3.0.json', '1.3.0')
        self.assertEqual(current['title'], 'Colosseum 1.3.0')
        self.assertEqual(len(current['highlights']), 6)
        self.assertEqual(current['highlights'][0]['section'], 'NUVIO')
        self.assertTrue((ROOT / 'docs/release-notes/v1.1.9.md').is_file())
        self.assertTrue((ROOT / 'release/presentation/1.1.9.json').is_file())
        presentation = load_presentation(ROOT / 'release/presentation/1.1.9.json', '1.1.9')
        self.assertEqual(presentation['title'], 'Colosseum 1.1.9')
        self.assertTrue(any(item['section'] == 'CONTENT API' for item in presentation['highlights']))
        notes = (ROOT / 'docs/release-notes/v1.1.9.md').read_text(encoding='utf-8').lower()
        # Existing 1.1.8 clients require the manual first-party migration.
        self.assertIn('1.1.8', notes)
        self.assertIn('manual', notes)

    def test_installer_branding_is_product_named_and_iconed(self):
        installer = (ROOT / 'scripts/installer/colosseum.nsi').read_text(encoding='utf-8')
        self.assertIn('Name "Colosseum"', installer)
        self.assertIn('Caption "Colosseum"', installer)
        self.assertIn('UninstallCaption "Colosseum"', installer)
        self.assertIn('!define MUI_ICON "${STAGE}\\assets\\icons\\colosseum.ico"', installer)
        self.assertIn('!define MUI_UNICON "${STAGE}\\assets\\icons\\colosseum.ico"', installer)
        self.assertTrue((ROOT / 'assets/icons/colosseum.ico').is_file())

    def test_nuvio_helper_and_required_notices_are_staged_for_windows_installer(self):
        package = (ROOT / 'scripts/installer/package_release.sh').read_text(encoding='utf-8')
        installer = (ROOT / 'scripts/installer/colosseum.nsi').read_text(encoding='utf-8')
        for token in (
            'colosseum-nuvio-host.exe',
            'native/nuvio/vendor/quickjs/LICENSE',
            'native/nuvio/vendor/js/licenses',
            'NUVIO_LICENSES="$STAGE/licenses/Nuvio"',
            '"$NUVIO_LICENSES/QuickJS/LICENSE"',
            '"$NUVIO_LICENSES/JS/"',
        ):
            self.assertIn(token, package)
        self.assertIn('File /r "${STAGE}\\*.*"', installer)
        self.assertTrue((ROOT / 'native/nuvio/vendor/quickjs/LICENSE').is_file())
        js_licenses = ROOT / 'native/nuvio/vendor/js/licenses'
        self.assertTrue(js_licenses.is_dir() and any(path.is_file() for path in js_licenses.rglob('*')))

    def test_github_workflow_runs_exact_installer_smoke_on_windows(self):
        workflow = (ROOT / '.github/workflows/release-installer-smoke.yml').read_text(encoding='utf-8')
        script = (ROOT / 'tests/installer/release_installer_smoke.ps1').read_text(encoding='utf-8')
        self.assertIn('workflow_dispatch:', workflow)
        self.assertIn('runs-on: windows-latest', workflow)
        self.assertIn('source_sha', workflow)
        self.assertIn('persist-credentials: false', workflow)
        self.assertIn('git fetch origin master', workflow)
        self.assertIn('git merge-base --is-ancestor', workflow)
        self.assertNotIn("ref: ${{ inputs.source_sha", workflow)
        self.assertIn('qtimageformats', workflow)
        self.assertIn('curl.exe --fail --location --retry 5 --retry-all-errors --retry-delay 2', workflow)
        self.assertIn('actions/upload-artifact', workflow)
        self.assertIn('actions/download-artifact', workflow)
        self.assertIn('release_installer_smoke.ps1', workflow)
        self.assertIn('--version', script)
        self.assertIn('binary version', script)
        main = (ROOT / 'native/main.cpp').read_text(encoding='utf-8')
        self.assertIn('--version', main)
        for token in ('DisplayVersion', 'Qt6Core.dll', 'qwindows.dll', 'qwebp.dll',
                      'QtWebEngineProcess.exe', 'colosseum-stream.exe', 'COLOSSEUM_APPDATA_TAG',
                      'uninstall.exe', 'SHA256'):
            self.assertIn(token, script)


if __name__ == '__main__':
    unittest.main()
