import hashlib
import plistlib
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree


def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


HAS_PLUTIL = sys.platform == "darwin" or shutil.which("plutil") is not None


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

    def test_cloudkit_container_key_follows_the_apps_icloud_entitlement(self):
        generator = runpy.run_path(str(Path(__file__).with_name('generate-project.py')))
        group = {'com.apple.security.application-groups': ['group.com.example']}
        container = {'com.apple.developer.icloud-container-identifiers': ['iCloud.com.example']}
        services = 'com.apple.developer.icloud-services'
        info = generator['cloudkit_info']
        self.assertEqual(info(group), {})
        self.assertEqual(info({**group, **container, services: ['CloudDocuments']}), {})
        self.assertEqual(info({**group, **container, services: ['CloudKit']}),
                         {'StationCloudKitContainer': 'iCloud.com.example'})

        outputs = generator['outputs']()
        app = {name: plistlib.loads(outputs[f'Apps/RiduStation/{name}']) for name in ('Info.plist', 'RiduStation.entitlements')}
        self.assertEqual(app['Info.plist'].get('StationCloudKitContainer'),
                         info(app['RiduStation.entitlements']).get('StationCloudKitContainer'))
        for path, data in outputs.items():
            if path.endswith('Info.plist') and path != 'Apps/RiduStation/Info.plist':
                self.assertNotIn('StationCloudKitContainer', plistlib.loads(data), path)

    def test_release_targets_have_the_launch_version(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            project = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()
            for target in ('RiduStation', 'RiduStationWidgets', 'RiduStationWatch', 'RiduStationWatchWidgets'):
                config = next(line for line in project.splitlines() if ident(target + 'Release') in line
                              and 'XCBuildConfiguration;' in line)
                self.assertIn('MARKETING_VERSION = 1.0.0;', config)

    @unittest.skipUnless(HAS_PLUTIL, "requires macOS plutil")
    def test_testflight_uses_release_settings_with_the_lab_flag_and_shader(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            project_file = root / 'RiduStation.xcodeproj/project.pbxproj'
            project = plistlib.loads(subprocess.check_output(
                ['plutil', '-convert', 'xml1', '-o', '-', project_file]
            ))
            objects = project['objects']
            project_root = objects[project['rootObject']]
            for owner in (project_root, *(objects[key] for key in project_root['targets'])):
                keys = objects[owner['buildConfigurationList']]['buildConfigurations']
                configurations = {objects[key]['name']: objects[key]['buildSettings'] for key in keys}
                expected = dict(configurations['Release'])
                if owner is project_root:
                    self.assertEqual(expected['SWIFT_OPTIMIZATION_LEVEL'], '-O')
                    self.assertEqual(expected['SWIFT_COMPILATION_MODE'], 'wholemodule')
                    expected['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) TESTFLIGHT'
                if owner.get('name') == 'RiduStation':
                    self.assertEqual(expected['EXCLUDED_SOURCE_FILE_NAMES'], '$(inherited) Fixture VisorHatch.metal')
                    expected['EXCLUDED_SOURCE_FILE_NAMES'] = '$(inherited) Fixture'
                    sources = next(objects[key] for key in owner['buildPhases']
                                   if objects[key]['isa'] == 'PBXSourcesBuildPhase')
                    self.assertIn('Packages/StationPublicUI/Sources/StationPublicUI/Lab/VisorHatch.metal',
                                  [objects[objects[key]['fileRef']]['path'] for key in sources['files']])
                self.assertIn('TestFlight', configurations, owner.get('name', 'project'))
                self.assertEqual(configurations['TestFlight'], expected)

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
                ('RiduStationWatch', 'Apps/RiduStationWatch/PrivacyInfo.xcprivacy'),
                ('RiduStationWatchWidgets', 'Extensions/RiduStationWatchWidgets/PrivacyInfo.xcprivacy'),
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

    def test_ios_targets_are_iphone_only_and_watch_targets_are_watch_only(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            pbxproj = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()
            expected = {'RiduStation': '1', 'RiduStationWidgets': '1', 'RiduStationTests': '1',
                        'RiduStationPerfUITests': '1', 'RiduStationWatch': '4', 'RiduStationWatchWidgets': '4'}
            for target, family in expected.items():
                for mode in ('Debug', 'Release', 'TestFlight'):
                    config = self.object_line(pbxproj, target + mode)
                    self.assertIn(f'TARGETED_DEVICE_FAMILY = {family};', config, target + mode)
            self.assertEqual(pbxproj.count('TARGETED_DEVICE_FAMILY'), 3 * len(expected))

            app_plist = plistlib.loads((root / 'Apps/RiduStation/Info.plist').read_bytes())
            self.assertNotIn('UISupportedInterfaceOrientations~ipad', app_plist)
            self.assertEqual(app_plist['UISupportedInterfaceOrientations'], ['UIInterfaceOrientationPortrait'])

    def object_line(self, pbxproj, key):
        return next(line for line in pbxproj.splitlines() if line.strip().startswith(ident(key) + ' = '))

    def test_watch_app_ships_inside_the_iphone_app_with_its_complications(self):
        directory, root, _ = self.generate_in_temp()
        with directory:
            pbxproj = (root / 'RiduStation.xcodeproj/project.pbxproj').read_text()

            def assert_embeds(host, phase, product, folder, path):
                self.assertIn(ident(phase), self.object_line(pbxproj, host))
                copy = self.object_line(pbxproj, phase)
                self.assertIn(f'dstSubfolderSpec = {folder};', copy)
                self.assertIn(f'dstPath = {path};', copy)
                self.assertIn(ident(phase + '-file'), copy)
                self.assertIn(f'fileRef = {ident(product)};', self.object_line(pbxproj, phase + '-file'))

            assert_embeds('RiduStation', 'embed-watch', 'RiduStationWatch.app', 16, '"$(CONTENTS_FOLDER_PATH)/Watch"')
            assert_embeds('RiduStationWatch', 'embed-watch-extensions', 'RiduStationWatchWidgets.appex', 13, '""')

            bundles = {'RiduStationWatch': 'com.kaush.ridustation.watchkitapp',
                       'RiduStationWatchWidgets': 'com.kaush.ridustation.watchkitapp.widgets'}
            for target, bundle in bundles.items():
                config = self.object_line(pbxproj, target + 'Release')
                self.assertIn(f'PRODUCT_BUNDLE_IDENTIFIER = {bundle};', config)
                self.assertIn('SDKROOT = watchos;', config)

            shared = ident('Apps/RiduStationWatch/Shared')
            self.assertIn('path = Apps/RiduStationWatch/Shared;', self.object_line(pbxproj, 'Apps/RiduStationWatch/Shared'))
            for target in bundles:
                self.assertIn(shared, self.object_line(pbxproj, target))
            self.assertNotIn(shared, self.object_line(pbxproj, 'RiduStation'))

            for target in ('RiduStation', 'RiduStationWatch'):
                for mode in ('Debug', 'Release', 'TestFlight'):
                    config = self.object_line(pbxproj, target + mode)
                    self.assertIn(f'baseConfigurationReference = {ident("Apps/RiduStation/Icons.xcconfig")};', config)
                    self.assertNotIn('ASSETCATALOG_COMPILER_APPICON_NAME', config)
            icons = self.object_line(pbxproj, 'watch-assets-build')
            self.assertIn(f'fileRef = {ident("Apps/RiduStation/Assets.xcassets")};', icons)
            self.assertIn(ident('watch-assets-build'), self.object_line(pbxproj, 'RiduStationWatch-resources'))
            app = plistlib.loads((root / 'Apps/RiduStationWatch/Info.plist').read_bytes())
            self.assertIs(app['WKApplication'], True)
            self.assertEqual(app['WKCompanionAppBundleIdentifier'], 'com.kaush.ridustation')
            widgets = plistlib.loads((root / 'Extensions/RiduStationWatchWidgets/Info.plist').read_bytes())
            self.assertEqual(widgets['NSExtension'], {'NSExtensionPointIdentifier': 'com.apple.widgetkit-extension'})
            for entitlements in ('Apps/RiduStationWatch/RiduStationWatch.entitlements',
                                 'Extensions/RiduStationWatchWidgets/RiduStationWatchWidgets.entitlements'):
                self.assertEqual(plistlib.loads((root / entitlements).read_bytes()),
                                 {'com.apple.security.application-groups': ['group.com.kaush.ridustation']})


if __name__ == '__main__':
    unittest.main()
