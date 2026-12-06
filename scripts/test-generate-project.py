import hashlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree


def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


class GenerateProjectTests(unittest.TestCase):
    def test_perf_ui_tests_are_opt_in(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            target = 'RiduStationPerfUITests'
            project = root / 'RiduStation.xcodeproj'
            pbxproj = (project / 'project.pbxproj').read_text()
            self.assertRegex(
                pbxproj,
                rf'{ident(target)} = \{{ isa = PBXNativeTarget;[^}}]*productType = "com.apple.product-type.bundle.ui-testing";',
            )

            perf = ElementTree.parse(project / f'xcshareddata/xcschemes/{target}.xcscheme')
            testables = './TestAction/Testables/TestableReference/BuildableReference'
            workspace = root / 'RiduStation.xcworkspace'
            default = ElementTree.parse(workspace / 'xcshareddata/xcschemes/RiduStation.xcscheme')
            self.assertNotIn(target, [ref.get('BlueprintName') for ref in default.findall(testables)])
            self.assertEqual([ref.get('BlueprintName') for ref in perf.findall(testables)], [target])
            buildables = './BuildAction/BuildActionEntries/BuildActionEntry/BuildableReference'
            self.assertEqual([ref.get('BlueprintName') for ref in perf.findall(buildables)], [target])
            self.assertEqual(perf.find('./TestAction').get('buildConfiguration'), 'Debug')

    def generate_in_temp(self):
        generator = Path(__file__).with_name('generate-project.py')
        directory = tempfile.TemporaryDirectory()
        root = Path(directory.name)
        scripts = root / 'scripts'
        scripts.mkdir()
        command = [sys.executable, str(shutil.copy(generator, scripts))]
        subprocess.run(command, check=True, capture_output=True)
        subprocess.run([*command, '--check'], check=True, capture_output=True)
        return directory, root, command

    def test_app_plist_opts_in_to_high_refresh_rates(self):
        directory, root, command = self.generate_in_temp()
        with directory:
            path = root / 'Apps/RiduStation/Info.plist'
            plist = plistlib.loads(path.read_bytes())
            key = 'CADisableMinimumFrameDurationOnPhone'
            self.assertIs(plist.get(key), True)

            del plist[key]
            path.write_bytes(plistlib.dumps(plist))
            result = subprocess.run([*command, '--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('Generated file differs: Apps/RiduStation/Info.plist', result.stderr)

    def test_app_plist_registers_station_refresh(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            plist = plistlib.loads((root / 'Apps/RiduStation/Info.plist').read_bytes())
            self.assertEqual(plist.get('BGTaskSchedulerPermittedIdentifiers'), ['com.kaush.ridustation.refresh'])
            self.assertIn('fetch', plist.get('UIBackgroundModes', []))

    def test_release_targets_have_the_launch_version(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            project = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()
            for target in ('RiduStation', 'RiduStationWidgets'):
                config = next(line for line in project.splitlines() if ident(target + 'Release') in line
                              and 'XCBuildConfiguration;' in line)
                self.assertIn('MARKETING_VERSION = 1.0.0;', config)

    def test_check_detects_plist_drift_without_writing(self):
        directory, root, command = self.generate_in_temp()
        with directory:
            for relative in ('Apps/RiduStation/Info.plist', 'Extensions/RiduStationWidgets/Info.plist'):
                plist = plistlib.loads((root / relative).read_bytes())
                self.assertIs(plist['ITSAppUsesNonExemptEncryption'], False, relative)

            path = root / 'Apps/RiduStation/Info.plist'
            plist = plistlib.loads(path.read_bytes())
            plist['ITSAppUsesNonExemptEncryption'] = True
            modified = plistlib.dumps(plist)
            path.write_bytes(modified)

            result = subprocess.run([*command, '--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1, f'Edited plist accepted: {result.stdout}')
            self.assertIn('Apps/RiduStation/Info.plist', result.stderr)
            self.assertEqual(path.read_bytes(), modified)

    def test_privacy_manifests_generated_wired_and_checked(self):
        directory, root, command = self.generate_in_temp()
        with directory:
            expected_types = [
                {
                    'NSPrivacyAccessedAPIType': 'NSPrivacyAccessedAPICategoryUserDefaults',
                    'NSPrivacyAccessedAPITypeReasons': ['CA92.1', '1C8F.1'],
                },
                {
                    'NSPrivacyAccessedAPIType': 'NSPrivacyAccessedAPICategoryFileTimestamp',
                    'NSPrivacyAccessedAPITypeReasons': ['C617.1'],
                },
            ]
            manifests = (
                ('RiduStation', 'Apps/RiduStation/PrivacyInfo.xcprivacy'),
                ('RiduStationWidgets', 'Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy'),
            )
            pbxproj = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()

            for target, relative in manifests:
                manifest = plistlib.loads((root / relative).read_bytes())
                self.assertIs(manifest['NSPrivacyTracking'], False, relative)
                self.assertEqual(manifest['NSPrivacyTrackingDomains'], [], relative)
                self.assertEqual(manifest['NSPrivacyCollectedDataTypes'], [], relative)
                self.assertEqual(manifest['NSPrivacyAccessedAPITypes'], expected_types, relative)

                ref_id = ident(relative)
                build_id = ident(relative + '-build')
                phase_id = ident(target + '-resources')
                self.assertRegex(
                    pbxproj,
                    rf'{ref_id} = \{{ isa = PBXFileReference; lastKnownFileType = text\.xml; path = {re.escape(relative)};',
                )
                self.assertRegex(pbxproj, rf'{build_id} = \{{ isa = PBXBuildFile; fileRef = {ref_id}; \}};')
                self.assertRegex(
                    pbxproj,
                    rf'{phase_id} = \{{ isa = PBXResourcesBuildPhase;[^}}]*files = \([^)]*{build_id}[^)]*\);',
                )

            widget_privacy = root / 'Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy'
            modified = plistlib.dumps({'NSPrivacyTracking': True})
            widget_privacy.write_bytes(modified)

            result = subprocess.run([*command, '--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1, f'Edited privacy manifest accepted: {result.stdout}')
            self.assertIn('Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy', result.stderr)
            self.assertEqual(widget_privacy.read_bytes(), modified)

    def test_targeted_device_family_is_iphone_only(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            pbxproj = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()
            families = re.findall(r'TARGETED_DEVICE_FAMILY = ([^;]+);', pbxproj)
            self.assertEqual(len(families), 8)
            self.assertTrue(all(value == '1' for value in families), families)
            self.assertNotIn('TARGETED_DEVICE_FAMILY = "1,2";', pbxproj)

            app_plist = plistlib.loads((root / 'Apps/RiduStation/Info.plist').read_bytes())
            self.assertNotIn('UISupportedInterfaceOrientations~ipad', app_plist)
            self.assertEqual(app_plist['UISupportedInterfaceOrientations'], ['UIInterfaceOrientationPortrait'])


if __name__ == '__main__':
    unittest.main()
