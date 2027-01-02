#!/usr/bin/env python3
"""Check Release source and settings, and optionally inspect an .xcarchive or built .app."""
import argparse
import json
import plistlib
import re
import runpy
import shutil
import subprocess
from pathlib import Path
from xml.etree import ElementTree
from xml.parsers.expat import ExpatError

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "RiduStation.xcodeproj/project.pbxproj"
SCHEME = ROOT / "RiduStation.xcworkspace/xcshareddata/xcschemes/RiduStation.xcscheme"
VERSION = "1.0.0"
APP_GROUP = "group.com.kaush.ridustation"
HOST_BUNDLE_ID = "com.kaush.ridustation"
NOTICE = "THIRD_PARTY_NOTICES.md"
MANIFEST = "PrivacyInfo.xcprivacy"
CLOUDKIT_ENTITLEMENT_KEYS = (
    "com.apple.developer.icloud-container-identifiers",
    "com.apple.developer.icloud-services",
    "com.apple.developer.ubiquity-kvstore-identifier",
)
LAUNCH_DOCS = (
    Path("README.md"),
    Path("CONTRIBUTING.md"),
    Path("SECURITY.md"),
    Path("PRIVACY.md"),
    Path("THIRD_PARTY_NOTICES.md"),
    Path("docs/APP_STORE_LAUNCH_KIT.md"),
    Path("docs/RIDU-LAUNCH-MAP.md"),
    Path("docs/index.html"),
    Path("docs/privacy.html"),
    Path("docs/support.html"),
)
NON_AFFILIATION_MARKERS = (
    "unofficial",
    "not affiliated with",
    "hoyoverse",
    "cognosphere",
    "zenless zone zero",
)
LAUNCH_KIT_IDENTITY_TOKENS = (
    VERSION,
    HOST_BUNDLE_ID,
    f"{HOST_BUNDLE_ID}.widgets",
    f"{HOST_BUNDLE_ID}.watchkitapp",
    f"{HOST_BUNDLE_ID}.watchkitapp.widgets",
    APP_GROUP,
    "https://kaushrajesh.com/ridu-station/",
    "https://kaushrajesh.com/ridu-station/privacy.html",
    "https://kaushrajesh.com/ridu-station/support.html",
)
TARGETS = {
    "RiduStation": ("Apps/RiduStation", "."),
    "RiduStationWidgets": ("Extensions/RiduStationWidgets", "PlugIns/RiduStationWidgets.appex"),
    "RiduStationWatch": ("Apps/RiduStationWatch", "Watch/RiduStationWatch.app"),
    "RiduStationWatchWidgets": ("Extensions/RiduStationWatchWidgets",
                               "Watch/RiduStationWatch.app/PlugIns/RiduStationWatchWidgets.appex"),
}
PACKAGES = ("StationCore", "StationDesignKit", "StationPublicUI", "StationPublicWidgets")
SOURCE_ROOTS = (
    *(Path(source) / "Sources" for source, _ in TARGETS.values()),
    Path("Apps/RiduStationWatch/Shared"),
    *(Path("Packages") / package / "Sources" for package in PACKAGES),
    Path("Apps/RiduStation/Assets.xcassets"),
    Path("Apps/RiduStation/AlternateIcons.xcassets"),
)
STATION_LOGGER = Path("Packages/StationCore/Sources/StationCore/StationLog.swift")
STYLE = runpy.run_path(str(ROOT / "scripts/check-style.py"))
PRIVACY = runpy.run_path(str(ROOT / "scripts/check-privacy-manifests.py"))
BUNDLED_CATALOG_JSONS = (
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/events-zzz-en-US.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/banners-fandom.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/codex-art-sources.json"),
)
BUNDLED_ENKA_DIR = Path("Packages/StationCore/Sources/StationCore/Bundled/Enka")
OTHER_DEBUG_NAMES = (
    r"RIDU_WATCH_(?:FIXTURE|PAGE)|PublicFixture\w*|WatchFixture\w*|"
    r"Public(?:Kit|Head|Widget)Lab\w*|PublicKitSamples|Lab(?:Moment|Page|Section)|StationPerfHUD|"
    r"EventsCeremonyDebugStage|EndgameAfterglowDebugStage"
)
CEREMONY_LAB_NAMES = (
    r"(?i:ceremony ?lab)|LABFIRST|LABSECOND|"
    r"TodayClaimCeremony(?:Replays|Once)|TodayEngagementReplayOnce|TodayShowcasePolychromes|TodayPassTicketOverride|"
    r"replaySpent|showcaseExtra|labTicket"
)
DEBUG_NAMES = f"{OTHER_DEBUG_NAMES}|{CEREMONY_LAB_NAMES}"
OTHER_DEBUG_SYMBOL = re.compile(rf"\b(?:{OTHER_DEBUG_NAMES})\b")
OTHER_DEBUG_LITERAL = re.compile(rf'"(?:{OTHER_DEBUG_NAMES})"')
LAB_SYMBOL = re.compile(CEREMONY_LAB_NAMES)
DEBUG_SETTING = re.compile(r"(?<!\w)(?:-D\s*)?(?:DEBUG|TESTFLIGHT|RIDU_WATCH_FIXTURE|PublicFixture)(?!\w)")
PAID_FLAG = "RIDU_PAID_PASS"
PAID_SETTING = re.compile(rf"(?<!\w)(?:-D\s*)?{PAID_FLAG}(?!\w)")
PAID_TYPES = r"RiduStore|StationIcon(?:Store|Sheet|Row|Offer)|CraftTicket|WatchFinishPicker|CollectionFitting|StoreCard"
PAID_CODE = re.compile(
    rf"\b(?:{PAID_TYPES}|StoreKit|SKPayment\w*|StoreView|ProductView|SubscriptionStoreView|"
    r"setAlternateIconName|supportsAlternateIcons|alternateIconName|restoreCompletedTransactions|"
    r"currentEntitlements|canMakePayments)\b|\bpurchase\s*\(|\.\s*purchase\b|"
    r"\b(?:AppStore\s*\.\s*sync|Transaction\s*\.\s*updates|Product\s*\.\s*products)\b|\.\s*restore\s*\(\s*\)"
)
PAID_COPY = re.compile(r"craft\s*pass|ridu store|restore purchases|unlock widget frames|choose finish", re.I)
PAID_PRODUCT = re.compile(r"com\.kaush\.ridustation\.(?:craft|icons|widgets\.frames|share\.finishes|watch\.finishes)")
TOP_UP = re.compile(r"(?:hoyoverse\.com/(?:payment|top[-_]?up)|top[-_]?up\.hoyoverse\.com)", re.I)
PAID_ASSET = re.compile(r"^(?:StationIcons|IconState|Station\d+(?:Tile|Strip|Preview)|Station(?!01)\d+)")
RAW_OUTPUT = re.compile(r"\b(?:print|debugPrint|dump|NSLog|NSLogv|os_log(?:_with_type)?|"
                        r"fputs|fprintf|puts|standardOutput|standardError)\b")
TICKET = re.compile(r"ticket|inter[-_ ]?knot[-_ ]?membership", re.IGNORECASE)
PAPER_URL = re.compile(r"app\.paper\.design", re.IGNORECASE)
LAB_SHADER = re.compile(rb"visor(?:Vertex|Fragment|BakePlate|Composite)")
USER_AGENT_OVERRIDE = re.compile(r"\.(?:applicationNameForUserAgent|customUserAgent)\s*=(?!=)")
USER_AGENT_LITERAL = re.compile(r'"(?:applicationNameForUserAgent|customUserAgent)"')
USER_AGENT_DOC = re.compile(r"\b(?:applicationNameForUserAgent|customUserAgent)\b")
PERSONAL_EMAIL = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.edu\b", re.IGNORECASE)
TEMP_MEDIA = re.compile(r"(?:^|[-_])temp\.[^/]+$", re.IGNORECASE)


def flag_text(value):
    return " ".join(value) if isinstance(value, list) else value


def load_project():
    return plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", PROJECT]))


def load_project_problems():
    try:
        project = load_project()
    except FileNotFoundError:
        return ["RiduStation.xcodeproj: unable to inspect Xcode project (plutil not found)"]
    except subprocess.CalledProcessError as error:
        return [f"RiduStation.xcodeproj: plutil failed (exit {error.returncode})"]
    except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
        return [f"RiduStation.xcodeproj: invalid project plist ({error})"]
    return list(project_problems(project))


def project_problems(project):
    objects = project["objects"]
    root = objects[project["rootObject"]]

    def settings(owner):
        configs = objects[owner["buildConfigurationList"]]["buildConfigurations"]
        return next(objects[key]["buildSettings"] for key in configs if objects[key]["name"] == "Release")

    targets = {objects[key]["name"]: objects[key] for key in root["targets"]}
    project_settings = settings(root)
    host = targets.get("RiduStation")
    host_build = (project_settings | settings(host)).get("CURRENT_PROJECT_VERSION") if host else None
    for name, (directory, _) in TARGETS.items():
        if name not in targets:
            yield f"{name}: missing Xcode target"
            continue
        target = targets[name]
        release = settings(target)
        if release.get("MARKETING_VERSION", project_settings.get("MARKETING_VERSION")) != VERSION:
            yield f"{name}: Release MARKETING_VERSION must be {VERSION}"
        build = release.get("CURRENT_PROJECT_VERSION", project_settings.get("CURRENT_PROJECT_VERSION"))
        if not build:
            yield f"{name}: missing Release CURRENT_PROJECT_VERSION"
        elif host_build and build != host_build:
            yield f"{name}: Release CURRENT_PROJECT_VERSION must match RiduStation"
        for config in (project_settings, release):
            for key, value in sorted(config.items()):
                flags = key.startswith(("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "OTHER_SWIFT_FLAGS",
                                        "GCC_PREPROCESSOR_DEFINITIONS"))
                if flags and DEBUG_SETTING.search(flag_text(value)):
                    yield f"{name}: {key} enables Debug or fixture code in Release"
                if (flags and PAID_SETTING.search(flag_text(value))) or (key == PAID_FLAG and value == "YES"):
                    yield f"{name}: {key} enables paid features in Release"

        resources = {
            objects[objects[key]["fileRef"]].get("path", "")
            for phase in map(objects.get, target["buildPhases"]) if phase["isa"] == "PBXResourcesBuildPhase"
            for key in phase["files"]
        }
        for resource in sorted(resources):
            if resource.lower().endswith(".png") and TICKET.search(resource):
                yield f"{name}: {resource} is a bundled Inter-Knot ticket PNG (Q13)"
            if TEMP_MEDIA.search(Path(resource).name):
                yield f"{name}: {resource} is leftover temp media"
        manifest = f"{directory}/{MANIFEST}"
        if manifest not in resources or not (ROOT / manifest).is_file():
            yield f"{name}: missing {manifest} in the target's resources"
        if name == "RiduStation":
            if NOTICE not in resources or not (ROOT / NOTICE).is_file():
                yield f"{name}: missing {NOTICE} in the target's resources"
            if (any(Path(path).name == "Fixture" for path in resources)
                    and "Fixture" not in flag_text(release.get("EXCLUDED_SOURCE_FILE_NAMES", "")).split()):
                yield f"{name}: Release must exclude the Debug Fixture resource"
        for key in target.get("packageProductDependencies", []):
            if re.search(DEBUG_NAMES, objects[key]["productName"]):
                yield f"{name}: Debug fixture product linked to a shipping target"

    archive_action = ElementTree.parse(SCHEME).getroot().find("ArchiveAction")
    if archive_action is None or archive_action.get("buildConfiguration") != "Release":
        yield "RiduStation.xcscheme: archiving must use Release"


def package_problems():
    for name in PACKAGES:
        try:
            raw = subprocess.check_output(
                ["swift", "package", "--package-path", ROOT / "Packages" / name, "dump-package"]
            )
        except FileNotFoundError:
            yield f"{name}: unable to inspect SwiftPM manifest (swift not found)"
            continue
        except subprocess.CalledProcessError as error:
            yield f"{name}: swift package dump-package failed (exit {error.returncode})"
            continue
        try:
            manifest = json.loads(raw)
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            yield f"{name}: invalid swift package dump-package JSON ({error})"
            continue
        if not isinstance(manifest, dict) or not isinstance(manifest.get("targets"), list):
            yield f"{name}: invalid swift package dump-package JSON (missing targets list)"
            continue
        for target in manifest["targets"]:
            if target["type"] == "test" or target["name"] == "StationPublicFixtureData":
                continue
            for setting in target["settings"]:
                if (setting.get("condition") or {}).get("config") == "debug":
                    continue
                for kind, value in setting["kind"].items():
                    if kind in ("define", "unsafeFlags"):
                        flags = flag_text(value["_0"])
                        if DEBUG_SETTING.search(flags):
                            yield f"{name}/{target['name']}: SwiftPM {kind} enables Debug or fixture code in Release"
                        if PAID_SETTING.search(flags):
                            yield f"{name}/{target['name']}: SwiftPM {kind} enables paid features in Release"


def swift_problems(path, source):
    code, _ = STYLE["scan_swift"](source)
    uncommented, _ = STYLE["scan_swift"](source, keep_strings=True)
    for match in RAW_OUTPUT.finditer(code):
        line = code.count("\n", 0, match.start()) + 1
        yield f"{path}:{line}: use a typed StationLog event for diagnostics"
    if path != STATION_LOGGER:
        for match in re.finditer(r"\bLogger\b", code):
            line = code.count("\n", 0, match.start()) + 1
            yield f"{path}:{line}: only StationLog may use Logger"

    gates = []
    for line, (raw, cleaned) in enumerate(zip(uncommented.splitlines(), code.splitlines()), 1):
        directive = STYLE["cond_directive"].match(cleaned)
        if directive:
            kind, condition = directive.groups()
            debug_only = STYLE["is_debug_only"](condition)
            ceremony_lab = STYLE["is_ceremony_lab_gate"](path.as_posix(), condition)
            paid_only = STYLE["requires_flag"](condition, PAID_FLAG)
            if STYLE["testflight_condition"].search(condition) and not ceremony_lab:
                yield f"{path}:{line}: {STYLE['testflight_gate_error']}"
            if kind == "if":
                gates.append((debug_only, ceremony_lab, paid_only))
            elif kind == "endif" and gates:
                gates.pop()
            elif kind == "elseif" and gates:
                gates[-1] = (debug_only, ceremony_lab, paid_only)
            elif kind == "else" and gates:
                gates[-1] = (False, False, False)
            continue
        if TOP_UP.search(raw):
            yield f"{path}:{line}: external top-up link"
        if not any(paid_only for _, _, paid_only in gates) and (PAID_CODE.search(cleaned) or PAID_COPY.search(raw)):
            yield f"{path}:{line}: paid UI or purchase entry point requires #if {PAID_FLAG}"
        if any(debug_only for debug_only, _, _ in gates):
            continue
        if USER_AGENT_OVERRIDE.search(cleaned) or USER_AGENT_LITERAL.search(raw):
            yield f"{path}:{line}: embedded sign-in must use WebKit's default user agent"
        if PERSONAL_EMAIL.search(raw):
            yield f"{path}:{line}: personal university email in Release source"
        if PAPER_URL.search(raw):
            yield f"{path}:{line}: app.paper.design URL is reachable in Release"
        other_debug = OTHER_DEBUG_SYMBOL.search(cleaned) or OTHER_DEBUG_LITERAL.search(raw)
        if any(ceremony_lab for _, ceremony_lab, _ in gates):
            if other_debug:
                yield f"{path}:{line}: Debug fixture or unrelated Lab code is reachable in TestFlight"
                break
        elif (other_debug or LAB_SYMBOL.search(cleaned) or re.search(rf'"(?:{CEREMONY_LAB_NAMES})"', raw)
              or (cleaned.strip() and "Lab" in path.parts)):
            yield f"{path}:{line}: Debug fixture or Lab code is reachable in Release"
            break


def source_problems():
    icons = Path("Apps/RiduStation/Icons.xcconfig")
    for line, raw in enumerate((ROOT / icons).read_text(encoding="utf-8").splitlines(), 1):
        setting = STYLE["code"](raw).strip()
        if (re.match(r"RIDU_PAID_PASS\b.*=\s*YES\b", setting)
                or setting.startswith(("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "OTHER_SWIFT_FLAGS"))
                and PAID_SETTING.search(setting)):
            yield f"{icons}:{line}: paid features enabled by default"
    for folder in SOURCE_ROOTS:
        for path in sorted((ROOT / folder).rglob("*")):
            relative = path.relative_to(ROOT)
            if path.suffix == ".swift":
                yield from swift_problems(relative, path.read_text(encoding="utf-8"))
            elif path.suffix in (".strings", ".stringsdict", ".xcstrings"):
                content = path.read_text(encoding="utf-8")
                if PAID_COPY.search(content) or TOP_UP.search(content):
                    yield f"{relative}: paid copy or external top-up link"
                if PAPER_URL.search(content):
                    yield f"{relative}: app.paper.design URL in Release resource"
                if PERSONAL_EMAIL.search(content):
                    yield f"{relative}: personal university email in Release resource"
            elif path.suffix.lower() == ".json" and path.is_file():
                content = path.read_text(encoding="utf-8")
                if PAPER_URL.search(content):
                    yield f"{relative}: app.paper.design URL in Release resource"
                if PERSONAL_EMAIL.search(content):
                    yield f"{relative}: personal university email in Release resource"
            elif path.suffix.lower() == ".png" and TICKET.search(str(path.relative_to(ROOT / folder))):
                yield f"{relative}: bundled Inter-Knot ticket PNG (Q13)"
            if path.is_file() and TEMP_MEDIA.search(path.name):
                yield f"{relative}: leftover temp media in Release resources"


def temp_media_problems(root):
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(root)
        if TEMP_MEDIA.search(path.name):
            yield f"{relative}: leftover temp media"


def info_plist_problems(repo_root=ROOT):
    for name, (directory, _) in TARGETS.items():
        plist_rel = Path(directory) / "Info.plist"
        plist_path = repo_root / plist_rel
        if not plist_path.is_file():
            yield f"{name}: missing {plist_rel.as_posix()}"
            continue
        try:
            info = plistlib.loads(plist_path.read_bytes())
        except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
            yield f"{name}: invalid {plist_rel.as_posix()} ({error})"
            continue
        if not isinstance(info, dict) or info.get("ITSAppUsesNonExemptEncryption") is not False:
            yield f"{name}: {plist_rel.as_posix()} must set ITSAppUsesNonExemptEncryption to false"
            continue
        if info.get("StationPublicAppGroup") != APP_GROUP:
            yield f"{name}: {plist_rel.as_posix()} must set StationPublicAppGroup to {APP_GROUP}"
        if name == "RiduStation":
            usage = info.get("NSPhotoLibraryAddUsageDescription")
            if not isinstance(usage, str) or not usage.strip():
                yield f"{name}: {plist_rel.as_posix()} must set non-empty NSPhotoLibraryAddUsageDescription"
        if name == "RiduStationWatch" and info.get("WKCompanionAppBundleIdentifier") != HOST_BUNDLE_ID:
            yield f"{name}: {plist_rel.as_posix()} must set WKCompanionAppBundleIdentifier to {HOST_BUNDLE_ID}"
        if name != "RiduStation" and "StationCloudKitContainer" in info:
            yield f"{name}: {plist_rel.as_posix()} must not declare StationCloudKitContainer"


def entitlements_problems(repo_root=ROOT):
    for name, (directory, _) in TARGETS.items():
        ent_rel = Path(directory) / f"{name}.entitlements"
        ent_path = repo_root / ent_rel
        if not ent_path.is_file():
            yield f"{name}: missing {ent_rel.as_posix()}"
            continue
        try:
            ent = plistlib.loads(ent_path.read_bytes())
        except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
            yield f"{name}: invalid {ent_rel.as_posix()} ({error})"
            continue
        if not isinstance(ent, dict):
            yield f"{name}: invalid {ent_rel.as_posix()} (root object must be a dictionary)"
            continue
        groups = ent.get("com.apple.security.application-groups")
        if not isinstance(groups, list) or APP_GROUP not in groups:
            yield f"{name}: {ent_rel.as_posix()} must include App Group {APP_GROUP}"
        cloudkit_keys = [key for key in CLOUDKIT_ENTITLEMENT_KEYS if key in ent]
        if name != "RiduStation":
            if cloudkit_keys:
                yield f"{name}: {ent_rel.as_posix()} must not declare iCloud entitlements ({', '.join(cloudkit_keys)})"
            continue
        plist_path = repo_root / directory / "Info.plist"
        declared_container = None
        if plist_path.is_file():
            try:
                info = plistlib.loads(plist_path.read_bytes())
            except (OSError, ValueError, ExpatError, plistlib.InvalidFileException):
                info = None
            if isinstance(info, dict):
                declared_container = info.get("StationCloudKitContainer")
        services = ent.get("com.apple.developer.icloud-services")
        containers = ent.get("com.apple.developer.icloud-container-identifiers")
        has_cloudkit_entitlement = (
            isinstance(services, list) and "CloudKit" in services
            and isinstance(containers, list) and len(containers) > 0
        )
        if declared_container is not None:
            if not has_cloudkit_entitlement or declared_container not in containers:
                yield f"{name}: StationCloudKitContainer in Info.plist requires matching CloudKit entitlement"
        elif cloudkit_keys:
            yield f"{name}: {ent_rel.as_posix()} declares iCloud entitlements without StationCloudKitContainer in Info.plist"


def launch_docs_problems(repo_root=ROOT):
    for rel_path in LAUNCH_DOCS:
        full = repo_root / rel_path
        if not full.is_file():
            yield f"{rel_path.as_posix()}: missing launch documentation file"
            continue
        text = full.read_text(encoding="utf-8")
        if PAPER_URL.search(text):
            yield f"{rel_path.as_posix()}: app.paper.design URL in launch documentation"
        if USER_AGENT_DOC.search(text):
            yield f"{rel_path.as_posix()}: stale custom user-agent reference in launch documentation"
        if PERSONAL_EMAIL.search(text):
            yield f"{rel_path.as_posix()}: personal university email in launch documentation"


def launch_kit_consistency_problems(repo_root=ROOT):
    privacy_rel = Path("PRIVACY.md")
    privacy_path = repo_root / privacy_rel
    if privacy_path.is_file():
        lowered = privacy_path.read_text(encoding="utf-8").lower()
        for marker in NON_AFFILIATION_MARKERS:
            if marker not in lowered:
                yield f"{privacy_rel.as_posix()}: missing required non-affiliation marker {marker!r}"

    kit_rel = Path("docs/APP_STORE_LAUNCH_KIT.md")
    kit_path = repo_root / kit_rel
    if kit_path.is_file():
        text = kit_path.read_text(encoding="utf-8")
        for token in LAUNCH_KIT_IDENTITY_TOKENS:
            if token not in text:
                yield f"{kit_rel.as_posix()}: missing release identity token {token!r}"


def privacy_manifest_problems(repo_root=ROOT, *, run_plutil=True):
    problems, _ = PRIVACY["audit_repo"](repo_root, run_plutil=run_plutil)
    yield from problems


def bundled_json_problems(repo_root=ROOT):
    def check_json_file(rel_path):
        full = repo_root / rel_path
        if not full.is_file():
            yield f"{rel_path.as_posix()}: missing bundled fallback JSON"
            return
        try:
            text = full.read_text(encoding="utf-8")
        except OSError as error:
            yield f"{rel_path.as_posix()}: unreadable bundled JSON ({error})"
            return
        if not text.strip():
            yield f"{rel_path.as_posix()}: bundled fallback JSON is empty"
            return
        try:
            data = json.loads(text)
        except json.JSONDecodeError as error:
            yield f"{rel_path.as_posix()}: invalid bundled fallback JSON ({error})"
            return
        if not isinstance(data, (dict, list)) or len(data) == 0:
            yield f"{rel_path.as_posix()}: bundled fallback JSON must be a non-empty object or array"

    for rel_path in BUNDLED_CATALOG_JSONS:
        yield from check_json_file(rel_path)

    enka_dir = repo_root / BUNDLED_ENKA_DIR
    if not enka_dir.is_dir():
        yield f"{BUNDLED_ENKA_DIR.as_posix()}: missing bundled Enka directory"
        return
    enka_files = sorted(enka_dir.glob("*.json"))
    if not enka_files:
        yield f"{BUNDLED_ENKA_DIR.as_posix()}: no bundled Enka JSON files found"
        return
    for full in enka_files:
        yield from check_json_file(full.relative_to(repo_root))


def binary_problems(executable, label):
    try:
        symbols = subprocess.check_output(["strings", "-a", executable]).decode(errors="replace")
    except FileNotFoundError:
        yield f"{label}: unable to inspect binary strings (strings not found)"
        symbols = None
    except subprocess.CalledProcessError as error:
        yield f"{label}: strings failed (exit {error.returncode})"
        symbols = None
    if symbols is not None:
        if re.search(DEBUG_NAMES, symbols):
            yield f"{label}: Debug fixture or Lab symbol in the binary"
        if re.search(PAID_TYPES, symbols) or PAID_COPY.search(symbols) or TOP_UP.search(symbols):
            yield f"{label}: paid UI or top-up link in the binary"
        if PAID_PRODUCT.search(symbols):
            yield f"{label}: paid product identifier in the binary"
        if PAPER_URL.search(symbols):
            yield f"{label}: app.paper.design URL in the binary"
        if PERSONAL_EMAIL.search(symbols):
            yield f"{label}: personal university email in the binary"
    try:
        linked = subprocess.check_output(["otool", "-L", executable])
    except FileNotFoundError:
        yield f"{label}: unable to inspect linked frameworks (otool not found)"
        return
    except subprocess.CalledProcessError as error:
        yield f"{label}: otool failed (exit {error.returncode})"
        return
    if b"StoreKit.framework/" in linked:
        yield f"{label}: StoreKit linked in Release"


def catalog_problems(relative, assets):
    names = [
        value
        for asset in assets if isinstance(asset, dict)
        for key in ("Name", "RenditionName")
        if isinstance(value := asset.get(key, ""), str)
    ]
    if any(TICKET.search(name) for name in names):
        yield f"{relative}: compiled Inter-Knot ticket artwork (Q13)"
    if any(PAID_ASSET.search(name) for name in names):
        yield f"{relative}: compiled alternate icon artwork or metadata"


def archive_problems(path):
    app = path / "Products/Applications/RiduStation.app" if path.suffix == ".xcarchive" else path
    if app.suffix != ".app" or not app.is_dir():
        yield f"{path}: expected a built RiduStation.app or RiduStation.xcarchive"
        return
    if not (app / NOTICE).is_file():
        yield f"{app}: missing {NOTICE}"
    host_build = None
    for name, (directory, relative) in TARGETS.items():
        bundle = app / relative
        info_path = bundle / "Info.plist"
        if not info_path.is_file():
            yield f"{bundle}: missing target bundle or Info.plist"
            continue
        try:
            info = plistlib.loads(info_path.read_bytes())
        except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
            yield f"{bundle}: invalid Info.plist ({error})"
            continue
        if not isinstance(info, dict):
            yield f"{bundle}: invalid Info.plist (root object must be a dictionary)"
            continue
        for key, icons in info.items():
            if key == "CFBundleAlternateIcons" or (
                key.startswith("CFBundleIcons") and isinstance(icons, dict) and "CFBundleAlternateIcons" in icons
            ):
                yield f"{bundle}: alternate icons in Release"
        if info.get("CFBundleShortVersionString") != VERSION:
            yield f"{bundle}: CFBundleShortVersionString must be {VERSION}"
        build = info.get("CFBundleVersion")
        if bundle == app:
            host_build = build
        if not build:
            yield f"{bundle}: missing CFBundleVersion"
        elif host_build and build != host_build:
            yield f"{bundle}: CFBundleVersion must match RiduStation"
        if info.get("ITSAppUsesNonExemptEncryption") is not False:
            yield f"{bundle}: Info.plist must set ITSAppUsesNonExemptEncryption to false"
        if name != "RiduStation" and "StationCloudKitContainer" in info:
            yield f"{bundle}: Info.plist must not declare StationCloudKitContainer"
        manifest_path = bundle / MANIFEST
        if not manifest_path.is_file():
            yield f"{bundle}: missing {MANIFEST}"
        else:
            declared, manifest_errors = PRIVACY["validate_manifest_file"](manifest_path)
            yield from manifest_errors
            expected, _ = PRIVACY["validate_manifest_file"](ROOT / directory / MANIFEST)
            if not manifest_errors and declared != expected:
                yield f"{manifest_path}: required reasons differ from {name} source manifest"
        executable_name = info.get("CFBundleExecutable")
        if not isinstance(executable_name, str) or not executable_name:
            yield f"{bundle}: missing CFBundleExecutable in Info.plist"
            continue
        executable = bundle / executable_name
        if not executable.is_file():
            yield f"{bundle}: missing target executable"
            continue
        yield from binary_problems(executable, bundle)

    for resource in sorted(app.rglob("*")):
        relative = resource.relative_to(app)
        if resource.name in ("Fixture", "StationPublicFixtureData"):
            yield f"{relative}: bundled Debug fixture data"
        if resource.suffix == ".storekit":
            yield f"{relative}: bundled StoreKit test configuration"
        if resource.suffix.lower() == ".png" and TICKET.search(str(relative)):
            yield f"{relative}: bundled Inter-Knot ticket PNG (Q13)"
        if resource.is_file():
            if TEMP_MEDIA.search(resource.name):
                yield f"{relative}: leftover temp media in Release bundle"
            if resource.suffix == ".metallib" and LAB_SHADER.search(resource.read_bytes()):
                yield f"{relative}: Lab shader in Release"
            if resource.suffix.lower() in (".json", ".strings", ".stringsdict", ".xcstrings", ".plist"):
                decoded = resource.read_bytes().replace(b"\0", b"").decode(errors="replace")
                if PAPER_URL.search(decoded):
                    yield f"{relative}: app.paper.design URL in Release resource"
                if PERSONAL_EMAIL.search(decoded):
                    yield f"{relative}: personal university email in Release resource"
        if resource.suffix in (".dylib", ".framework"):
            binary = resource / resource.stem if resource.suffix == ".framework" else resource
            if binary.is_file():
                yield from binary_problems(binary, relative)
        if resource.suffix == ".car":
            try:
                raw_assets = subprocess.check_output(["xcrun", "assetutil", "--info", resource])
            except FileNotFoundError:
                yield f"{relative}: unable to inspect asset catalog (xcrun not found)"
                continue
            except subprocess.CalledProcessError as error:
                yield f"{relative}: xcrun assetutil failed (exit {error.returncode})"
                continue
            try:
                assets = json.loads(raw_assets)
            except (UnicodeDecodeError, json.JSONDecodeError) as error:
                yield f"{relative}: invalid assetutil JSON ({error})"
                continue
            if not isinstance(assets, list):
                yield f"{relative}: invalid assetutil JSON (expected a list)"
                continue
            yield from catalog_problems(relative, assets)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, help="also check the Release .xcarchive or built .app")
    parser.add_argument(
        "--source-only",
        action="store_true",
        help="check sources, Info.plists, privacy manifests, and bundled JSONs without Xcode/SwiftPM checks",
    )
    args = parser.parse_args()
    run_plutil = (shutil.which("plutil") is not None) if args.source_only else True
    problems = [
        *source_problems(),
        *info_plist_problems(),
        *entitlements_problems(),
        *launch_docs_problems(),
        *launch_kit_consistency_problems(),
        *privacy_manifest_problems(run_plutil=run_plutil),
        *bundled_json_problems(),
    ]
    if not args.source_only:
        problems = [*load_project_problems(), *package_problems(), *problems]
    if args.archive:
        problems.extend(archive_problems(args.archive))
    for problem in problems:
        print(problem)
    if problems:
        return 1
    if args.archive:
        scope = "source, settings and bundle" if not args.source_only else "source and bundle"
    elif args.source_only:
        scope = "source, manifests, plists and bundled JSONs"
    else:
        scope = "source and settings"
    print(f"Release hygiene passed ({scope}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
