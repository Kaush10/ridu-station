<div align="center">

# Ridu Station

**A quiet, local-first companion for Zenless Zone Zero on iPhone and Apple Watch.**

Battery Charge, events, endgame, builds, and pulls on one calm desk.
No account, no ads, no tracking.

[Website](https://kaushrajesh.com/ridu-station/) · [Privacy](PRIVACY.md) · [Support](https://kaushrajesh.com/ridu-station/support.html) · [Report a bug](https://github.com/Kaush10/ridu-station/issues/new/choose)

</div>

<!-- HERO_BANNER_AND_SCREENSHOTS_SLOT -->

## What it does

Ridu Station opens in guest mode. Public events, codes, the Codex, and the pull planner work right away. Link HoYoLAB when you want your own numbers.

**Today.** Your Battery Charge, daily tasks, and deadlines on one screen. Stamp the HoYoLAB daily check-in with one tap.

**Events and redemption codes.** A timeline of what's running and what closes next. Codes arrive with the public catalog. Copy one as a guest, or redeem it in the app with a linked profile.

**Endgame.** Shiyu Defense and Deadly Assault cycles with your scores and closing times. Squad Scan proposes three squads for three bosses from your synced roster, with no agent used twice. Its scoring model runs on your phone and shows the reason behind every point.

**Agents and the Codex.** Grade your agents' Drive Disc builds against what each role wants, compare builds, and keep a build history. Browse agents, W-Engines, Bangboo, and boss dossiers in the Codex. To see someone's builds without signing in, look up a public Enka showcase UID.

**Pulls.** Plan targets and see the exact odds at the published rates for the pulls you have. Import your Signal Search history with the link the game gives you. Ridu Station keeps the history on your device.

**Widgets, Live Activity, and Apple Watch.** Home Screen and Lock Screen widgets, a Battery Charge Live Activity, and a Watch app with a Battery complication and a Smart Stack widget. Your iPhone sends the Watch a snapshot. Your HoYoLAB session never leaves the iPhone.

## Privacy, kept local

- **No backend.** Ridu Station has no server of its own. Your iPhone talks directly to HoYoLAB, Enka.Network, and the public sources listed in the [third-party notices](THIRD_PARTY_NOTICES.md).
- **No ads, analytics, or tracking.** The app's privacy manifest declares no collected data types and no tracking domains.
- **Your session stays in the Keychain.** HoYoLAB handles your password on its own sign-in page. Ridu Station keeps the session cookies in the iPhone's device-only Keychain. Widgets, the Watch, and backups never receive them.
- **Open source.** Every network request is in this repository under GPLv3. Read it and check.

The full details are in the [privacy policy](PRIVACY.md) and the [security notes](SECURITY.md).

## Architecture

Ridu Station is a SwiftUI app split into four Swift packages and two app targets.

| Part | Role |
| --- | --- |
| [`StationCore`](Packages/StationCore) | Game models, HoYoLAB and Enka clients, build grading, pull odds, the endgame team allocator, and local storage. No package dependencies. |
| [`StationDesignKit`](Packages/StationDesignKit) | Shared color, type, radius, and motion tokens and SwiftUI components. |
| [`StationPublicUI`](Packages/StationPublicUI) | The app's screens, sheets, and account flows. |
| [`StationPublicWidgets`](Packages/StationPublicWidgets) | Widgets and the Battery Charge Live Activity. |
| [`Apps/RiduStation`](Apps/RiduStation) | The iPhone app. |
| [`Apps/RiduStationWatch`](Apps/RiduStationWatch) | The Apple Watch app. |

The widget extensions live in [`Extensions`](Extensions). [`scripts/generate-project.py`](scripts/generate-project.py) generates the Xcode project, so edit the generator instead of the project file.

## Building from source

You need Xcode 27.2 or later. Open `RiduStation.xcworkspace` and run the `RiduStation` scheme on an iOS 27.2 simulator. To run on a device, set your own signing team for the app, widget, and Watch targets and their shared App Group.

### Optional iPhone icons

The public build uses its bundled icon and hides the collection when the artwork is absent. The Watch keeps its own existing rendition. To prepare a licensed collection, run `uv run --with pillow python scripts/prepare-icons.py /path/to/Art` before opening Xcode. The folder needs the artwork index and both 1024 px PNGs for every entry in [Icons.txt](Apps/RiduStation/Icons.txt). Include four square RGB JPEGs for the store states (`state-asleep.jpg`, `state-doubt.jpg`, `state-huh.jpg` and `state-off.jpg`). The generated assets and build settings stay local to the checkout.

In Settings, tap an icon to preview it. Wake is free. One non-consumable unlocks the other icons. You choose separately whether to change your Home Screen. The shared Debug scheme uses a local StoreKit configuration. Distribution builds read the localized price and signed entitlements from Apple. The product identifier is `com.kaush.ridustation.icons`.

## Testing

```sh
swift test --package-path Packages/StationCore -Xswiftc -warnings-as-errors
swift test --package-path Packages/StationDesignKit -Xswiftc -warnings-as-errors
xcodebuild test -workspace RiduStation.xcworkspace -scheme RiduStation \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
python3 scripts/check-style.py
python3 scripts/generate-project.py --check
```

CI runs the package tests and the project and style checks on every push. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to propose a change.

## Unofficial fan project

Ridu Station is an unofficial fan project. It is not affiliated with, endorsed by, or sponsored by HoYoverse. Zenless Zone Zero, HoYoLAB, and related names and artwork are trademarks or property of HoYoverse and their respective owners.

The source code is licensed under the [GNU General Public License v3.0 only](LICENSE). Game data, artwork, software references, and the bundled font have their own terms, listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

[Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)
