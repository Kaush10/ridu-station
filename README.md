<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg">
  <img src="docs/assets/hero-light.svg" width="860" alt="Ridu Station drawn as a metal desk instrument with two green ring eyes on its screen. Battery Charge reads 214 of 240 and fills at 12:17 PM.">
</picture>

**A local-first companion for Zenless Zone Zero on iPhone and Apple Watch.**

[Website](https://kaushrajesh.com/ridu-station/) &nbsp;·&nbsp; [Case study](https://kaushrajesh.com/projects/ridu-station/) &nbsp;·&nbsp; [Privacy](PRIVACY.md) &nbsp;·&nbsp; [Support](https://kaushrajesh.com/ridu-station/support.html) &nbsp;·&nbsp; [Report a bug](https://github.com/Kaush10/ridu-station/issues/new/choose)

</div>

Browse events, copy redemption codes, search the Codex, and plan pulls without signing in. Link HoYoLAB to check when your Battery Charge fills, view endgame scores, and review your builds. Ridu Station is free and open source under GPL-3.0-only, with no in-app purchases in v1.0.

## What it does

<p align="center">
  <img src="docs/assets/screen-today.webp" width="170" alt="Today on iPhone. The Inter-Knot pass calendar, Battery Charge at 182 of 240, and the HoYoLAB check-in on day 4.">
  <img src="docs/assets/screen-top-drawer.webp" width="170" alt="The Top Drawer open over Today. Battery Charge at 182 of 240, Engagement at 400 of 400, and an activity grid from August to November.">
  <img src="docs/assets/screen-yixuan-discs.webp" width="170" alt="Yixuan's six Drive Discs around the W-Engine. Slot 4, Yunkui Tales, is graded SSS with 48% CRIT DMG.">
  <img src="docs/assets/screen-remielle-discs.webp" width="170" alt="Remielle's six Drive Discs around the W-Engine. Slot 2, Freedom Blues, is graded GOD with 316 ATK.">
</p>

<p align="center">
  <img src="docs/assets/screen-boss-intel.webp" width="170" alt="Boss Intel for Dead End Butcher with phase 1 stats and resistances. Ice is -20 and Ether is +40.">
  <img src="docs/assets/screen-bangboos.webp" width="170" alt="The Bangboo shelf in the Codex. 43 Bangboos, 14 of them owned.">
  <img src="docs/assets/screen-w-engine.webp" width="170" alt="The Qingming Birdcage W-Engine page with its base ATK, HP, and passive.">
</p>

| Screen | What you can do |
| --- | --- |
| **Today** | Track Battery Charge, daily rituals, and deadlines. Claim the HoYoLAB daily check-in with one tap. |
| **Events** | See which events close next and copy or redeem active codes. |
| **Endgame** | Check scores and deadlines for Shiyu Defense and Deadly Assault. Squad Scan builds three squads from your roster without repeating an agent and explains each score. |
| **Agents** | Review Drive Disc grades and build breakdowns, or look up any public profile by UID through Enka.Network. |
| **Codex** | Look up agents, W-Engines, Bangboo, and bosses. |
| **Pulls** | Calculate exact odds from the published rates and import Signal Search history from UIGF v4 JSON files. |

## Widgets, Live Activities, and Apple Watch

| Where | What it shows |
| --- | --- |
| **Station widget** | Shows Battery Charge and four daily rituals on the Home Screen and Lock Screen. A `2x` row appears while a double drop event is active. |
| **Endgame widget** | Shows Deadly Assault and Shiyu Defense results and timers. Hidden bosses read `???`, and you can mask the rest. |
| **Widget Studio** | Crop agent art, boss art, or your own photo, or keep the plain hardware face. Your photos stay on your iPhone. |
| **Live Activities** | Battery appears within four hours of full. Endgame appears in the last 24 hours of an unfinished cycle. One shows at a time, and Battery goes first. |
| **Apple Watch** | Includes Today, Weeklies, and Endgame pages, watch face complications, Smart Stack widgets, and wrist check-in. |

## Privacy

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/flow-dark.svg">
  <img src="docs/assets/flow-light.svg" width="860" alt="HoYoLAB, Enka.Network and public feeds connect straight to the iPhone. The HoYoLAB session stops at the iPhone Keychain. Widgets, Live Activities and Apple Watch receive game records only.">
</picture>

- **No Ridu Station server.** Your iPhone connects directly to HoYoLAB, Enka.Network, and the public sources listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **No ads, analytics, or tracking.** The app privacy manifest declares no collected data and no tracking domains.
- **Device-only session storage.** You sign in on HoYoLAB's own page in a temporary browser window. Ridu Station stores session cookies in the iPhone Keychain for this device only and never sends them to widgets, Apple Watch, or exported backups.

See the [privacy policy](PRIVACY.md) for details on data storage and network requests. To report a vulnerability, follow the [security policy](SECURITY.md).

## Architecture

The iPhone and Apple Watch apps use SwiftUI and four local Swift packages.

| Part | Role |
| --- | --- |
| [`StationCore`](Packages/StationCore) | Game models, HoYoLAB and Enka.Network clients, build grading, pull odds, squad allocator, and local storage. No external package dependencies. |
| [`StationDesignKit`](Packages/StationDesignKit) | Color, type, radius, and motion tokens plus shared UI components. |
| [`StationPublicUI`](Packages/StationPublicUI) | Screens, sheets, account flows, and Widget Studio. |
| [`StationPublicWidgets`](Packages/StationPublicWidgets) | Widget timelines and Live Activities. |
| [`Apps`](Apps) | iPhone and Apple Watch app targets. |
| [`Extensions`](Extensions) | Widget extensions for iPhone and Apple Watch. |

## Build and test

Requires Xcode 27.2 or later. Targets iOS 27 and watchOS 26. Open `RiduStation.xcworkspace` and run the `RiduStation` scheme on an iOS 27.2 simulator. For device builds, set your own signing team and App Group across the app, widget, and Watch targets.

<details>
<summary>Build and test steps</summary>

<br>

```sh
swift test --package-path Packages/StationCore -Xswiftc -warnings-as-errors
swift test --package-path Packages/StationDesignKit -Xswiftc -warnings-as-errors
xcodebuild test -workspace RiduStation.xcworkspace -scheme RiduStation -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
python3 scripts/check-style.py
python3 scripts/check-release-hygiene.py
python3 scripts/generate-project.py --check
```

[`scripts/generate-project.py`](scripts/generate-project.py) generates the Xcode project. Edit the generator script instead of the project file.

</details>

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to propose a change.

## License

Source code is licensed under GNU General Public License v3.0 only ([LICENSE](LICENSE)). Game data, artwork, and fonts follow their own terms listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Ridu Station is an unofficial fan project and is not affiliated with, endorsed by, or sponsored by HoYoverse or COGNOSPHERE PTE. LTD.

Zenless Zone Zero, HoYoLAB and related names and artwork belong to HoYoverse and their respective owners.
