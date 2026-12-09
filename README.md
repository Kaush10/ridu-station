# Ridu Station

Ridu Station is an independent iOS companion for Zenless Zone Zero. Track Battery Charge, upcoming events, endgame cycles, agent builds, and Signal Search history.

- [StationCore](Packages/StationCore) models game data and handles storage and network requests.
- [StationDesignKit](Packages/StationDesignKit) supplies SwiftUI components and uses SF Pro through `StationTypography`.
- [StationPublicUI](Packages/StationPublicUI) contains the five app screens and account flows.
- [StationPublicWidgets](Packages/StationPublicWidgets) contains widgets and the Battery Charge Live Activity.

Ridu Station stores HoYoLAB sign-in cookies in the app's on-device Keychain. Widgets read a snapshot from the shared app container. Backups and widget snapshots never contain the sign-in cookies. [Privacy policy](PRIVACY.md)

## Build and test

Open `RiduStation.xcworkspace` in Xcode 27.2 and run the `RiduStation` scheme on an iOS 27.2 simulator. Building for an iPhone requires signing for both targets and the shared App Group.

```sh
swift test --package-path Packages/StationCore -Xswiftc -warnings-as-errors
swift test --package-path Packages/StationDesignKit -Xswiftc -warnings-as-errors
xcodebuild test -workspace RiduStation.xcworkspace -scheme RiduStation -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
python3 scripts/check-style.py
python3 scripts/generate-project.py --check
```

Run `python3 scripts/generate-project.py` after editing project settings in the generator.

To archive TestFlight build 17 with **Settings → Developer → Ceremony Lab**, run:

```sh
xcodebuild archive -workspace RiduStation.xcworkspace -scheme RiduStation \
  -configuration TestFlight -xcconfig RiduStation.xcodeproj/TestFlight.xcconfig \
  -destination 'generic/platform=iOS' -archivePath /tmp/RiduStation-1.0.0-17.xcarchive \
  MARKETING_VERSION=1.0.0 CURRENT_PROJECT_VERSION=17
```

The `-xcconfig` flag passes `TESTFLIGHT` to the `StationPublicUI` package.

For the App Store, archive with `Release` and check the archive and source with
`python3 scripts/check-release-hygiene.py --archive /path/to/RiduStation.xcarchive`.

Ridu Station source code is licensed under the [GNU General Public License v3.0 only](LICENSE). Game names and trademarks belong to their respective owners. [Third-party notices](THIRD_PARTY_NOTICES.md)
