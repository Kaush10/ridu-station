#!/usr/bin/env python3
"""Build and update one development iPhone in place, with local icon switching."""

import argparse
import fcntl
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DERIVED = Path("/tmp/ridu-dd")
APP = DERIVED / "Build/Products/Debug-iphoneos/RiduStation.app"


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("udid", help="iPhone identifier from xcrun devicectl list devices")
    options = parser.parse_args()
    with open("/tmp/blackbook-xcode.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        run("xcodebuild", "build", "-workspace", "RiduStation.xcworkspace", "-scheme", "RiduStation",
            "-configuration", "Debug", "-destination", f"platform=iOS,id={options.udid}",
            "-derivedDataPath", DERIVED, "-jobs", "6", "-xcconfig", "scripts/LocalIcons.xcconfig",
            "SWIFT_OPTIMIZATION_LEVEL=-O")
        icons = plistlib.loads((APP / "Info.plist").read_bytes())["CFBundleIcons"]
        if not icons.get("CFBundleAlternateIcons"):
            raise SystemExit("No alternate icons in the app. Generate the icon catalog before installing.")
        run("codesign", "--verify", "--deep", "--strict", APP)
        run("xcrun", "devicectl", "device", "install", "app", "--device", options.udid, APP, "--timeout", "160")


if __name__ == "__main__":
    main()
