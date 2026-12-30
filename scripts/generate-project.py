#!/usr/bin/env python3
"""Generate the native project, shared scheme, property lists, privacy manifests, and entitlements."""
import argparse
import hashlib
import plistlib
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
NAME = "RiduStation"
PROJECT = f"{NAME}.xcodeproj"
WORKSPACE = f"{NAME}.xcworkspace"
APP = f"Apps/{NAME}"
WIDGET = f"{NAME}Widgets"
PERF_TESTS = f"{NAME}PerfUITests"
EXTENSION = f"Extensions/{WIDGET}"
WATCH = f"{NAME}Watch"
WATCH_WIDGET = f"{NAME}WatchWidgets"
WATCH_APP = f"Apps/{WATCH}"
WATCH_EXTENSION = f"Extensions/{WATCH_WIDGET}"
# Design tokens and complication faces that the Watch app and its widget extension both compile.
WATCH_SHARED = f"{WATCH_APP}/Shared"
BUNDLE = "com.kaush.ridustation"
WATCH_BUNDLE = f"{BUNDLE}.watchkitapp"
GROUP = f"group.{BUNDLE}"
TEAM = "AAL2CHQQFH"
PACKAGES = ("StationCore", "StationDesignKit", "StationPublicUI", "StationPublicWidgets")
TESTFLIGHT_CONDITIONS = "$(inherited) TESTFLIGHT"


def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


def array(items):
    return f'({", ".join(items)})'


class Project:
    def __init__(self):
        self.objects = []
        self.groups = []
        self.products = []
        self.packages = {
            name: self.object(name, "XCLocalSwiftPackageReference", relativePath=f"Packages/{name}")
            for name in PACKAGES
        }

    def object(self, label, kind, **fields):
        key = ident(label)
        body = " ".join(f"{field} = {value};" for field, value in fields.items())
        self.objects.append(f"\t\t{key} = {{ isa = {kind}; {body} }};\n")
        return key

    def configs(self, key, common, **overrides):
        ids = []
        release = overrides.get("Release", {})
        configurations = {
            "Debug": overrides.get("Debug", {}),
            "Release": release,
            "TestFlight": release | overrides.get("TestFlight", {}),
        }
        for mode, settings in configurations.items():
            settings = common | settings
            build_settings = " ".join(f"{k} = {v};" for k, v in settings.items())
            base = {"baseConfigurationReference": self.icon_config} if key in (NAME, WATCH) else {}
            ids.append(self.object(key + mode, "XCBuildConfiguration", name=mode, **base,
                                   buildSettings=f"{{ {build_settings} }}"))
        return self.object(key + "-configs", "XCConfigurationList", buildConfigurations=array(ids),
                           defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

    def phase(self, key, kind, files=(), **settings):
        return self.object(key, kind, buildActionMask=2147483647, files=array(files),
                           runOnlyForDeploymentPostprocessing=0, **settings)

    def embed(self, key, product, label, folder, path='""'):
        copy = self.object(key + "-file", "PBXBuildFile", fileRef=ident(product),
                           settings="{ ATTRIBUTES = (RemoveHeadersOnCopy); }")
        return self.phase(key, "PBXCopyFilesBuildPhase", (copy,), dstPath=path, dstSubfolderSpec=folder,
                          name=f'"{label}"')

    def file(self, path, kind):
        reference = self.object(path, "PBXFileReference", lastKnownFileType=kind, path=path,
                                sourceTree='"<group>"')
        self.groups.append(reference)
        return self.object(path + "-build", "PBXBuildFile", fileRef=reference)

    def dependency(self, owner, name):
        proxy = self.object(owner + "-proxy", "PBXContainerItemProxy", containerPortal=ident("project"),
                            proxyType=1, remoteGlobalIDString=ident(name), remoteInfo=name)
        return self.object(owner + "-dependency", "PBXTargetDependency", target=ident(name), targetProxy=proxy)

    def folder(self, path):
        group = self.object(path, "PBXFileSystemSynchronizedRootGroup", path=path, sourceTree='"<group>"')
        self.groups.append(group)
        return group

    def target(self, name, source, product, product_kind, target_kind, settings, *, packages=(),
               resources=(), extra_phases=(), dependencies=(), release=None, shared=(), sources=(), testflight=None):
        group = self.folder(source)
        reference = self.object(product, "PBXFileReference", explicitFileType=product_kind, path=product,
                                sourceTree="BUILT_PRODUCTS_DIR")
        self.products.append(reference)
        products = []
        frameworks = []
        for package in packages:
            dependency = self.object(f"{name}-{package}", "XCSwiftPackageProductDependency",
                                     package=self.packages[package], productName=package)
            products.append(dependency)
            frameworks.append(self.object(f"{name}-{package}-build", "PBXBuildFile", productRef=dependency))
        phases = [
            self.phase(name + "-sources", "PBXSourcesBuildPhase", sources),
            self.phase(name + "-frameworks", "PBXFrameworksBuildPhase", frameworks),
            self.phase(name + "-resources", "PBXResourcesBuildPhase", resources),
            *extra_phases,
        ]
        return self.object(name, "PBXNativeTarget",
                           buildConfigurationList=self.configs(name, settings, Release=release or {}, TestFlight=testflight or {}),
                           buildPhases=array(phases), buildRules="()", dependencies=array(dependencies),
                           fileSystemSynchronizedGroups=array([group, *shared]), name=name,
                           packageProductDependencies=array(products), productName=name, productReference=reference,
                           productType=f'"com.apple.product-type.{target_kind}"')

    def render(self):
        signing = {
            "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": TEAM,
            "TARGETED_DEVICE_FAMILY": "1", "PRODUCT_NAME": '"$(TARGET_NAME)"',
            "MARKETING_VERSION": "1.0.0", "CURRENT_PROJECT_VERSION": "1",
            "ENABLE_PREVIEWS": "YES", "SUPPORTS_MACCATALYST": "NO",
        }
        widget_privacy = self.file(f"{EXTENSION}/PrivacyInfo.xcprivacy", "text.xml")
        widget = self.target(WIDGET, f"{EXTENSION}/Sources", f"{WIDGET}.appex", '"wrapper.app-extension"',
                             "app-extension", {
                                 **signing, "PRODUCT_BUNDLE_IDENTIFIER": f"{BUNDLE}.widgets",
                                 "INFOPLIST_FILE": f"{EXTENSION}/Info.plist", "SKIP_INSTALL": "YES",
                                 "APPLICATION_EXTENSION_API_ONLY": "YES",
                                 "CODE_SIGN_ENTITLEMENTS": f"{EXTENSION}/{WIDGET}.entitlements",
                                 "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"',
                             }, packages=("StationPublicWidgets",), resources=(widget_privacy,))
        phase = self.embed("embed-extensions", f"{WIDGET}.appex", "Embed App Extensions", 13)
        watchos = {
            **signing, "SDKROOT": "watchos", "SUPPORTED_PLATFORMS": '"watchos watchsimulator"',
            "TARGETED_DEVICE_FAMILY": "4", "WATCHOS_DEPLOYMENT_TARGET": "26.0", "SKIP_INSTALL": "YES",
        }
        watch_shared = self.folder(WATCH_SHARED)
        gauges = self.folder("Packages/StationPublicUI/Sources/StationPublicUI/Watch")
        marks = self.folder("Packages/StationDesignKit/Sources/StationDesignKit/Marks")
        watch_widget_privacy = self.file(f"{WATCH_EXTENSION}/PrivacyInfo.xcprivacy", "text.xml")
        watch_widget = self.target(
            WATCH_WIDGET, f"{WATCH_EXTENSION}/Sources", f"{WATCH_WIDGET}.appex", '"wrapper.app-extension"',
            "app-extension", {
                **watchos, "PRODUCT_BUNDLE_IDENTIFIER": f"{WATCH_BUNDLE}.widgets",
                "INFOPLIST_FILE": f"{WATCH_EXTENSION}/Info.plist", "APPLICATION_EXTENSION_API_ONLY": "YES",
                "CODE_SIGN_ENTITLEMENTS": f"{WATCH_EXTENSION}/{WATCH_WIDGET}.entitlements",
                "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"',
            }, packages=("StationCore",), resources=(watch_widget_privacy,), shared=(watch_shared, marks, gauges))
        config = f"{APP}/Icons.xcconfig"
        self.icon_config = self.object(config, "PBXFileReference", lastKnownFileType="text.xcconfig",
                                       path=config, sourceTree='"<group>"')
        self.groups.append(self.icon_config)
        # The two apps share the same primary icon catalog and setting.
        watch_assets = self.object("watch-assets-build", "PBXBuildFile", fileRef=ident(f"{APP}/Assets.xcassets"))
        watch_privacy = self.file(f"{WATCH_APP}/PrivacyInfo.xcprivacy", "text.xml")
        watch = self.target(
            WATCH, f"{WATCH_APP}/Sources", f"{WATCH}.app", "wrapper.application", "application", {
                **watchos, "PRODUCT_BUNDLE_IDENTIFIER": WATCH_BUNDLE, "INFOPLIST_FILE": f"{WATCH_APP}/Info.plist",
                "CODE_SIGN_ENTITLEMENTS": f"{WATCH_APP}/{WATCH}.entitlements",
                "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks"',
            }, packages=("StationCore",), resources=(watch_assets, watch_privacy),
            extra_phases=(self.embed("embed-watch-extensions", f"{WATCH_WIDGET}.appex", "Embed App Extensions", 13),),
            dependencies=(self.dependency("watch-extension", WATCH_WIDGET),), shared=(watch_shared, marks, gauges))
        watch_phase = self.embed("embed-watch", f"{WATCH}.app", "Embed Watch Content", 16,
                                 '"$(CONTENTS_FOLDER_PATH)/Watch"')
        assets = self.file(f"{APP}/Assets.xcassets", "folder.assetcatalog")
        icons = self.file(f"{APP}/AlternateIcons.xcassets", "folder.assetcatalog")
        fixtures = self.file("Packages/StationPublicUI/TestSupport/StationPublicFixtureData/Fixture", "folder")
        visor = self.file("Packages/StationPublicUI/Sources/StationPublicUI/Lab/VisorHatch.metal", "sourcecode.metal")
        app_privacy = self.file(f"{APP}/PrivacyInfo.xcprivacy", "text.xml")
        notices = self.file("THIRD_PARTY_NOTICES.md", "net.daringfireball.markdown")
        app = self.target(NAME, f"{APP}/Sources", f"{NAME}.app", "wrapper.application", "application", {
            **signing, "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE, "INFOPLIST_FILE": f"{APP}/Info.plist",
            "CODE_SIGN_ENTITLEMENTS": f"{APP}/{NAME}.entitlements",
            "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        }, packages=PACKAGES,
            resources=(assets, icons, fixtures, app_privacy, notices), extra_phases=(phase, watch_phase),
            dependencies=(self.dependency("extension", WIDGET), self.dependency("watch", WATCH)),
            sources=(visor,), release={"EXCLUDED_SOURCE_FILE_NAMES": '"$(inherited) Fixture VisorHatch.metal"'},
            testflight={"EXCLUDED_SOURCE_FILE_NAMES": '"$(inherited) Fixture"'})
        tests = self.target(f"{NAME}Tests", f"{APP}/Tests", f"{NAME}Tests.xctest", "wrapper.cfbundle",
                            "bundle.unit-test", {
                                **signing, "PRODUCT_BUNDLE_IDENTIFIER": f"{BUNDLE}.tests",
                                "GENERATE_INFOPLIST_FILE": "YES",
                                "TEST_HOST": f'"$(BUILT_PRODUCTS_DIR)/{NAME}.app/{NAME}"',
                                "BUNDLE_LOADER": '"$(TEST_HOST)"',
                            }, packages=("StationCore",), dependencies=(self.dependency("tests", NAME),))
        perf_tests = self.target(PERF_TESTS, f"{APP}/PerfUITests", f"{PERF_TESTS}.xctest", "wrapper.cfbundle",
                                 "bundle.ui-testing", {
                                     **signing, "PRODUCT_BUNDLE_IDENTIFIER": f"{BUNDLE}.perf-uitests",
                                     "GENERATE_INFOPLIST_FILE": "YES", "TEST_TARGET_NAME": NAME,
                                 }, dependencies=(self.dependency("perf-tests", NAME),))
        products = self.object("products", "PBXGroup", children=array(self.products),
                               name="Products", sourceTree='"<group>"')
        root = self.object("root", "PBXGroup", children=array([*self.groups, products]), sourceTree='"<group>"')
        configs = self.configs("project", {
            "SDKROOT": "iphoneos", "ALWAYS_SEARCH_USER_PATHS": "NO", "IPHONEOS_DEPLOYMENT_TARGET": "27.0",
            "SWIFT_VERSION": "6.0", "SWIFT_APPROACHABLE_CONCURRENCY": "YES",
            "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        }, Debug={
            "ENABLE_TESTABILITY": "YES", "ONLY_ACTIVE_ARCH": "YES",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"DEBUG $(inherited)"', "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
        }, Release={
            "SWIFT_OPTIMIZATION_LEVEL": '"-O"', "SWIFT_COMPILATION_MODE": "wholemodule",
        }, TestFlight={
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": f'"{TESTFLIGHT_CONDITIONS}"',
        })
        project = self.object("project", "PBXProject", mainGroup=root, productRefGroup=products,
                              buildConfigurationList=configs, compatibilityVersion='"Xcode 16.0"',
                              packageReferences=array(self.packages.values()), projectDirPath='""', projectRoot='""',
                              targets=array((app, widget, watch, watch_widget, tests, perf_tests)))
        objects = "".join(self.objects)
        return (f"// !$*UTF8*$!\n{{\n\tarchiveVersion = 1;\n\tclasses = {{}};\n\tobjectVersion = 77;\n"
                f"\tobjects = {{\n{objects}\t}};\n\trootObject = {project};\n}}\n").encode()


def buildable_ref(target, product, container=PROJECT, identifier=None):
    return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{identifier or ident(target)}" '
            f'BuildableName="{product}" BlueprintName="{target}" ReferencedContainer="container:{container}"/>')


def scheme():
    app = buildable_ref(NAME, f"{NAME}.app")
    testables = [buildable_ref(f"{NAME}Tests", f"{NAME}Tests.xctest")]
    for package in PACKAGES:
        tests = f"{package}Tests"
        testables.append(buildable_ref(tests, f"{tests}.xctest", f"Packages/{package}", identifier=tests))
    entries = "\n".join(f'      <TestableReference skipped="NO">{test}</TestableReference>' for test in testables)
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries>
      <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
        {app}
      </BuildActionEntry>
    </BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB">
    <Testables>
{entries}
    </Testables>
  </TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB">
    <BuildableProductRunnable runnableDebuggingMode="0">{app}</BuildableProductRunnable>
    <StoreKitConfigurationFileReference identifier="../../Apps/RiduStation/Tests/Icons.storekit"/>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release">
    <BuildableProductRunnable runnableDebuggingMode="0">{app}</BuildableProductRunnable>
  </ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''.encode()


def watch_scheme():
    app = buildable_ref(WATCH, f"{WATCH}.app")
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries>
      <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
        {app}
      </BuildActionEntry>
    </BuildActionEntries>
  </BuildAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB">
    <BuildableProductRunnable runnableDebuggingMode="0">{app}</BuildableProductRunnable>
  </LaunchAction>
</Scheme>
'''.encode()


def perf_scheme():
    tests = buildable_ref(PERF_TESTS, f"{PERF_TESTS}.xctest")
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries>
      <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">
        {tests}
      </BuildActionEntry>
    </BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB">
    <Testables>
      <TestableReference skipped="NO">{tests}</TestableReference>
    </Testables>
  </TestAction>
</Scheme>
'''.encode()


def workspace():
    files = (PROJECT, *[f"Packages/{name}" for name in PACKAGES])
    refs = "\n".join(f'  <FileRef location="group:{escape(file)}"/>' for file in files)
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<Workspace version="1.0">\n{refs}\n</Workspace>\n'.encode()


def cloudkit_info(entitlements):
    """Tell the app its CloudKit container, and only when its signature allows one. `CKContainer` traps otherwise, and
    a TestFlight or App Store install has no provisioning profile the app could check for itself."""
    if "CloudKit" not in entitlements.get("com.apple.developer.icloud-services", []):
        return {}
    return {"StationCloudKitContainer": entitlements["com.apple.developer.icloud-container-identifiers"][0]}


def outputs():
    common = {
        "CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "$(PRODUCT_NAME)", "CFBundlePackageType": "$(PRODUCT_BUNDLE_PACKAGE_TYPE)",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)", "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "ITSAppUsesNonExemptEncryption": False, "StationPublicAppGroup": GROUP,
    }
    entitlements = {"com.apple.security.application-groups": [GROUP]}
    app_entitlements = {**entitlements}
    app = {
        **common, **cloudkit_info(app_entitlements), "CFBundleDisplayName": "Ridu Station",
        "CADisableMinimumFrameDurationOnPhone": True,
        "BGTaskSchedulerPermittedIdentifiers": [f"{BUNDLE}.refresh"],
        "UIBackgroundModes": ["fetch"],
        "UILaunchScreen": {"UIColorName": "LaunchGround"}, "NSSupportsLiveActivities": True,
        "NSPhotoLibraryAddUsageDescription": "Save shared cards to your photo library.",
        "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
        "CFBundleURLTypes": [{"CFBundleURLName": BUNDLE, "CFBundleURLSchemes": ["ridustation"]}],
        "UTExportedTypeDeclarations": [{
            "UTTypeIdentifier": "com.kaush.stationpublic.archive", "UTTypeDescription": "Ridu Station Backup",
            "UTTypeConformsTo": ["public.json"], "UTTypeTagSpecification": {"public.filename-extension": ["json"]},
        }],
    }
    widget = {**common, "CFBundleDisplayName": "Ridu Station",
              "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}}
    privacy = plistlib.dumps({
        "NSPrivacyTracking": False,
        "NSPrivacyTrackingDomains": [],
        "NSPrivacyCollectedDataTypes": [],
        "NSPrivacyAccessedAPITypes": [
            {
                "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
                "NSPrivacyAccessedAPITypeReasons": ["CA92.1", "1C8F.1"],
            },
            {
                "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryFileTimestamp",
                "NSPrivacyAccessedAPITypeReasons": ["C617.1"],
            },
        ],
    })
    entitlements = plistlib.dumps(entitlements)
    watch = {**common, "CFBundleDisplayName": "Ridu Station", "WKApplication": True,
             "WKCompanionAppBundleIdentifier": BUNDLE}
    return {
        f"{PROJECT}/project.pbxproj": Project().render(),
        f"{PROJECT}/TestFlight.xcconfig": (
            "// Pass with xcodebuild -xcconfig to apply the condition to local Swift packages.\n"
            "RIDU_STATION_SWIFT_CONDITIONS_TestFlight = TESTFLIGHT\n"
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) $(RIDU_STATION_SWIFT_CONDITIONS_$(CONFIGURATION))\n"
        ).encode(),
        f"{PROJECT}/xcshareddata/xcschemes/{PERF_TESTS}.xcscheme": perf_scheme(),
        f"{WORKSPACE}/xcshareddata/xcschemes/{NAME}.xcscheme": scheme(),
        f"{WORKSPACE}/xcshareddata/xcschemes/{WATCH}.xcscheme": watch_scheme(),
        f"{WORKSPACE}/contents.xcworkspacedata": workspace(),
        f"{APP}/Info.plist": plistlib.dumps(app),
        f"{APP}/PrivacyInfo.xcprivacy": privacy,
        f"{APP}/{NAME}.entitlements": plistlib.dumps(app_entitlements),
        f"{EXTENSION}/Info.plist": plistlib.dumps(widget),
        f"{EXTENSION}/PrivacyInfo.xcprivacy": privacy,
        f"{EXTENSION}/{WIDGET}.entitlements": entitlements,
        f"{WATCH_APP}/Info.plist": plistlib.dumps(watch),
        f"{WATCH_APP}/PrivacyInfo.xcprivacy": privacy,
        f"{WATCH_APP}/{WATCH}.entitlements": entitlements,
        f"{WATCH_EXTENSION}/Info.plist": plistlib.dumps(widget),
        f"{WATCH_EXTENSION}/PrivacyInfo.xcprivacy": privacy,
        f"{WATCH_EXTENSION}/{WATCH_WIDGET}.entitlements": entitlements,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check for byte differences without writing files.")
    args = parser.parse_args()
    drift = []
    for name, data in outputs().items():
        path = ROOT / name
        if path.exists() and path.read_bytes() == data:
            continue
        if args.check:
            drift.append(name)
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
    if drift:
        parser.exit(1, "\n".join(f"Generated file differs: {name}" for name in drift) + "\n")
    print("RiduStation project matches the generator" if args.check else "Generated RiduStation project")


if __name__ == "__main__":
    main()
