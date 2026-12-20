<div align="center">

# Ridu Station

**A local-first companion for Zenless Zone Zero on iPhone and Apple Watch.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg">
  <img src="docs/assets/hero-light.svg" width="860" alt="Ridu Station drawn as a metal desk instrument. Battery Charge reads 214 of 240 and fills at 12:17 PM. Three daily rituals are done and the check-in is due. Deadly Assault and Shiyu Defense show results and time left.">
</picture>

[Website](https://kaushrajesh.com/ridu-station/) · [Case study](https://kaushrajesh.com/projects/ridu-station/) · [Privacy](PRIVACY.md) · [Support](https://kaushrajesh.com/ridu-station/support.html) · [Report a bug](https://github.com/Kaush10/ridu-station/issues/new/choose)

</div>

Browse events, copy redemption codes, search the Codex and plan pulls without signing in. Link HoYoLAB to see when your Battery Charge will be full, check your endgame scores and review your builds.

Ridu Station is free and open source. There are no in-app purchases in v1.0.

## What it does

| Screen | What you can do |
| --- | --- |
| **Today** | Track Battery Charge, daily rituals and deadlines. Check in to HoYoLAB with one tap. |
| **Events** | See which events end next and copy or redeem codes. |
| **Endgame** | Check scores and deadlines for Shiyu Defense and Deadly Assault. Squad Scan builds three squads from your roster without reusing agents and explains how it scores each squad. |
| **Agents** | Review Drive Disc grades and build breakdowns, or look up a public showcase by UID. |
| **Codex** | Look up agents, W-Engines, Bangboo and bosses. |
| **Pulls** | Calculate exact odds using the published rates and import your Signal Search history. |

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

## Privacy

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/flow-dark.svg">
  <img src="docs/assets/flow-light.svg" width="860" alt="HoYoLAB, Enka.Network and public feeds connect straight to the iPhone. The HoYoLAB session stops at the iPhone Keychain. Widgets, Live Activities and Apple Watch receive game records only.">
</picture>

- **No Ridu Station server.** Your iPhone connects directly to HoYoLAB, Enka.Network and the public sources listed in the [third-party notices](THIRD_PARTY_NOTICES.md).
- **No ads, analytics or tracking.** The app's privacy manifest declares no collected data and no tracking domains.
- **Your session stays on your iPhone.** You sign in on HoYoLAB's own page. Ridu Station stores session cookies in the iPhone Keychain and never shares them with widgets, Apple Watch or exported backups.

See the [privacy policy](PRIVACY.md) for details on data storage and network requests. To report a vulnerability, follow the [security policy](SECURITY.md).

## Architecture

The iPhone and Apple Watch apps use SwiftUI. Four Swift packages organize the code.

| Part | Role |
| --- | --- |
| [`StationCore`](Packages/StationCore) | Game models, HoYoLAB and Enka clients, build grading, pull odds, the squad allocator and local storage. No package dependencies. |
| [`StationDesignKit`](Packages/StationDesignKit) | Color, type, radius and motion tokens, and shared components. |
| [`StationPublicUI`](Packages/StationPublicUI) | Screens, sheets, account flows and Widget Studio. |
| [`StationPublicWidgets`](Packages/StationPublicWidgets) | Widget timelines and Live Activities. |
| [`Apps`](Apps) | The iPhone and Apple Watch apps. |
| [`Extensions`](Extensions) | Widget extensions for both. |

## Build and test

You need Xcode 27.2 or later. The app runs on iOS 27 and watchOS 26.

<details>
<summary>Build and test steps</summary>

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

iPhone and Watch use the same bundled icon by default. Run `python3 scripts/prepare-icons.py <artwork-folder>` with Pillow installed to prepare a local primary icon for both. Rerun it if you prepared icons before v1.0. The generated files stay out of Git.

Standard builds exclude alternate icons, their previews and the StoreKit UI. For development, pass `-xcconfig scripts/PaidPass.xcconfig` to `xcodebuild` to enable `RIDU_PAID_PASS` across targets and Swift packages. Omit it for v1.0 archives and run `python3 scripts/check-release-hygiene.py --archive <path>` on the result.

</details>

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to propose a change.

## License

The source code is licensed under the [GNU General Public License v3.0 only](LICENSE). Game data, artwork and fonts have their own terms, listed in the [third-party notices](THIRD_PARTY_NOTICES.md).

Ridu Station is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by HoYoverse. Zenless Zone Zero, HoYoLAB and related names and artwork belong to HoYoverse and their respective owners.
