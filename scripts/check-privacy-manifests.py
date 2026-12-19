#!/usr/bin/env python3
"""Validate PrivacyInfo.xcprivacy manifests and verify Required Reason API coverage."""
import argparse
import plistlib
import re
import runpy
import subprocess
from pathlib import Path
from xml.parsers.expat import ExpatError

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "RiduStation.xcodeproj/project.pbxproj"
STYLE = runpy.run_path(str(ROOT / "scripts/check-style.py"))

CAT_USER_DEFAULTS = "NSPrivacyAccessedAPICategoryUserDefaults"
CAT_FILE_TIMESTAMP = "NSPrivacyAccessedAPICategoryFileTimestamp"
CAT_DISK_SPACE = "NSPrivacyAccessedAPICategoryDiskSpace"
CAT_SYSTEM_BOOT_TIME = "NSPrivacyAccessedAPICategorySystemBootTime"
CAT_ACTIVE_KEYBOARDS = "NSPrivacyAccessedAPICategoryActiveKeyboards"

ALLOWED_TOP_LEVEL_KEYS = frozenset({
    "NSPrivacyTracking",
    "NSPrivacyTrackingDomains",
    "NSPrivacyCollectedDataTypes",
    "NSPrivacyAccessedAPITypes",
})

APPROVED_REASONS = {
    CAT_FILE_TIMESTAMP: frozenset({"DDA9.1", "C617.1", "3B52.1", "0A2A.1"}),
    CAT_SYSTEM_BOOT_TIME: frozenset({"35F9.1", "8FFB.1", "3D61.1"}),
    CAT_DISK_SPACE: frozenset({"85F4.1", "E174.1", "7D9E.1", "B728.1"}),
    CAT_ACTIVE_KEYBOARDS: frozenset({"3EC4.1", "54BD.1"}),
    CAT_USER_DEFAULTS: frozenset({"CA92.1", "1C8F.1", "C56D.1", "AC6B.1"}),
}

TARGETS = {
    "RiduStation": {
        "manifest": Path("Apps/RiduStation/PrivacyInfo.xcprivacy"),
        "source_dirs": (Path("Apps/RiduStation/Sources"),),
        "packages": ("StationCore", "StationDesignKit", "StationPublicUI", "StationPublicWidgets"),
    },
    "RiduStationWatch": {
        "manifest": Path("Apps/RiduStationWatch/PrivacyInfo.xcprivacy"),
        "source_dirs": (
            Path("Apps/RiduStationWatch/Sources"),
            Path("Apps/RiduStationWatch/Shared"),
            Path("Packages/StationDesignKit/Sources/StationDesignKit/Marks"),
            Path("Packages/StationPublicUI/Sources/StationPublicUI/Watch"),
        ),
        "packages": ("StationCore",),
    },
    "RiduStationWidgets": {
        "manifest": Path("Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy"),
        "source_dirs": (Path("Extensions/RiduStationWidgets/Sources"),),
        "packages": ("StationCore", "StationDesignKit", "StationPublicUI", "StationPublicWidgets"),
    },
    "RiduStationWatchWidgets": {
        "manifest": Path("Extensions/RiduStationWatchWidgets/PrivacyInfo.xcprivacy"),
        "source_dirs": (
            Path("Extensions/RiduStationWatchWidgets/Sources"),
            Path("Apps/RiduStationWatch/Shared"),
            Path("Packages/StationDesignKit/Sources/StationDesignKit/Marks"),
            Path("Packages/StationPublicUI/Sources/StationPublicUI/Watch"),
        ),
        "packages": ("StationCore",),
    },
}

PAID_FLAG = "RIDU_PAID_PASS"

# Patterns evaluated against comment-and-string-stripped Swift code unless noted.
USER_DEFAULTS_GENERAL = re.compile(r"\b(?:UserDefaults|NSUserDefaults|AppStorage)\b")
USER_DEFAULTS_APP_GROUP = re.compile(r"\b(?:UserDefaults|NSUserDefaults)\s*(?:\.\s*init\s*)?\(\s*suiteName\s*:")
FILE_TIMESTAMP_API = re.compile(
    r"\b(?:contentModificationDateKey|creationDateKey|attributeModificationDateKey|contentAccessDateKey|"
    r"fileCreationDate|fileModificationDate|NSURLCreationDateKey|NSURLContentModificationDateKey|"
    r"NSURLAttributeModificationDateKey|attributesOfItem|setAttributes)\b|"
    r"\.\s*(?:creationDate|modificationDate)\b|"
    r"(?<![.\w])(?:(?:Darwin|Glibc)\s*\.\s*)?(?:l?stat|fstat|fstatat)\s*\(\s*(?:\)|[^)]*&)|"
    r"(?<![.\w])(?:getattrlist|getattrlistbulk|fgetattrlist|getattrlistat)\s*\("
)
DISK_SPACE_API = re.compile(
    r"\b(?:volumeAvailableCapacityKey|volumeAvailableCapacityForImportantUsageKey|"
    r"volumeAvailableCapacityForOpportunisticUsageKey|volumeTotalCapacityKey|"
    r"NSURLVolumeAvailableCapacityKey|NSURLVolumeAvailableCapacityForImportantUsageKey|"
    r"NSURLVolumeAvailableCapacityForOpportunisticUsageKey|NSURLVolumeTotalCapacityKey|"
    r"systemFreeSize|systemSize|attributesOfFileSystem|"
    r"statfs|statvfs|fstatfs|fstatvfs|ATTR_VOL_SPACEFREE|ATTR_VOL_SPACEAVAIL|ATTR_VOL_SIZE)\b"
)
SYSTEM_BOOT_TIME_CODE = re.compile(
    r"\b(?:systemUptime|mach_absolute_time|mach_continuous_time|clock_gettime|clock_gettime_nsec_np|KERN_BOOTTIME)\b"
)
SYSTEM_BOOT_TIME_RAW = re.compile(r'"kern\.boottime"')
ACTIVE_KEYBOARDS_API = re.compile(r"\bactiveInputModes\b")


def detect_required_reason_apis(path, source):
    """Return {category: {reasons_or_any: [locations]}} for Release-reachable Swift code.

    Values are dicts mapping reason hint (`None` for any valid reason in the category,
    or a specific code like `"CA92.1"` / `"1C8F.1"`) to a list of `path:line` hits.
    """
    code, _ = STYLE["scan_swift"](source)
    uncommented, _ = STYLE["scan_swift"](source, keep_strings=True)
    findings = {}

    def record(category, reason_hint, line_no):
        findings.setdefault(category, {}).setdefault(reason_hint, []).append(f"{path}:{line_no}")

    gates = []
    for line_no, (raw, cleaned) in enumerate(zip(uncommented.splitlines(), code.splitlines()), 1):
        directive = STYLE["cond_directive"].match(cleaned)
        if directive:
            kind, condition = directive.groups()
            excluded = (
                STYLE["is_debug_only"](condition)
                or STYLE["is_ceremony_lab_gate"](path.as_posix(), condition)
                or STYLE["requires_flag"](condition, PAID_FLAG)
            )
            if kind == "if":
                gates.append(excluded)
            elif kind == "endif" and gates:
                gates.pop()
            elif kind == "elseif" and gates:
                gates[-1] = excluded
            elif kind == "else" and gates:
                gates[-1] = False
            continue

        if any(gates):
            continue

        if USER_DEFAULTS_APP_GROUP.search(cleaned):
            record(CAT_USER_DEFAULTS, "1C8F.1", line_no)
            remainder = USER_DEFAULTS_APP_GROUP.sub(" ", cleaned)
            if USER_DEFAULTS_GENERAL.search(remainder):
                record(CAT_USER_DEFAULTS, "CA92.1", line_no)
        elif USER_DEFAULTS_GENERAL.search(cleaned):
            record(CAT_USER_DEFAULTS, "CA92.1", line_no)

        if FILE_TIMESTAMP_API.search(cleaned):
            record(CAT_FILE_TIMESTAMP, None, line_no)

        if DISK_SPACE_API.search(cleaned):
            record(CAT_DISK_SPACE, None, line_no)

        if SYSTEM_BOOT_TIME_CODE.search(cleaned) or SYSTEM_BOOT_TIME_RAW.search(raw):
            record(CAT_SYSTEM_BOOT_TIME, None, line_no)

        if ACTIVE_KEYBOARDS_API.search(cleaned):
            record(CAT_ACTIVE_KEYBOARDS, None, line_no)

    return findings


def validate_manifest_data(data, label):
    """Validate a parsed PrivacyInfo.xcprivacy plist dict.

    Returns (declared_map, problems) where declared_map is {category: set(reasons)}.
    """
    problems = []
    declared = {}
    if not isinstance(data, dict):
        return declared, [f"{label}: root object must be a dictionary"]

    unknown_keys = sorted(set(data.keys()) - ALLOWED_TOP_LEVEL_KEYS)
    if unknown_keys:
        problems.append(f"{label}: unexpected top-level keys: {', '.join(unknown_keys)}")

    if data.get("NSPrivacyTracking") is not False:
        problems.append(f"{label}: NSPrivacyTracking must be false")

    tracking_domains = data.get("NSPrivacyTrackingDomains")
    if tracking_domains is not None and (not isinstance(tracking_domains, list) or len(tracking_domains) != 0):
        problems.append(f"{label}: NSPrivacyTrackingDomains must be an empty array")

    collected = data.get("NSPrivacyCollectedDataTypes")
    if not isinstance(collected, list) or len(collected) != 0:
        problems.append(f"{label}: NSPrivacyCollectedDataTypes must be an empty array")

    api_types = data.get("NSPrivacyAccessedAPITypes")
    if not isinstance(api_types, list):
        problems.append(f"{label}: NSPrivacyAccessedAPITypes must be an array")
        return declared, problems

    for index, entry in enumerate(api_types):
        if not isinstance(entry, dict):
            problems.append(f"{label}: NSPrivacyAccessedAPITypes[{index}] must be a dictionary")
            continue
        category = entry.get("NSPrivacyAccessedAPIType")
        reasons = entry.get("NSPrivacyAccessedAPITypeReasons")
        if not isinstance(category, str) or category not in APPROVED_REASONS:
            problems.append(f"{label}: unknown NSPrivacyAccessedAPIType {category!r}")
            continue
        if category in declared:
            problems.append(f"{label}: duplicate NSPrivacyAccessedAPIType {category}")
            continue
        if not isinstance(reasons, list) or not reasons:
            problems.append(f"{label}: {category} must declare at least one reason code")
            declared[category] = set()
            continue
        seen = set()
        for reason in reasons:
            if not isinstance(reason, str) or reason not in APPROVED_REASONS[category]:
                problems.append(f"{label}: invalid reason code {reason!r} for {category}")
            elif reason in seen:
                problems.append(f"{label}: duplicate reason code {reason} for {category}")
            else:
                seen.add(reason)
        declared[category] = seen

    return declared, problems


def validate_manifest_file(path, label=None, *, run_plutil=False):
    """Parse and validate a PrivacyInfo.xcprivacy file on disk."""
    label = label or str(path)
    if not path.is_file():
        return {}, [f"{label}: missing PrivacyInfo.xcprivacy"]
    try:
        raw = path.read_bytes()
        data = plistlib.loads(raw)
    except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
        return {}, [f"{label}: invalid property list ({error})"]

    declared, problems = validate_manifest_data(data, label)
    if run_plutil:
        try:
            result = subprocess.run(["plutil", "-lint", str(path)], capture_output=True, text=True)
        except FileNotFoundError:
            problems.append(f"{label}: plutil not found (install Xcode command line tools or pass --no-plutil)")
        else:
            if result.returncode != 0:
                detail = (result.stderr or result.stdout).strip()
                problems.append(f"{label}: plutil -lint failed ({detail})")
    return declared, problems


def target_swift_files(target_name, repo_root=ROOT):
    """Return deduplicated sorted Swift files compiled directly or transitively by `target_name`."""
    spec = TARGETS[target_name]
    roots = list(spec["source_dirs"]) + [Path("Packages") / pkg / "Sources" for pkg in spec["packages"]]
    files = set()
    for folder in roots:
        full = repo_root / folder
        if not full.exists():
            continue
        for swift_file in full.rglob("*.swift"):
            relative = swift_file.relative_to(repo_root)
            if set(relative.parts) & {".build", "Tests", "TestSupport"}:
                continue
            files.add(relative)
    return sorted(files)


def scan_target_apis(target_name, repo_root=ROOT):
    """Scan all Release-reachable Swift sources for `target_name`."""
    combined = {}
    for relative in target_swift_files(target_name, repo_root):
        file_hits = detect_required_reason_apis(relative, (repo_root / relative).read_text(encoding="utf-8"))
        for category, reason_map in file_hits.items():
            for reason_hint, locations in reason_map.items():
                combined.setdefault(category, {}).setdefault(reason_hint, []).extend(locations)
    return combined


def coverage_problems(target_name, declared, detected):
    """Compare declared categories/reasons in a manifest against detected Swift API usages."""
    for category, reason_map in sorted(detected.items()):
        sample = next(iter(reason_map.values()))[0]
        if category not in declared:
            yield f"{target_name}: missing {category} in PrivacyInfo.xcprivacy (detected at {sample})"
            continue
        declared_reasons = declared[category]
        if not declared_reasons:
            yield f"{target_name}: {category} has no valid reason codes (detected at {sample})"
            continue
        for reason_hint, locations in sorted(reason_map.items(), key=lambda item: item[0] or ""):
            if reason_hint and reason_hint not in declared_reasons:
                yield (
                    f"{target_name}: {category} is missing reason {reason_hint} "
                    f"in PrivacyInfo.xcprivacy (detected at {locations[0]})"
                )


def audit_repo(repo_root=ROOT, *, run_plutil=False):
    """Run manifest validation and API coverage audit across all targets.

    Returns (problems, summary) where summary maps target_name -> {manifest, declared, detected}.
    """
    problems = []
    summary = {}
    for target_name, spec in TARGETS.items():
        manifest_rel = spec["manifest"]
        manifest_path = repo_root / manifest_rel
        declared, manifest_problems = validate_manifest_file(
            manifest_path, label=f"{target_name} ({manifest_rel.as_posix()})", run_plutil=run_plutil
        )
        problems.extend(manifest_problems)
        detected = scan_target_apis(target_name, repo_root)
        if not manifest_problems:
            problems.extend(coverage_problems(target_name, declared, detected))
        summary[target_name] = {
            "manifest": manifest_rel.as_posix(),
            "declared": {cat: sorted(reasons) for cat, reasons in sorted(declared.items())},
            "detected": {
                cat: {hint or "any": locs for hint, locs in sorted(rmap.items(), key=lambda i: i[0] or "")}
                for cat, rmap in sorted(detected.items())
            },
        }
    return problems, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-v", "--verbose", action="store_true", help="print per-target API coverage summary")
    parser.add_argument("--no-plutil", action="store_true", help="skip invoking plutil -lint")
    args = parser.parse_args()
    problems, summary = audit_repo(ROOT, run_plutil=not args.no_plutil)
    if args.verbose:
        for target_name, info in summary.items():
            print(f"[{target_name}] {info['manifest']}")
            print(f"  declared: {info['declared']}")
            detected_counts = {
                cat: sum(len(locs) for locs in hints.values()) for cat, hints in info["detected"].items()
            }
            print(f"  detected: {detected_counts}")
    for problem in problems:
        print(problem)
    if problems:
        return 1
    print(f"Privacy manifests passed ({len(TARGETS)} targets verified).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
