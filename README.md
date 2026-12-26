# Ridu Station

[Privacy](PRIVACY.md) · [Issues](https://github.com/Kaush10/ridu-station/issues)

Ridu Station is an unofficial Zenless Zone Zero companion for iPhone and Apple Watch. Search the Codex without signing in, or link HoYoLAB to check your Battery Charge and inspect your Drive Discs.

<p align="center">
  <img src="docs/assets/screen-yixuan-discs.webp" width="270" alt="Yixuan's slot 4 Yunkui Tales disc has an SSS grade and 48% CRIT DMG.">
  <img src="docs/assets/screen-remielle-discs.webp" width="270" alt="Remielle's slot 2 Freedom Blues disc has a GOD grade and 316 ATK.">
</p>

Tap a disc to see which rolls helped its grade. A small dot marks the weakest slot on the build. These screens use demo data.

<p align="center">
  <img src="docs/assets/screen-top-drawer.webp" width="270" alt="Today shows 182 of 240 Battery Charge, 400 of 400 engagement and the activity grid.">
  <img src="docs/assets/screen-w-engines.webp" width="270" alt="The Codex lists 106 W-Engines, with 25 on agents.">
</p>

## Privacy

There's no Ridu Station server. Your iPhone stores session cookies in its Keychain and sends them directly to HoYoLAB and HoYoverse for linked requests. See [PRIVACY.md](PRIVACY.md), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and [SECURITY.md](SECURITY.md).

## Build and test

Requires Xcode 27.2 or later. Targets iOS 27 and watchOS 26. Open `RiduStation.xcworkspace` and run the `RiduStation` scheme on an iOS 27.2 simulator. For device builds, set your own signing team and App Group across the app, widget, and Watch targets.

<details>
<summary>Build and test steps</summary>

```sh
swift test --package-path Packages/StationCore -Xswiftc -warnings-as-errors
swift test --package-path Packages/StationDesignKit -Xswiftc -warnings-as-errors
xcodebuild test -workspace RiduStation.xcworkspace -scheme RiduStation -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
python3 scripts/check-style.py
python3 scripts/check-release-hygiene.py
python3 scripts/generate-project.py --check
```

`scripts/generate-project.py` generates the Xcode project. Edit the generator script instead of the project file.

</details>

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to propose a change.

## License

Source code is licensed under GNU General Public License v3.0 only ([LICENSE](LICENSE)). Game data, artwork, and fonts follow their own terms listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Ridu Station is an unofficial fan project and is not affiliated with, endorsed by, or sponsored by HoYoverse or COGNOSPHERE PTE. LTD.

Zenless Zone Zero, HoYoLAB and related names and artwork belong to HoYoverse and their respective owners.
