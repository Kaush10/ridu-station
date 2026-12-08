#!/usr/bin/env python3
import plistlib
import runpy
import tempfile
import unittest
from pathlib import Path

GUARD = runpy.run_path(str(Path(__file__).with_name("check-release-hygiene.py")))


class ReleaseHygieneTests(unittest.TestCase):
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
                }))
                (bundle / "PrivacyInfo.xcprivacy").touch()
                (bundle / name).write_text("Production\n")
            (app / "THIRD_PARTY_NOTICES.md").touch()
            check = GUARD["archive_problems"]
            self.assertEqual(list(check(archive)), [])

            widget = app / "PlugIns/RiduStationWidgets.appex"
            path = widget / "Info.plist"
            info = plistlib.loads(path.read_bytes())
            info["CFBundleVersion"] = "41"
            path.write_bytes(plistlib.dumps(info))
            (app / "PrivacyInfo.xcprivacy").unlink()
            (app / "ticket-01-alt.png").touch()
            (app / "RiduStation").write_text("PublicFixtureScene\n")
            self.assertEqual(list(check(archive)), [
                f"{app}: missing PrivacyInfo.xcprivacy",
                f"{app}: Debug fixture or Lab symbol in the binary",
                f"{widget}: CFBundleVersion must match RiduStation",
                "ticket-01-alt.png: bundled Inter-Knot ticket PNG (Q13)",
            ])


if __name__ == "__main__":
    unittest.main()
