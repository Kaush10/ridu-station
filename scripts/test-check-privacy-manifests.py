#!/usr/bin/env python3
import plistlib
import runpy
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

PRIVACY = runpy.run_path(str(Path(__file__).with_name("check-privacy-manifests.py")))
HAS_PLUTIL = sys.platform == "darwin" or shutil.which("plutil") is not None

CAT_UD = PRIVACY["CAT_USER_DEFAULTS"]
CAT_FT = PRIVACY["CAT_FILE_TIMESTAMP"]
CAT_DS = PRIVACY["CAT_DISK_SPACE"]
CAT_BT = PRIVACY["CAT_SYSTEM_BOOT_TIME"]
CAT_KB = PRIVACY["CAT_ACTIVE_KEYBOARDS"]


def valid_manifest(api_types=None):
    return {
        "NSPrivacyTracking": False,
        "NSPrivacyTrackingDomains": [],
        "NSPrivacyCollectedDataTypes": [],
        "NSPrivacyAccessedAPITypes": api_types if api_types is not None else [
            {"NSPrivacyAccessedAPIType": CAT_UD, "NSPrivacyAccessedAPITypeReasons": ["CA92.1", "1C8F.1"]},
            {"NSPrivacyAccessedAPIType": CAT_FT, "NSPrivacyAccessedAPITypeReasons": ["C617.1"]},
        ],
    }


class PrivacyManifestTests(unittest.TestCase):
    def test_valid_manifest_passes_schema_validation(self):
        declared, problems = PRIVACY["validate_manifest_data"](valid_manifest(), "Test.xcprivacy")
        self.assertEqual(problems, [])
        self.assertEqual(declared, {CAT_UD: {"CA92.1", "1C8F.1"}, CAT_FT: {"C617.1"}})

    def test_rejects_tracking_or_collected_data(self):
        manifest = valid_manifest()
        manifest["NSPrivacyTracking"] = True
        manifest["NSPrivacyTrackingDomains"] = ["tracker.example.com"]
        manifest["NSPrivacyCollectedDataTypes"] = [{"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeEmailAddress"}]
        _, problems = PRIVACY["validate_manifest_data"](manifest, "Test.xcprivacy")
        self.assertEqual(problems, [
            "Test.xcprivacy: NSPrivacyTracking must be false",
            "Test.xcprivacy: NSPrivacyTrackingDomains must be an empty array",
            "Test.xcprivacy: NSPrivacyCollectedDataTypes must be an empty array",
        ])

    def test_rejects_unknown_category_invalid_reason_and_duplicates(self):
        manifest = valid_manifest([
            {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryBogus", "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]},
            {"NSPrivacyAccessedAPIType": CAT_UD, "NSPrivacyAccessedAPITypeReasons": ["C617.1", "CA92.1", "CA92.1"]},
            {"NSPrivacyAccessedAPIType": CAT_UD, "NSPrivacyAccessedAPITypeReasons": ["1C8F.1"]},
            {"NSPrivacyAccessedAPIType": CAT_FT, "NSPrivacyAccessedAPITypeReasons": []},
        ])
        _, problems = PRIVACY["validate_manifest_data"](manifest, "Test.xcprivacy")
        self.assertEqual(problems, [
            "Test.xcprivacy: unknown NSPrivacyAccessedAPIType 'NSPrivacyAccessedAPICategoryBogus'",
            f"Test.xcprivacy: invalid reason code 'C617.1' for {CAT_UD}",
            f"Test.xcprivacy: duplicate reason code CA92.1 for {CAT_UD}",
            f"Test.xcprivacy: duplicate NSPrivacyAccessedAPIType {CAT_UD}",
            f"Test.xcprivacy: {CAT_FT} must declare at least one reason code",
        ])

    def test_rejects_missing_or_malformed_manifest_file(self):
        with tempfile.TemporaryDirectory() as temp:
            missing = Path(temp) / "PrivacyInfo.xcprivacy"
            _, problems = PRIVACY["validate_manifest_file"](missing, label="App")
            self.assertEqual(problems, ["App: missing PrivacyInfo.xcprivacy"])

            missing.write_text("<not valid plist")
            _, problems = PRIVACY["validate_manifest_file"](missing, label="App")
            self.assertEqual(len(problems), 1)
            self.assertIn("invalid property list", problems[0])

            missing.write_bytes(plistlib.dumps(valid_manifest()))
            declared, problems = PRIVACY["validate_manifest_file"](missing, label="App", run_plutil=HAS_PLUTIL)
            self.assertEqual(problems, [])
            self.assertIn(CAT_UD, declared)

    def test_detects_all_five_required_reason_categories(self):
        detect = PRIVACY["detect_required_reason_apis"]
        source = """\
let std = UserDefaults.standard.bool(forKey: "a")
let group = UserDefaults(suiteName: "group.com.example")
let ts = try? url.resourceValues(forKeys: [.contentModificationDateKey])
let cap = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
let up = ProcessInfo.processInfo.systemUptime
let kb = UITextInputMode.activeInputModes
"""
        hits = detect(Path("Sample.swift"), source)
        self.assertEqual(set(hits.keys()), {CAT_UD, CAT_FT, CAT_DS, CAT_BT, CAT_KB})
        self.assertEqual(set(hits[CAT_UD].keys()), {"CA92.1", "1C8F.1"})

    def test_detects_posix_stat_and_kern_boottime_without_ui_stat_false_positives(self):
        detect = PRIVACY["detect_required_reason_apis"]
        ui_source = """\
private func stat(_ label: String, _ value: String) -> String { label + value }
let view = stat("HP", "12000")
// UserDefaults.standard.set(1, forKey: "ignored")
let note = "ProcessInfo.processInfo.systemUptime"
"""
        self.assertEqual(detect(Path("UI.swift"), ui_source), {})

        posix_source = """\
var info = stat()
_ = stat(path, &info)
_ = sysctlbyname("kern.boottime", &boot, &size, nil, 0)
"""
        hits = detect(Path("Posix.swift"), posix_source)
        self.assertEqual(set(hits.keys()), {CAT_FT, CAT_BT})

    def test_ignores_debug_and_paid_gated_api_usage(self):
        detect = PRIVACY["detect_required_reason_apis"]
        source = """\
#if DEBUG
let uptime = ProcessInfo.processInfo.systemUptime
#endif
#if RIDU_PAID_PASS
@AppStorage("paid.setting") var flag = false
#endif
"""
        self.assertEqual(detect(Path("Gated.swift"), source), {})

    def test_coverage_flags_missing_category_and_missing_app_group_reason(self):
        declared = {CAT_UD: {"CA92.1"}}
        detected = {
            CAT_UD: {"CA92.1": ["A.swift:1"], "1C8F.1": ["B.swift:2"]},
            CAT_FT: {None: ["C.swift:3"]},
        }
        problems = list(PRIVACY["coverage_problems"]("RiduStation", declared, detected))
        self.assertEqual(problems, [
            f"RiduStation: missing {CAT_FT} in PrivacyInfo.xcprivacy (detected at C.swift:3)",
            f"RiduStation: {CAT_UD} is missing reason 1C8F.1 in PrivacyInfo.xcprivacy (detected at B.swift:2)",
        ])

    def test_repo_manifests_pass_full_audit(self):
        problems, summary = PRIVACY["audit_repo"](run_plutil=HAS_PLUTIL)
        self.assertEqual(problems, [])
        self.assertEqual(set(summary.keys()), set(PRIVACY["TARGETS"].keys()))
        for target_name in PRIVACY["TARGETS"]:
            self.assertIn(CAT_UD, summary[target_name]["declared"])
            self.assertIn(CAT_FT, summary[target_name]["declared"])

    def test_missing_plutil_reports_actionable_problem_without_crashing(self):
        with tempfile.TemporaryDirectory() as temp:
            manifest_path = Path(temp) / "PrivacyInfo.xcprivacy"
            manifest_path.write_bytes(plistlib.dumps(valid_manifest()))
            with patch("subprocess.run", side_effect=FileNotFoundError("plutil")):
                declared, problems = PRIVACY["validate_manifest_file"](
                    manifest_path, label="App", run_plutil=True
                )
        self.assertIn(CAT_UD, declared)
        self.assertEqual(len(problems), 1)
        self.assertIn("plutil not found", problems[0])
        self.assertIn("--no-plutil", problems[0])


if __name__ == "__main__":
    unittest.main()
