#!/usr/bin/env python3
import json
import plistlib
import runpy
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

GUARD = runpy.run_path(str(Path(__file__).with_name("check-release-hygiene.py")))
HAS_PLUTIL = sys.platform == "darwin" or shutil.which("plutil") is not None
HAS_BINARY_TOOLS = sys.platform == "darwin" or (
    shutil.which("strings") is not None and shutil.which("otool") is not None
)
LAB = Path("Packages/StationPublicUI/Sources/StationPublicUI/Lab/CeremonyLab.swift")
VALID_PRIVACY_MANIFEST = plistlib.dumps({
    "NSPrivacyTracking": False,
    "NSPrivacyTrackingDomains": [],
    "NSPrivacyCollectedDataTypes": [],
    "NSPrivacyAccessedAPITypes": [
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
         "NSPrivacyAccessedAPITypeReasons": ["CA92.1", "1C8F.1"]},
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryFileTimestamp",
         "NSPrivacyAccessedAPITypeReasons": ["C617.1"]},
    ],
})


class ReleaseHygieneTests(unittest.TestCase):
    def test_embedded_sign_in_keeps_webkits_user_agent(self):
        path = Path("PublicWebView.swift")
        for property_name in ("applicationNameForUserAgent", "customUserAgent"):
            with self.subTest(property_name=property_name):
                source = f'configuration.{property_name} = "Safari/604.1"'
                self.assertEqual(list(GUARD["swift_problems"](path, source)), [
                    "PublicWebView.swift:1: embedded sign-in must use WebKit's default user agent",
                ])
                kvc = f'configuration.setValue("Safari/604.1", forKey: "{property_name}")'
                self.assertEqual(list(GUARD["swift_problems"](path, kvc)), [
                    "PublicWebView.swift:1: embedded sign-in must use WebKit's default user agent",
                ])

    def test_rejects_personal_university_email_in_sources(self):
        source = 'let contact = "someone@example.edu"'
        self.assertEqual(list(GUARD["swift_problems"](Path("About.swift"), source)), [
            "About.swift:1: personal university email in Release source",
        ])

    def test_paid_surfaces_require_a_positive_compilation_gate(self):
        check = GUARD["swift_problems"]
        path = Path("Settings.swift")
        for source in (
            'Text("Craft Pass")', 'Text("INCLUDED WITH CRAFT PASS")', 'Button("Restore Purchases") {}',
            'import StoreKit', 'await product.purchase()', 'try await AppStore.sync()',
            'for await update in Transaction.updates {}', 'SKPaymentQueue.default().restoreCompletedTransactions()',
            'StoreView(ids: ids)', 'RiduStore()', 'StationIconStore.start()', 'WatchFinishPicker()',
            'UIApplication.shared.setAlternateIconName(name)',
        ):
            with self.subTest(source=source):
                self.assertEqual(list(check(path, source)), [
                    "Settings.swift:1: paid UI or purchase entry point requires #if RIDU_PAID_PASS",
                ])
                gated = f"#if RIDU_PAID_PASS && os(iOS)\n#if canImport(StoreKit)\n{source}\n#endif\n#endif"
                self.assertEqual(list(check(path, gated)), [])
        for gate in ("!RIDU_PAID_PASS", "RIDU_PAID_PASS || os(iOS)", "RIDU_PAID_PASS_TEST",
                     "!(os(iOS) && RIDU_PAID_PASS)", "DEBUG"):
            with self.subTest(gate=gate):
                self.assertTrue(list(check(path, f"#if {gate}\nimport StoreKit\n#endif")))
        branches = """\
#if DEBUG
#elseif RIDU_PAID_PASS
RiduStore()
#else
StationIconRow()
#endif
"""
        self.assertEqual(list(check(path, branches)), [
            "Settings.swift:5: paid UI or purchase entry point requires #if RIDU_PAID_PASS",
        ])
        self.assertEqual(list(check(path, '// Craft Pass\nlet purchase = schedule.nextMembershipPurchase')), [])

    def test_rejects_external_top_up_links_even_in_an_opt_in_build(self):
        url = 'let url = URL(string: "https://sdk.hoyoverse.com/payment/zenless/index.html#/")'
        for prefix in ("", "#if RIDU_PAID_PASS\n"):
            source = prefix + url + ("\n#endif" if prefix else "")
            self.assertIn("external top-up link", next(GUARD["swift_problems"](Path("Today.swift"), source)))

    def test_shipped_sources_pass_with_the_gate_closed(self):
        self.assertEqual(list(GUARD["source_problems"]()), [])

    def test_rejects_debug_code_in_a_release_branch(self):
        source = """\
#if DEBUG
let env = "RIDU_WATCH_FIXTURE"
#else
let fixture = PublicFixture.make()
#endif
"""
        check = GUARD["swift_problems"]
        path = Path("WatchStation.swift")
        self.assertEqual(list(check(path, source)), [
            "WatchStation.swift:4: Debug fixture or Lab code is reachable in Release",
        ])
        self.assertEqual(list(check(path, "#if DEBUG\nlet fixture = PublicFixture.make()\n#endif")), [])

    def test_allows_the_testflight_gate_for_ceremony_lab(self):
        source = "#if DEBUG || TESTFLIGHT\nstruct CeremonyLab {}\n#endif"
        self.assertEqual(list(GUARD["swift_problems"](LAB, source)), [])

    def test_rejects_the_testflight_gate_outside_ceremony_lab(self):
        path = Path("Apps/RiduStationWatch/Sources/WatchStation.swift")
        source = "#if DEBUG || TESTFLIGHT\nlet preview = true\n#endif"
        self.assertEqual(list(GUARD["swift_problems"](path, source)), [
            f"{path}:1: TESTFLIGHT is reserved for Ceremony Lab and requires #if DEBUG || TESTFLIGHT",
        ])

    def test_rejects_testflight_without_the_exact_ceremony_lab_gate(self):
        source = "#if TESTFLIGHT\nstruct CeremonyLab {}\n#endif"
        self.assertIn(
            f"{LAB}:1: TESTFLIGHT is reserved for Ceremony Lab and requires #if DEBUG || TESTFLIGHT",
            list(GUARD["swift_problems"](LAB, source)),
        )

    def test_keeps_other_debug_symbols_out_of_the_ceremony_lab_gate(self):
        source = """\
#if DEBUG || TESTFLIGHT
struct CeremonyLab {
    #if DEBUG
    let debugPreview = PublicFixture.make()
    #else
    let preview = PublicFixture.make()
    #endif
}
#endif
"""
        self.assertEqual(list(GUARD["swift_problems"](LAB, source)), [
            f"{LAB}:6: Debug fixture or unrelated Lab code is reachable in TestFlight",
        ])

    def test_detects_ceremony_lab_after_a_testflight_gate(self):
        source = """\
#if DEBUG || TESTFLIGHT
struct CeremonyLab {}
#else
let route = "ceremonyLab"
#endif
"""
        self.assertEqual(list(GUARD["swift_problems"](LAB, source)), [
            f"{LAB}:4: Debug fixture or Lab code is reachable in Release",
        ])

    def test_rejects_raw_logging_in_apps_and_packages(self):
        check = GUARD["swift_problems"]
        source = '''\
// print("example")
let logger = Logger(subsystem: "test", category: "test")
Swift.print(sessionCookie)
logger.error("\\(token)")
'''
        self.assertEqual(list(check(Path("Auth.swift"), source)), [
            "Auth.swift:3: use a typed StationLog event for diagnostics",
            "Auth.swift:2: only StationLog may use Logger",
        ])

    @unittest.skipUnless(HAS_PLUTIL, "requires macOS plutil")
    def test_rejects_wrong_release_version_and_debug_flag(self):
        project = GUARD["load_project"]()
        for config in project["objects"].values():
            if config.get("name") == "Release":
                settings = config["buildSettings"]
                if settings.get("PRODUCT_BUNDLE_IDENTIFIER") == "com.kaush.ridustation":
                    settings["MARKETING_VERSION"] = "1.0.1"
                    settings["OTHER_SWIFT_FLAGS"] = ["$(inherited)", "-DDEBUG"]
                    break
        self.assertEqual(list(GUARD["project_problems"](project)), [
            "RiduStation: Release MARKETING_VERSION must be 1.0.0",
            "RiduStation: OTHER_SWIFT_FLAGS enables Debug or fixture code in Release",
        ])

    @unittest.skipUnless(HAS_PLUTIL, "requires macOS plutil")
    def test_rejects_a_watch_build_number_that_differs_from_its_host(self):
        project = GUARD["load_project"]()
        objects = project["objects"]
        watch = next(o for o in objects.values() if o.get("isa") == "PBXNativeTarget" and o["name"] == "RiduStationWatch")
        configs = objects[watch["buildConfigurationList"]]["buildConfigurations"]
        release = next(objects[key]["buildSettings"] for key in configs if objects[key]["name"] == "Release")
        release["CURRENT_PROJECT_VERSION"] = "27"
        self.assertEqual(list(GUARD["project_problems"](project)), [
            "RiduStationWatch: Release CURRENT_PROJECT_VERSION must match RiduStation",
        ])

    @unittest.skipUnless(HAS_PLUTIL, "requires macOS plutil")
    def test_rejects_testflight_in_release_build_settings(self):
        project = GUARD["load_project"]()
        objects = project["objects"]
        root = objects[project["rootObject"]]
        configs = objects[root["buildConfigurationList"]]["buildConfigurations"]
        release = next(objects[key]["buildSettings"] for key in configs if objects[key]["name"] == "Release")
        release["OTHER_SWIFT_FLAGS[sdk=iphoneos*]"] = ["$(inherited)", "-D", "TESTFLIGHT"]
        self.assertIn(
            "RiduStation: OTHER_SWIFT_FLAGS[sdk=iphoneos*] enables Debug or fixture code in Release",
            list(GUARD["project_problems"](project)),
        )

    @unittest.skipUnless(HAS_PLUTIL, "requires macOS plutil")
    def test_rejects_paid_pass_in_release_build_settings(self):
        project = GUARD["load_project"]()
        objects = project["objects"]
        root = objects[project["rootObject"]]
        configs = objects[root["buildConfigurationList"]]["buildConfigurations"]
        release = next(objects[key]["buildSettings"] for key in configs if objects[key]["name"] == "Release")
        release["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "$(inherited) RIDU_PAID_PASS"
        self.assertIn(
            "RiduStationWatch: SWIFT_ACTIVE_COMPILATION_CONDITIONS enables paid features in Release",
            list(GUARD["project_problems"](project)),
        )

    def test_rejects_storekit_linkage_even_without_paid_strings(self):
        dependencies = b"/System/Library/Frameworks/StoreKit.framework/StoreKit"
        with patch("subprocess.check_output", side_effect=[b"Production", dependencies]):
            self.assertEqual(list(GUARD["binary_problems"]("App", "App")), ["App: StoreKit linked in Release"])

    def test_rejects_product_ids_even_without_storekit(self):
        for product in ("craft", "icons.supporter", "widgets.frames", "share.finishes", "watch.finishes"):
            with self.subTest(product=product):
                strings = f"com.kaush.ridustation.{product}".encode()
                with patch("subprocess.check_output", side_effect=[strings, b""]):
                    self.assertEqual(list(GUARD["binary_problems"]("App", "App")), [
                        "App: paid product identifier in the binary",
                    ])

    def test_allows_the_primary_but_rejects_private_catalog_contents(self):
        check = GUARD["catalog_problems"]
        primary = [{"Name": "Station01", "RenditionName": "01-light.png"}]
        self.assertEqual(list(check("Assets.car", primary)), [])
        for asset in ("Station04", "Station110", "Station01Tile", "Station04Preview", "IconStateOff", "StationIcons"):
            with self.subTest(asset=asset):
                self.assertEqual(list(check("Assets.car", [*primary, {"Name": asset}])), [
                    "Assets.car: compiled alternate icon artwork or metadata",
                ])

    @unittest.skipUnless(HAS_BINARY_TOOLS, "requires macOS strings/otool")
    def test_flags_bad_contents_of_an_archive(self):
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                (bundle / "Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            check = GUARD["archive_problems"]
            self.assertEqual(list(check(archive)), [])

            resources = app / "StationPublicUI_StationPublicUI.bundle"
            resources.mkdir()
            art = resources / "art.json"
            art.write_text('{"image":"https://app.paper.design/file-assets/preview.png"}')
            library = resources / "default.metallib"
            library.write_bytes(b"MTLB\0visorFragment\0")
            self.assertEqual(list(check(archive)), [
                f"{art.relative_to(app)}: app.paper.design URL in Release resource",
                f"{library.relative_to(app)}: Lab shader in Release",
            ])
            art.write_text("{}")
            library.write_bytes(b"MTLB\0otherFragment\0")

            host = app / "Info.plist"
            original = host.read_bytes()
            info = plistlib.loads(original)
            info["CFBundleIcons"] = {"CFBundleAlternateIcons": {"Station04": {}}}
            host.write_bytes(plistlib.dumps(info))
            (app / "RiduStation").write_text("CraftTicket\n")
            self.assertEqual(list(check(archive)), [
                f"{app}: alternate icons in Release",
                f"{app}: paid UI or top-up link in the binary",
            ])
            host.write_bytes(original)
            (app / "RiduStation").write_text("Production\n")

            widget = app / "PlugIns/RiduStationWidgets.appex"
            path = widget / "Info.plist"
            info = plistlib.loads(path.read_bytes())
            info["CFBundleVersion"] = "41"
            path.write_bytes(plistlib.dumps(info))
            (app / "PrivacyInfo.xcprivacy").unlink()
            (app / "ticket-01-alt.png").touch()
            for marker in ("PublicFixtureScene", "CEREMONY LAB", "TodayEngagementReplayOnce"):
                with self.subTest(marker=marker):
                    (app / "RiduStation").write_text(f"{marker}\n")
                    self.assertEqual(list(check(archive)), [
                        f"{app}: missing PrivacyInfo.xcprivacy",
                        f"{app}: Debug fixture or Lab symbol in the binary",
                        f"{widget}: CFBundleVersion must match RiduStation",
                        "ticket-01-alt.png: bundled Inter-Knot ticket PNG (Q13)",
                    ])

    def test_rejects_paper_urls_in_release_sources_and_binaries(self):
        url = 'let art = URL(string: "https://app.paper.design/file-assets/abc/hero.png")'
        self.assertEqual(list(GUARD["swift_problems"](Path("Hero.swift"), url)), [
            "Hero.swift:1: app.paper.design URL is reachable in Release",
        ])
        self.assertEqual(list(GUARD["swift_problems"](Path("Hero.swift"), f"#if DEBUG\n{url}\n#endif")), [])
        with patch("subprocess.check_output", side_effect=[b"https://app.paper.design/file-assets/1.png", b""]):
            self.assertEqual(list(GUARD["binary_problems"]("App", "App")), [
                "App: app.paper.design URL in the binary",
            ])

    @unittest.skipUnless(HAS_BINARY_TOOLS, "requires macOS strings/otool")
    def test_rejects_leftover_temp_media_in_bundles_and_resources(self):
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                (bundle / "Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            welcome = app / "StationPublicUI_StationPublicUI.bundle/Bundled/Welcome"
            welcome.mkdir(parents=True, exist_ok=True)
            (welcome / "FirstSignal-temp.mp4").write_bytes(b"mp4")
            (welcome / "banner-temp.png").write_bytes(b"png")
            (welcome / "WikiTemplateParser.swift").write_text("// safe\n")
            self.assertEqual(list(GUARD["archive_problems"](archive)), [
                "StationPublicUI_StationPublicUI.bundle/Bundled/Welcome/FirstSignal-temp.mp4: "
                "leftover temp media in Release bundle",
                "StationPublicUI_StationPublicUI.bundle/Bundled/Welcome/banner-temp.png: "
                "leftover temp media in Release bundle",
            ])
            self.assertEqual(list(GUARD["temp_media_problems"](app)), [
                "StationPublicUI_StationPublicUI.bundle/Bundled/Welcome/FirstSignal-temp.mp4: leftover temp media",
                "StationPublicUI_StationPublicUI.bundle/Bundled/Welcome/banner-temp.png: leftover temp media",
            ])

    def test_validates_non_exempt_encryption_across_all_target_info_plists(self):
        self.assertEqual(list(GUARD["info_plist_problems"]()), [])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name, (directory, _) in GUARD["TARGETS"].items():
                plist = root / directory / "Info.plist"
                plist.parent.mkdir(parents=True, exist_ok=True)
                data = {
                    "ITSAppUsesNonExemptEncryption": True if name == "RiduStationWidgets" else False,
                    "StationPublicAppGroup": GUARD["APP_GROUP"],
                }
                if name == "RiduStation":
                    data["NSPhotoLibraryAddUsageDescription"] = "Save shared cards."
                if name == "RiduStationWatch":
                    data["WKCompanionAppBundleIdentifier"] = GUARD["HOST_BUNDLE_ID"]
                plist.write_bytes(plistlib.dumps(data))
            self.assertEqual(list(GUARD["info_plist_problems"](root)), [
                "RiduStationWidgets: Extensions/RiduStationWidgets/Info.plist must set "
                "ITSAppUsesNonExemptEncryption to false",
            ])

            app_plist = root / "Apps/RiduStation/Info.plist"
            app_data = plistlib.loads(app_plist.read_bytes())
            app_data["NSPhotoLibraryAddUsageDescription"] = "   "
            app_plist.write_bytes(plistlib.dumps(app_data))
            widget_plist = root / "Extensions/RiduStationWidgets/Info.plist"
            widget_plist.write_bytes(plistlib.dumps({
                "ITSAppUsesNonExemptEncryption": False,
                "StationPublicAppGroup": "group.wrong",
                "StationCloudKitContainer": "iCloud.bad",
            }))
            watch_plist = root / "Apps/RiduStationWatch/Info.plist"
            watch_plist.write_bytes(plistlib.dumps({
                "ITSAppUsesNonExemptEncryption": False,
                "StationPublicAppGroup": GUARD["APP_GROUP"],
                "WKCompanionAppBundleIdentifier": "com.example.wrong",
            }))
            self.assertEqual(list(GUARD["info_plist_problems"](root)), [
                "RiduStation: Apps/RiduStation/Info.plist must set non-empty NSPhotoLibraryAddUsageDescription",
                f"RiduStationWidgets: Extensions/RiduStationWidgets/Info.plist must set StationPublicAppGroup to {GUARD['APP_GROUP']}",
                "RiduStationWidgets: Extensions/RiduStationWidgets/Info.plist must not declare StationCloudKitContainer",
                f"RiduStationWatch: Apps/RiduStationWatch/Info.plist must set WKCompanionAppBundleIdentifier to {GUARD['HOST_BUNDLE_ID']}",
            ])

    def test_validates_target_entitlements_and_cloudkit_consistency(self):
        self.assertEqual(list(GUARD["entitlements_problems"]()), [])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name, (directory, _) in GUARD["TARGETS"].items():
                folder = root / directory
                folder.mkdir(parents=True, exist_ok=True)
                (folder / f"{name}.entitlements").write_bytes(plistlib.dumps({
                    "com.apple.security.application-groups": [GUARD["APP_GROUP"]],
                }))
                (folder / "Info.plist").write_bytes(plistlib.dumps({
                    "ITSAppUsesNonExemptEncryption": False,
                    "StationPublicAppGroup": GUARD["APP_GROUP"],
                }))
            self.assertEqual(list(GUARD["entitlements_problems"](root)), [])

            (root / "Apps/RiduStation/Info.plist").write_bytes(plistlib.dumps({
                "ITSAppUsesNonExemptEncryption": False,
                "StationPublicAppGroup": GUARD["APP_GROUP"],
                "StationCloudKitContainer": "iCloud.com.kaush.ridustation",
            }))
            (root / "Extensions/RiduStationWidgets/RiduStationWidgets.entitlements").write_bytes(plistlib.dumps({
                "com.apple.security.application-groups": [],
                "com.apple.developer.icloud-services": ["CloudKit"],
            }))
            self.assertEqual(list(GUARD["entitlements_problems"](root)), [
                "RiduStation: StationCloudKitContainer in Info.plist requires matching CloudKit entitlement",
                f"RiduStationWidgets: Extensions/RiduStationWidgets/RiduStationWidgets.entitlements must include App Group {GUARD['APP_GROUP']}",
                "RiduStationWidgets: Extensions/RiduStationWidgets/RiduStationWidgets.entitlements must not declare iCloud entitlements (com.apple.developer.icloud-services)",
            ])

    def test_validates_launch_docs_have_no_stale_ua_or_leaks(self):
        self.assertEqual(list(GUARD["launch_docs_problems"]()), [])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for rel in GUARD["LAUNCH_DOCS"]:
                path = root / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("clean doc\n", encoding="utf-8")
            self.assertEqual(list(GUARD["launch_docs_problems"](root)), [])

            (root / "docs/APP_STORE_LAUNCH_KIT.md").write_text(
                "Uses configuration.applicationNameForUserAgent and user@example.edu\n",
                encoding="utf-8",
            )
            (root / "PRIVACY.md").write_text("https://app.paper.design/x\n", encoding="utf-8")
            self.assertEqual(list(GUARD["launch_docs_problems"](root)), [
                "PRIVACY.md: app.paper.design URL in launch documentation",
                "docs/APP_STORE_LAUNCH_KIT.md: stale custom user-agent reference in launch documentation",
                "docs/APP_STORE_LAUNCH_KIT.md: personal university email in launch documentation",
            ])

    def test_validates_privacy_manifests_and_archive_manifest_contents(self):
        self.assertEqual(list(GUARD["privacy_manifest_problems"](run_plutil=HAS_PLUTIL)), [])
        if not HAS_BINARY_TOOLS:
            return
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                (bundle / "Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            (app / "PrivacyInfo.xcprivacy").write_text("<broken")
            problems = list(GUARD["archive_problems"](archive))
            self.assertEqual(len(problems), 1)
            self.assertIn("invalid property list", problems[0])

            (app / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
            for target, (_, relative) in GUARD["TARGETS"].items():
                with self.subTest(target=target):
                    path = app / relative / "PrivacyInfo.xcprivacy"
                    manifest = plistlib.loads(VALID_PRIVACY_MANIFEST)
                    manifest["NSPrivacyAccessedAPITypes"][0]["NSPrivacyAccessedAPITypeReasons"].remove("1C8F.1")
                    path.write_bytes(plistlib.dumps(manifest))
                    self.assertEqual(list(GUARD["archive_problems"](archive)), [
                        f"{path}: required reasons differ from {target} source manifest",
                    ])
                    path.write_bytes(VALID_PRIVACY_MANIFEST)

    def test_handles_unmatched_conditional_directives_and_missing_executable_key(self):
        self.assertEqual(list(GUARD["swift_problems"](Path("Orphan.swift"), "#else\n#endif\nlet ok = 1\n")), [])
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                info = {
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }
                if name != "RiduStation":
                    info["CFBundleExecutable"] = name
                    (bundle / name).write_text("Production\n", encoding="utf-8")
                (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
            (app / "THIRD_PARTY_NOTICES.md").touch()
            with patch("subprocess.check_output", return_value=b""):
                problems = list(GUARD["archive_problems"](archive))
            self.assertEqual(problems, [f"{app}: missing CFBundleExecutable in Info.plist"])

    def test_validates_bundled_fallback_jsons(self):
        self.assertEqual(list(GUARD["bundled_json_problems"]()), [])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for rel in GUARD["BUNDLED_CATALOG_JSONS"]:
                full = root / rel
                full.parent.mkdir(parents=True, exist_ok=True)
                full.write_text(json.dumps({"ok": True}))
            enka = root / GUARD["BUNDLED_ENKA_DIR"]
            enka.mkdir(parents=True, exist_ok=True)
            (enka / "avatars.json").write_text(json.dumps({"1011": {}}))
            self.assertEqual(list(GUARD["bundled_json_problems"](root)), [])

            (root / GUARD["BUNDLED_CATALOG_JSONS"][0]).write_text("{}")
            (enka / "weapons.json").write_text("{broken")
            problems = list(GUARD["bundled_json_problems"](root))
            self.assertEqual(len(problems), 2)
            self.assertIn("must be a non-empty object or array", problems[0])
            self.assertIn("invalid bundled fallback JSON", problems[1])

    def test_archive_handles_corrupt_and_non_dict_info_plist_and_non_dict_icons(self):
        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                info = {
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }
                if name == "RiduStation":
                    info["CFBundleIcons"] = True
                    info["CFBundleIcons~ipad"] = 123
                (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n", encoding="utf-8")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            (app / "PlugIns/RiduStationWidgets.appex/Info.plist").write_bytes(b"<corrupt plist")
            (app / "Watch/RiduStationWatch.app/Info.plist").write_bytes(plistlib.dumps(["not", "a", "dict"]))

            with patch("subprocess.check_output", return_value=b""):
                problems = list(GUARD["archive_problems"](archive))

            self.assertEqual(len(problems), 2)
            self.assertIn("invalid Info.plist", problems[0])
            self.assertIn("invalid Info.plist", problems[1])

    def test_reports_missing_external_tools_and_invalid_json_cleanly(self):
        with patch("subprocess.check_output", side_effect=FileNotFoundError("otool")):
            binary_issues = list(GUARD["binary_problems"]("App", "App"))
        self.assertEqual(
            binary_issues,
            [
                "App: unable to inspect binary strings (strings not found)",
                "App: unable to inspect linked frameworks (otool not found)",
            ],
        )

        with patch("subprocess.check_output", side_effect=[b"Production", FileNotFoundError("otool")]):
            otool_issues = list(GUARD["binary_problems"]("App", "App"))
        self.assertEqual(otool_issues, ["App: unable to inspect linked frameworks (otool not found)"])

        with patch("subprocess.check_output", side_effect=FileNotFoundError("plutil")):
            project_issues = list(GUARD["load_project_problems"]())
        self.assertEqual(
            project_issues,
            ["RiduStation.xcodeproj: unable to inspect Xcode project (plutil not found)"],
        )

        with patch("subprocess.check_output", return_value=b"{broken json"):
            pkg_issues = list(GUARD["package_problems"]())
        self.assertEqual(len(pkg_issues), len(GUARD["PACKAGES"]))
        for issue in pkg_issues:
            self.assertIn("invalid swift package dump-package JSON", issue)

        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                (bundle / "Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n", encoding="utf-8")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            (app / "Assets.car").write_bytes(b"car")

            def fake_check_output(cmd, *args, **kwargs):
                if cmd[0] == "xcrun":
                    return b"{not json"
                return b""

            with patch("subprocess.check_output", side_effect=fake_check_output):
                car_issues = list(GUARD["archive_problems"](archive))
            self.assertEqual(len(car_issues), 1)
            self.assertIn("Assets.car: invalid assetutil JSON", car_issues[0])

            def missing_xcrun(cmd, *args, **kwargs):
                if cmd[0] == "xcrun":
                    raise FileNotFoundError("xcrun")
                return b""

            with patch("subprocess.check_output", side_effect=missing_xcrun):
                missing_car_issues = list(GUARD["archive_problems"](archive))
            self.assertEqual(
                missing_car_issues,
                ["Assets.car: unable to inspect asset catalog (xcrun not found)"],
            )

    def test_rejects_personal_email_and_extension_cloudkit_in_binaries_and_archives(self):
        with patch("subprocess.check_output", side_effect=[b"contact=member@example.edu\n", b""]):
            self.assertEqual(list(GUARD["binary_problems"]("App", "App")), [
                "App: personal university email in the binary",
            ])

        with tempfile.TemporaryDirectory() as temp:
            archive = Path(temp) / "Station.xcarchive"
            app = archive / "Products/Applications/RiduStation.app"
            for name, (_, relative) in GUARD["TARGETS"].items():
                bundle = app / relative
                bundle.mkdir(parents=True, exist_ok=True)
                info = {
                    "CFBundleExecutable": name,
                    "CFBundleShortVersionString": "1.0.0",
                    "CFBundleVersion": "42",
                    "ITSAppUsesNonExemptEncryption": False,
                }
                if name == "RiduStationWidgets":
                    info["StationCloudKitContainer"] = "iCloud.com.example.leaked"
                (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
                (bundle / "PrivacyInfo.xcprivacy").write_bytes(VALID_PRIVACY_MANIFEST)
                (bundle / name).write_text("Production\n", encoding="utf-8")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            leaked_json = app / "metadata.json"
            leaked_json.write_text('{"contact":"member@example.edu"}\n', encoding="utf-8")

            with patch("subprocess.check_output", return_value=b""):
                problems = list(GUARD["archive_problems"](archive))
            widget_bundle = app / "PlugIns/RiduStationWidgets.appex"
            self.assertEqual(problems, [
                f"{widget_bundle}: Info.plist must not declare StationCloudKitContainer",
                "metadata.json: personal university email in Release resource",
            ])

    def test_validates_launch_kit_identity_and_non_affiliation_consistency(self):
        self.assertEqual(list(GUARD["launch_kit_consistency_problems"]()), [])
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "PRIVACY.md").write_text(
                "Unofficial companion for Zenless Zone Zero, not affiliated with HoYoverse or COGNOSPHERE.\n",
                encoding="utf-8",
            )
            kit = root / "docs/APP_STORE_LAUNCH_KIT.md"
            kit.parent.mkdir(parents=True, exist_ok=True)
            kit.write_text("\n".join(GUARD["LAUNCH_KIT_IDENTITY_TOKENS"]) + "\n", encoding="utf-8")
            self.assertEqual(list(GUARD["launch_kit_consistency_problems"](root)), [])

            (root / "PRIVACY.md").write_text("Companion app.\n", encoding="utf-8")
            kit.write_text("1.0.0\n", encoding="utf-8")
            problems = list(GUARD["launch_kit_consistency_problems"](root))
            self.assertIn("PRIVACY.md: missing required non-affiliation marker 'hoyoverse'", problems)
            self.assertIn("PRIVACY.md: missing required non-affiliation marker 'cognosphere'", problems)
            self.assertIn(
                f"docs/APP_STORE_LAUNCH_KIT.md: missing release identity token {GUARD['APP_GROUP']!r}",
                problems,
            )


if __name__ == "__main__":
    unittest.main()
