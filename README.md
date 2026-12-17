<div align="center">

# Ridu Station

**A local-first companion for Zenless Zone Zero on iPhone and Apple Watch.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg">
  <img src="docs/assets/hero-light.svg" width="860" alt="Ridu Station drawn as a metal desk instrument. Battery Charge reads 214 of 240 and fills at 12:17 PM. Three daily rituals are done and the check-in is due. Deadly Assault and Shiyu Defense show results and time left.">
</picture>

[Website](https://kaushrajesh.com/ridu-station/) · [Privacy](PRIVACY.md) · [Support](https://kaushrajesh.com/ridu-station/support.html) · [Report a bug](https://github.com/Kaush10/ridu-station/issues/new/choose)

</div>

Open it as a guest for events, codes, the Codex and pull planning. Link HoYoLAB to see your own Battery Charge, scores and builds. Every feature is free.

## What it does

| Screen | What you get |
| --- | --- |
| **Today** | Battery Charge, daily rituals and deadlines on one screen. One tap stamps the HoYoLAB check-in. |
| **Events** | What's running, what closes next, and redemption codes to copy or redeem. |
| **Endgame** | Shiyu Defense and Deadly Assault scores and closing times. Squad Scan builds three squads from your roster, never repeats an agent, and shows the reason behind every point. |
| **Agents** | Drive Disc grades, build comparisons and build history. Look up any public showcase by UID. |
| **Codex** | Agents, W-Engines, Bangboo and boss dossiers. |
| **Pulls** | Exact odds at the published rates, and your Signal Search history. |

## At a glance

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/glance-dark.svg">
  <img src="docs/assets/glance-light.svg" width="860" alt="An iPhone with the Station and Endgame widgets and Battery in the Dynamic Island, a Battery Live Activity, and the Today page on Apple Watch.">
</picture>

<sub>Drawings with sample data.</sub>

| Where | What it shows |
| --- | --- |
| **Two widgets** | Station shows Battery Charge and four daily rituals. A `2×` row appears only while a double drop is running. Endgame shows Deadly Assault and Shiyu Defense results and timers. Hidden bosses read `???`, and you can mask the rest. Both fit the Home Screen and Lock Screen. |
| **Widget Studio** | Crop agent art, boss art or your own photo, or keep the plain hardware face. Your photos stay on your iPhone. |
| **Two Live Activities** | Battery appears within four hours of full. Endgame appears in the last 24 hours of an unfinished cycle. One shows at a time, and Battery goes first. Both support the Lock Screen, Dynamic Island, Always-On display and StandBy. |
| **Apple Watch** | Today, Weeklies and Endgame pages, plus complications and Smart Stack widgets. Check in from your wrist. |

## Optional finishes

Four collections of original finishes are for sale: App Icons, Widget Frames, Share Card Skins and Watch Finishes. Buy one, or get all four with the Craft Pass. Each is a single payment with no subscription. Game artwork is never for sale.

## Privacy

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/flow-dark.svg">
  <img src="docs/assets/flow-light.svg" width="860" alt="HoYoLAB, Enka.Network and public feeds connect straight to the iPhone. The HoYoLAB session stops at the iPhone Keychain. Widgets, Live Activities and Apple Watch receive game records only.">
</picture>

- **No server.** Your iPhone talks directly to HoYoLAB, Enka.Network and the public sources in the [third-party notices](THIRD_PARTY_NOTICES.md).
- **No ads, analytics or tracking.** The app's privacy manifest declares no collected data and no tracking domains.
- **Your session stays in the Keychain.** You sign in on HoYoLAB's own page. The session cookies stay in this iPhone's Keychain and never reach widgets, the Watch or exported backups.
- **You can check.** The code behind every network request is in this repository under GPLv3.

The [privacy policy](PRIVACY.md) covers the rest, and the [security notes](SECURITY.md) say how to report a problem.

## Architecture

Four Swift packages, an iPhone app and a Watch app. The interface is SwiftUI.

| Part | Role |
| --- | --- |
| [`StationCore`](Packages/StationCore) | Game models, HoYoLAB and Enka clients, build grading, pull odds, the squad allocator and local storage. No package dependencies. |
| [`StationDesignKit`](Packages/StationDesignKit) | Color, type, radius and motion tokens, and shared components. |
| [`StationPublicUI`](Packages/StationPublicUI) | Screens, sheets, account flows, Widget Studio and the store. |
| [`StationPublicWidgets`](Packages/StationPublicWidgets) | Widget timelines and Live Activities. |
| [`Apps`](Apps) | The iPhone and Apple Watch apps. |
| [`Extensions`](Extensions) | Widget extensions for both. |

## Build and test

You need Xcode 27.2 or later. The app runs on iOS 27 and watchOS 26.

<details>
<summary>Build, test and icon setup</summary>

<br>

Open `RiduStation.xcworkspace` and run the `RiduStation` scheme on an iOS 27.2 simulator. To run on a device, set your own signing team and App Group for the app, widget and Watch targets.

```sh
swift test --package-path Packages/StationCore -Xswiftc -warnings-as-errors
swift test --package-path Packages/StationDesignKit -Xswiftc -warnings-as-errors
xcodebuild test -workspace RiduStation.xcworkspace -scheme RiduStation \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
python3 scripts/check-style.py
python3 scripts/check-release-hygiene.py
python3 scripts/generate-project.py --check
```

`scripts/generate-project.py` writes the Xcode project. Change the generator, not the project file.

The Debug scheme uses a local StoreKit file, so test purchases cost nothing.

The artwork for the optional app icons isn't in this repository, and a build without it hides the icon collection. If you have the artwork folder, run `uv run --with pillow python scripts/prepare-icons.py /path/to/Art` before you open Xcode. The script needs the folder's `index.json`, light and dark 1024 px PNGs for every entry in [Icons.txt](Apps/RiduStation/Icons.txt), and the four store images `state-asleep.jpg`, `state-doubt.jpg`, `state-huh.jpg` and `state-off.jpg`.

</details>

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to propose a change.

## License

The source code is licensed under the [GNU General Public License v3.0 only](LICENSE). Game data, artwork and fonts have their own terms, listed in the [third-party notices](THIRD_PARTY_NOTICES.md).

Ridu Station is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by HoYoverse. Zenless Zone Zero, HoYoLAB and related names and artwork belong to HoYoverse and their respective owners.
