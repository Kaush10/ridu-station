# Ridu Station launch readiness map

This document maps every screen, engine, extension, flow, and release gate in Ridu Station v1.0.0 so release status, test coverage, and remaining pre-launch tasks are visible in one place.

## Repository snapshot

- **Targets (`scripts/generate-project.py`):** `RiduStation` (`com.kaush.ridustation`, iOS 27.0), `RiduStationWidgets` (`com.kaush.ridustation.widgets`), `RiduStationWatch` (`com.kaush.ridustation.watchkitapp`, watchOS 26.0), `RiduStationWatchWidgets` (`com.kaush.ridustation.watchkitapp.widgets`), `RiduStationTests`, and `RiduStationPerfUITests`.
- **Swift packages:** `Packages/StationCore` (152 test files, 1,402 tests, plus `StationCoreBench`), `Packages/StationDesignKit` (27 test files, 262 tests), `Packages/StationPublicUI` (99 test files, 1,127 tests), and `Packages/StationPublicWidgets` (6 test files, 35 tests).
- **App and script tests:** `Apps/RiduStation/Tests` (4 test files, 31 tests), `Apps/RiduStation/PerfUITests` (2 UI test files, 49 tests), and `scripts/` (12 Python test files, 180 tests).
- **Release posture (v1.0.0):** Free, GPLv3, zero in-app purchases (`RIDU_PAID_PASS = NO` in `Apps/RiduStation/Icons.xcconfig`), zero bundled HoYoverse game artwork, zero third-party analytics or tracking SDKs, and `ITSAppUsesNonExemptEncryption = false` across all four targets.

## 1. Surface-by-surface matrix

Status definitions:

- **Done & Verified:** Implemented end-to-end, wired into Release builds, and backed by automated unit, boundary, or UI tests.
- **Built (Needs Polish or Verification):** Implemented and tested in code, but needs physical-device validation, final asset confirmation, or release-doc alignment before submission.
- **Designed (Not Built Yet):** Modeled or partially built in core packages, or gated off for post-v1.0, and not active in the v1.0 Release binary.
- **Missing Before Launch:** Required asset, configuration, or App Store Connect step that is not yet complete.

### Main app tabs and shell

| Area | Status | Key files | Test coverage | Remaining gaps |
| --- | --- | --- | --- | --- |
| App shell, 3-detent Top Drawer, sidebar, deep links (`ridustation://`) | Done & Verified | `Apps/RiduStation/Sources/RiduStationApp.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Shell/StationShell.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Shell/SidebarPanel.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Shell/PublicLink.swift`, `Packages/StationDesignKit/Sources/StationDesignKit/PublicHead.swift` | `SidebarTests`, `PublicLinkTests`, `KitHeadGeometryTests`, `DrawerPerformanceTests`, `StationOverhangTests`, `RiduStationColdLaunchUITests` | Confirm final shipping `IPHONEOS_DEPLOYMENT_TARGET` (`27.0` in `scripts/generate-project.py`). |
| Today tab (Battery CRT slab, Inter-Knot Pass well, Check-in ritual, Activity grid, Needs You, This Week, Active Now, Codes) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Today/TodayScreen.swift`, `TodayBody.swift`, `TodayBroadcastDeck.swift`, `TodayInstrument.swift`, `TodayPass.swift`, `TodayCheckInRitual.swift`, `TodayClaimCeremony.swift`, `Boards/TodayBoard.swift`, `Boards/PublicActivity.swift` | `TodayBoardTests`, `TodayBroadcastAndRitualTests`, `TodayClaimTests`, `TodayDeckChoiceTests`, `TodayEngagementTests`, `TodayFormatTests`, `TodayPassTests`, `TodayRedrawTests`, `TodayScrollInvalidationTests`, `TodayScrollPerfTests`, `InterKnotTicketDecodeTests` | Physical-device check of cold-launch cached reveal, check-in ritual, and Inter-Knot Pass cutout streaming. |
| Agents tab (Roster gallery/ledger, On Deck CRT card, Build inspection, Disc grading, Area Patrol domains, Bangboo sheet) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Agents/AgentsScreen.swift`, `AgentsDeck.swift`, `AgentsOnDeck.swift`, `AgentsOnDeckSlab.swift`, `BuildSheet.swift`, `BuildDiscs.swift`, `DomainsSheet.swift`, `BangbooSheet.swift`, `Boards/AgentsBoard.swift`, `Boards/BuildBoard.swift` | `AgentsBoardTests`, `AgentsBrowseTests`, `AgentsDeckTests`, `AgentsOnDeckTests`, `BuildBoardTests`, `BangbooBoardTests`, `DomainsBoardTests`, `DiscGradingEngineTests`, `CorpusCalibrationTests` | Public screenshots stay sanitized on Drive Discs and never expose raw account identifiers. |
| Codex tab (Bosses, W-Engines, Drive Discs, Bangboos, Agents, Boss Dossier, Stage Buffs, animated W-Engine discs) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Codex/CodexScreen.swift`, `CodexDeck.swift`, `CodexBoard.swift`, `CodexInstrument.swift`, `BossDossierSheet.swift`, `WEngineInspectSheet.swift`, `DriveDiscInspectSheet.swift`, `CodexAgentKitSheet.swift`, `CodexBangbooSheet.swift`, `StageBuffsSheet.swift` | `CodexBoardTests`, `CodexBrowseTests`, `CodexDeckTests`, `CompanionDepthTests`, `CompanionDetailLoadTests`, `WEngineDiscTests`, `BossShowcaseTests`, `CodexBoardFactsTests` | Preserve `???` spoiler redaction for unrevealed bosses on live rotations; spot-check live wiki/HoYoWiki asset fallbacks on device. |
| Endgame tab (Deadly Assault, Shiyu Defense, Season history, Teams usage, Afterglow ceremony, Squad Scan, Pull Advisor) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Endgame/EndgameScreen.swift`, `EndgameBody.swift`, `EndgameInstrument.swift`, `EndgameCycleSheet.swift`, `EndgameSeasonSheet.swift`, `EndgameTeamsSheet.swift`, `EndgameAfterglowSheet.swift`, `EndgameSquadScanSpace.swift`, `EndgamePullAdvisorSheet.swift`, `Boards/EndgameBoard.swift`, `Boards/EndgameSquadScanBoard.swift`, `Boards/PullAdvisorBoard.swift` | `EndgameBoardTests`, `EndgameAfterglowTests`, `EndgameBarScaleTests`, `EndgameSquadScanTests`, `PullAdvisorBoardTests`, plus 17 `StationCoreTests/Endgame` calibration and allocator suites | Verify Squad Scan edge-swipe dismissal and Afterglow reveal transitions on physical 120 Hz hardware. |
| Events tab (Running Now, Claimable, Redemption Codes & batch ceremony, Double Drops, Banners, Timeline playhead) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Events/EventsScreen.swift`, `EventsInstrument.swift`, `EventsClaims.swift`, `EventsCodesSheet.swift`, `EventsCeremony.swift`, `CodeEntrySheet.swift`, `EventsTimeline.swift`, `Boards/EventsBoard.swift` | `EventsBoardTests`, `EventsCeremonyTests`, `EventsClaimLandingTests`, `EventsRedeemTests`, `EventsWordsTests`, `CodeEntrySheetTests`, `CodeReceiptTests`, `KitPlayheadTests` | Spot-check live HoYoLAB code redemption rate-limit and captcha recovery on a real linked account. |
| Pulls tab (Exact probability planner, Cashback simulation, Wallet & Horizon forecast, History & Pity transfer, UIGF v4 and Signal Search link import) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Pulls/PullsScreen.swift`, `PullsBody.swift`, `PullsPlanEditor.swift`, `PullsWallet.swift`, `PullsProbabilityChart.swift`, `PullsHistorySheet.swift`, `PullsImportSheet.swift`, `Boards/PullsBoard.swift`, `Boards/PullsHistoryBoard.swift`, `Boards/PullsImportBoard.swift` | `PullsBoardTests`, `PullsImportTests`, `PullsPitySheetTests`, `PullsPlanEditorTests`, `PullsProbabilityChartTests`, `PullsWalletTests`, plus 14 `StationCoreTests/Pulls` suites | Verify Signal Search URL import and UIGF v4 file picker import on a physical device. |

### Drawers, studio flows, and secondary surfaces

| Area | Status | Key files | Test coverage | Remaining gaps |
| --- | --- | --- | --- | --- |
| First-run Welcome screen (`StationEntrance` / `FirstSignalView`) | Built (Needs Polish or Verification) | `Packages/StationPublicUI/Sources/StationPublicUI/Welcome/FirstSignalView.swift`, `FirstSignalFilm.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Welcome/Poster.jpg`, `Glass.png` | `WelcomeLifecycleTests`, `FirstSignalFilmTests` | `FirstSignal.mp4` is not bundled yet; Welcome displays `Poster.jpg` and `Glass.png` cleanly. Add approved silent video asset before submission if motion preview is planned for v1.0. |
| Account management, HoYoLAB sign-in, Verification, Enka UID lookup | Built (Needs Polish or Verification) | `Packages/StationPublicUI/Sources/StationPublicUI/Account/AccountContent.swift`, `AccountSignInSheet.swift`, `AccountVerifySheet.swift`, `AccountUIDSheet.swift`, `PublicWebView.swift`, `Station/PublicSignIn.swift`, `Station/PublicStation+Account.swift` | `AccountBoardTests`, `AccountFlowTests`, `AccountRecoveryStressTests`, `AccountStationTests`, `MultiAccountStationTests`, `SignInRecoveryTests`, `PublicKeychainTests` | `docs/APP_STORE_LAUNCH_KIT.md` still references a Safari user-agent override that `PublicWebView.swift` no longer sets and `scripts/check-release-hygiene.py` rejects. Align App Review notes and verify login + captcha popup on iOS device. |
| Share Studio (Agent Build share card and Endgame Trophy share card) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Agents/ShareSheet.swift`, `Endgame/EndgameShareSheet.swift`, `Share/ShareCardRenderer.swift`, `Share/AgentShareCardDrawing.swift`, `Share/EndgameShareCardDrawing.swift`, `Share/ShareCardSheet.swift` | `ShareCardTests`, `ShareCardCaptureTests`, `EndgameShareTests` | Confirm Save to Photos (`NSPhotoLibraryAddUsageDescription`), Copy PNG, and Share Sheet on a physical iPhone. |
| Settings, Notifications, Live Activity preferences, Diagnostics, Local JSON Backup/Restore | Built (Needs Polish or Verification) | `Packages/StationPublicUI/Sources/StationPublicUI/Shell/SidebarSettingsSheet.swift`, `Settings/BackupTransfer.swift`, `Boards/SettingsBoard.swift`, `Station/PublicNotify.swift`, `Station/PublicStation+Settings.swift`, `Apps/RiduStation/Sources/StationMetricKitCollector.swift` | `SettingsBoardTests`, `PublicBackupCodecTests`, `BackupRecoveryTests`, `StationDiagnosticStoreTests` | Verify `SettingsBoard.privacyURL` and `supportURL` (currently GitHub links) vs hosted `kaushrajesh.com/ridu-station/` pages listed in `docs/APP_STORE_LAUNCH_KIT.md`. |
| Home Screen & Lock Screen Widgets, Widget Hub & Studio, Live Activities | Built (Needs Polish or Verification) | `Extensions/RiduStationWidgets/Sources/RiduStationWidgetsBundle.swift`, `Packages/StationPublicWidgets/Sources/StationPublicWidgets/`, `Packages/StationPublicUI/Sources/StationPublicUI/Widgets/WidgetHub.swift`, `WidgetStudio.swift`, `WidgetLibrary.swift` | `WidgetBoardTests`, `WidgetTimelineTests`, `WidgetLinkTests`, `WidgetAccessibilityTests`, `ProxyEntityTests`, `LiveActivityTests`, `WidgetFactsTests`, `WidgetHubTests`, `WidgetLibraryTests` | Confirm Home Screen, Lock Screen, Dynamic Island, StandBy, and photo-picker crop preset rendering on a physical iPhone. |
| Apple Watch app & Complications (`RiduStationWatch`, `RiduStationWatchWidgets`) | Built (Needs Polish or Verification) | `Apps/RiduStationWatch/Sources/`, `Apps/RiduStationWatch/Shared/`, `Extensions/RiduStationWatchWidgets/Sources/RiduStationWatchWidgetsBundle.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Station/WatchCompanionBridge.swift`, `Packages/StationCore/Sources/StationCore/Watch/` | 7 `StationCoreTests/Watch` suites (`WatchBatteryBoundsTests`, `WatchSnapshotStoreTests`, `WatchStationSnapshotTests`, `WatchStationStateTests`, `WatchTimelineTests`, `WatchWireTests`) plus `WatchCompanionBridgeTests` | No watchOS UI test target yet; verify WatchConnectivity context sync, complications, and remote daily check-in on a paired physical Apple Watch. |
| Background App Refresh (`BGAppRefreshTask`) | Built (Needs Polish or Verification) | `Apps/RiduStation/Sources/SystemBackgroundRefreshScheduler.swift`, `Packages/StationPublicUI/Sources/StationPublicUI/Station/BackgroundRefreshCoordinator.swift` | `BackgroundRefreshCoordinatorTests` | Verify `com.kaush.ridustation.refresh` execution and widget/Live Activity updates on a physical device. |
| CloudKit private-database auto-sync | Designed (Not Built Yet) | `Packages/StationCore/Sources/StationCore/Store/CloudKitAutoSyncCoordinator.swift`, `CloudKitBackupAdapter.swift`, `CloudKitPrivateDatabase.swift`, `CloudBackupRecord.swift` | `CloudKitSyncTests`, `CloudKitAccountSwitchTests`, `CloudKitPrivateDatabaseTests`, `BackupSyncAdapterTests` | Engine is implemented and unit-tested in `StationCore`, but `Apps/RiduStation/RiduStation.entitlements` has no iCloud entitlement and `PublicStation` does not instantiate `CloudKitAutoSyncCoordinator` or present an Apple Account switch confirmation UI. Keep out of v1.0 (rely on JSON export/import) or finish app wiring and entitlements before enabling. |
| Monetization, Craft Pass, StoreKit 2, Alternate App Icons (`RIDU_PAID_PASS`) | Designed (Not Built Yet) | `Packages/StationPublicUI/Sources/StationPublicUI/Settings/RiduStore.swift`, `StationIconStore.swift`, `StationIconSheet.swift`, `CollectionFitting.swift`, `Packages/StationCore/Sources/StationCore/Store/StationCraft.swift`, `Apps/RiduStation/Tests/Icons.storekit`, `scripts/PaidPass.xcconfig` | `StationIconStoreTests`, `StationIconArtTests`, `StationIconsTests`, `StationCraftTests` (compiled only when `RIDU_PAID_PASS` is set) | Intentionally excluded from v1.0 Release (`RIDU_PAID_PASS = NO`, StoreKit unlinked, verified by `scripts/check-release-hygiene.py`). Activate only in a post-v1.0 release with App Store Connect IAP products and prepared icon assets. |
| Debug/TestFlight Labs & Launch Hatch (`CeremonyLab`, `VisorHatch`) | Done & Verified | `Packages/StationPublicUI/Sources/StationPublicUI/Lab/` (`CeremonyLab.swift`, `VisorBootChoreography.swift`, `VisorHatch.metal`, `PerfGlassLab.swift`, `DeckLab.swift`, `ArtworkLab.swift`) | `CeremonyLabTests`, `CeremonyLabPreviewTests`, `VisorHatchScriptTests` | Excluded from Release via `#if DEBUG || TESTFLIGHT` and `EXCLUDED_SOURCE_FILE_NAMES` (`Fixture VisorHatch.metal`), enforced by `scripts/check-style.py` and `scripts/check-release-hygiene.py`. |

### Core engines and data pipelines (`StationCore` and `StationDesignKit`)

| Engine | Status | Key files | Test coverage | Remaining gaps |
| --- | --- | --- | --- | --- |
| Public Catalog, Events Feed, Banners Feed, OTA pipeline | Done & Verified | `Packages/StationCore/Sources/StationCore/Catalog/`, `scripts/build-catalog.py`, `scripts/build_ota_artifacts.py`, `.github/workflows/update-catalog.yml` | 11 `StationCoreTests/Catalog` suites + `test-build-catalog.py`, `test_build_ota_artifacts.py`, `test-ota-failover-chaos.py` | Confirm live `catalog-data` branch artifacts match installed v1 schema right before launch. |
| HoYoLAB client, cookie jar, dynamic secret, read gate, Keychain vault | Done & Verified | `Packages/StationCore/Sources/StationCore/HoYoLAB/` | 22 `StationCoreTests/HoYoLAB` suites + `HoYoLABHardeningTests`, `HoYoLABFuzzTests` | Monitor live HoYoLAB endpoints during final pre-submission smoke pass. |
| Enka.Network showcase client, stat calculator, bundled/OTA tables | Done & Verified | `Packages/StationCore/Sources/StationCore/Enka/` | 5 `StationCoreTests/Enka` suites + `EnkaFuzzTests`, `EnkaGradingCatalogHardeningTests` | None blocking v1.0. |
| Drive Disc grading engine & build diff history | Done & Verified | `Packages/StationCore/Sources/StationCore/Grading/` | 12 `StationCoreTests/Grading` suites | None blocking v1.0. |
| Endgame team scoring, 3-room allocator, Roster Pull Advisor | Done & Verified | `Packages/StationCore/Sources/StationCore/Endgame/` | 17 `StationCoreTests/Endgame` suites | None blocking v1.0. |
| Gacha probability, cashback convolution, pull luck, UIGF v4 & Signal Search importer | Done & Verified | `Packages/StationCore/Sources/StationCore/Pulls/` | 14 `StationCoreTests/Pulls` suites + `ImportFuzzTests`, `UIGFAndSignalLinkFuzzTests` | None blocking v1.0. |
| Local archive store, migrations, fast JSON codec, backup codec | Done & Verified | `Packages/StationCore/Sources/StationCore/Store/` | 21 `StationCoreTests/Store` suites + `PersistenceMergeFuzzTests`, `StorageFuzzTests` | None blocking v1.0. |
| Companion wiki clients, search engines, Inter-Knot ticket cutout processor, media validator | Done & Verified | `Packages/StationCore/Sources/StationCore/Companion/` | 21 `StationCoreTests/Companion` suites | None blocking v1.0. |
| Design kit (`PublicHead`, `CRTGlass`, `PublicImageCache`, `PublicSurfaces`, `PublicFramedImage`, `ActivityGrid`, `StationDrawer`) | Done & Verified | `Packages/StationDesignKit/Sources/StationDesignKit/` | 27 `StationDesignKitTests` suites (including 120 Hz and raster cache perf guards) | None blocking v1.0. |

### Missing before launch (summary)

| Item | Category | Exact location / action |
| --- | --- | --- |
| Align App Review Notes with `PublicWebView.swift` | Documentation / App Review | Update Section 2 of `docs/APP_STORE_LAUNCH_KIT.md` to remove the stale `applicationNameForUserAgent` paragraph so App Review notes match code and `scripts/check-release-hygiene.py`. |
| Final primary app icon and optional welcome video | Design / Assets | Confirm whether Release uses committed `Apps/RiduStation/Assets.xcassets/AppIcon.appiconset/AppIcon.png` or prepared light/dark Wake icon via `scripts/prepare-icons.py`. Optionally supply approved `FirstSignal.mp4` + `Poster.jpg` in `Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Welcome/`. |
| Physical-device Release archive verification | QA / Release Hygiene | Build a Release `.xcarchive`, run `python3 scripts/check-release-hygiene.py --archive <path>`, and complete physical iPhone + Apple Watch smoke pass. |
| App Store Connect metadata and live web pages | Apple Portal / App Review | Verify `https://kaushrajesh.com/ridu-station/`, `privacy.html`, and `support.html` are deployed and reachable, complete App Privacy ("Data Not Collected"), Age Rating, Export Compliance, screenshots, and App Review Notes. |

## 2. First-run and full-product flows

### Onboarding and guest entry

- **Cold start resolution (`PublicStation.start` calling `settleWelcome`):** Opens the local archive off the main thread (`StationPublicStore`), reads `PublicWelcomeStore`, and sets `welcomeState` to `.welcome` for brand-new installs with an empty archive or `.admitted` for returning users and linked accounts.
- **Three first-run paths (`FirstSignalView`):**
  1. **Sign in with HoYoLAB:** Opens `AccountSignInSheet` (`PublicWebView` with non-persistent `WKWebsiteDataStore`). Captures scoped HoYoLAB cookies, reads game roles, saves session to device-only Keychain (`KeychainSecretStorage`), absorbs guest scratchpad plans and event claims into the selected UID, and admits into Today.
  2. **Use UID:** Opens `AccountUIDSheet`, queries `EnkaZZZClient`, previews public showcase profile, saves UID-only profile without HoYoLAB cookies, and admits into the app.
  3. **Continue as guest:** Calls `station.continueAsGuest()`, keeps local guest pull plans and event claims, and opens Today in guest/catalog mode with full access to Events, Codes, Codex, Pulls planner, UIGF v4 import, and manual region selection in Settings.

### Sample and demo mode

- **Release builds:** There is no fake-account demo toggle in Release builds. Guest Mode provides live Events, Codes, Codex, Pulls probability planning, UIGF v4 file import, and public Enka UID lookup without signing in.
- **Debug and TestFlight builds:** `PublicFixture` (`Packages/StationPublicUI/Sources/StationPublicUI/Fixture/`) and `CeremonyLab` (`Packages/StationPublicUI/Sources/StationPublicUI/Lab/CeremonyLab.swift`) provide deterministic offline scenes (Today, Agents, Codex, Endgame, Pulls, Events, cold launch) for UI tests, perf suites, and recordings. Fixture resources are stripped from Release via `EXCLUDED_SOURCE_FILE_NAMES`.

### HoYoLAB and Enka import and refresh

- **HoYoLAB refresh (`PublicStation.refreshHoYoLAB`):** Reads Today (Battery, Engagement, Scratch Card, Video Store, Inter-Knot Pass, weekly meters), Shiyu Defense, Deadly Assault, Roster Agents, Bangboos, and Index stats, followed by daily Check-In status and one-time activity history backfill (`startActivityBackfill`). Foreground resumes after 15 minutes (`resumeAfter`) or across a daily server reset trigger a refresh automatically.
- **Enka showcase refresh (`PublicStation+Agents.swift`):** Supports UID-only profiles and complements HoYoLAB builds with exact substat roll precision via `EnkaZZZClient` and `StatCalculator` backed by bundled + OTA `EnkaTables`.
- **Pulls import (`PublicStation+Pulls.swift`):** Supports two paths: (1) local UIGF v4 JSON file import via `FileImporter` (`UIGFPullImport`, 16 MB cap, parsed off the main thread, conflict-checked against saved streaks), and (2) pasted Signal Search URL import (`SignalSearchImporter`, direct client request to HoYoverse gacha log endpoint, never persisted or logged).

### CloudKit sync and local backups

- **Local JSON backup (`BackupTransfer.swift`, `PublicBackupCodec.swift`, `LocalFolderBackupAdapter.swift`):** Active in v1.0. Exports full archive (excluding Keychain sessions and Signal Search URLs) via Files exporter and keeps up to 7 local backup copies on device. Import supports **Merge** and **Replace** with preview counts and schema-version checks.
- **CloudKit sync (`CloudKitAutoSyncCoordinator.swift`):** Built and tested in `StationCore` (debounced sync, conflict retry, offline recovery, Apple ID switch detection with merge/replace confirmation). Not active in v1.0 because `RiduStation.entitlements` omits iCloud capabilities and `PublicStation` does not start the coordinator.

### Share Studio

- **Agent Build share card (`Agents/ShareSheet.swift`):** Live preview with toggles for 6-slot score breakdown and server region footer. Preloads required art via `PublicImageCache`, renders 3x PNG, and exports via `ShareLink`.
- **Endgame Trophy share card (`Endgame/EndgameShareSheet.swift`):** Highlights Deadly Assault or Shiyu Defense cycle results, boss spotlight, optional Ridu Stroll sticker, and toggles for UID and server region. Supports Share Sheet, Copy PNG to clipboard, and Save to Files (`fileExporter`).
- **Canvas strip renderer (`Share/ShareCardRenderer.swift`):** Renders cards in bounded strips on the main actor with `Task.yield()` between strips and encodes PNG off the main actor so UI scrolling stays responsive.

### Supporter and StoreKit monetization

- **v1.0 Release state:** Fully compiled out (`RIDU_PAID_PASS = NO`). No StoreKit framework linkage, no Ridu Store row in Settings, no alternate icon picker, no paid widget frames, no Watch paid finishes, and no paid share skins appear in Release. `scripts/check-release-hygiene.py` enforces this both on source and on the built `.xcarchive`.
- **Post-v1.0 readiness:** `StationIconStore`, `RiduStore`, `StationCraft`, `CollectionFitting`, `StationIconSheet`, and `Apps/RiduStation/Tests/Icons.storekit` implement StoreKit 2 non-consumable collections, Craft Pass, upgrade pricing, Ask to Buy pending state, restore purchases, and signed refund handling once opted in via `scripts/PaidPass.xcconfig`.

### Settings

- Accessible from the sidebar gear button (`SidebarSettingsSheet.swift`). Covers Widgets (`WidgetHub`), Apple Watch pairing and manual sync (`WatchSettings`), Sound Effects toggle, Guest Server Region selector (when unlinked), Live Activities configuration (`LiveActivitySettings`), Notification toggles (Battery before cap, Endgame 24h warning, Double Drops start), Backup & Storage (export/import JSON, archive/companion/image cache sizes, clear image memory cache), and About & Support (Privacy, Support, GPLv3 source, Third-Party Notices, MetricKit diagnostic export, version string, non-affiliation disclaimer).

### Error and offline states

- **HoYoLAB read gate (`HoYoLABReadGate`):** Transitions cleanly across `.open`, `.paused(.sessionExpired | .captchaRequired | .chroniclePrivate)` (stops background refreshes and shows action cards on Today and Account), and `.retryLater(.offline | .rateLimited | .maintenance)` with automatic backoff and manual Retry actions.
- **Corrupt or unreadable archive (`StationPublicStore`):** Moves corrupt `archive.json` aside into a bounded quarantine (`maxQuarantineBackups`) rather than crashing or overwriting user history, surfaces a warning row in Settings, and guides JSON backup restore.
- **Offline launch and asset recovery (`PublicLaunchCache`, `PublicArtRecovery`, `CatalogFeed`):** Launches cleanly offline from cached feeds and bundled JSON snapshots (`catalog.json`, `events-zzz-en-US.json`, `banners-fandom.json`, `codex-art-sources.json`, `Bundled/Enka/*.json`). Failed remote artwork shows monogram/silhouette placeholders and retries automatically when connectivity returns or on foreground resume.

## 3. Concrete pre-launch checklist

### Engineering

- [ ] Confirm intended App Store deployment targets in `scripts/generate-project.py` (`IPHONEOS_DEPLOYMENT_TARGET = 27.0`, `WATCHOS_DEPLOYMENT_TARGET = 26.0`) and `Packages/*/Package.swift`, then run `python3 scripts/generate-project.py --check`.
- [ ] Decide v1.0 scope for CloudKit sync: either confirm it stays deferred to v1.1 (no action needed beyond keeping entitlements clean) or wire `CloudKitAutoSyncCoordinator` into `PublicStation`, add iCloud entitlements, and add the Apple Account change confirmation sheet.
- [ ] Decide whether `SettingsBoard.privacyURL` and `SettingsBoard.supportURL` should stay on GitHub (`PRIVACY.md` / `issues`) or point to `https://kaushrajesh.com/ridu-station/privacy.html` and `support.html` to match App Store Connect metadata.
- [ ] Verify all Swift package test suites pass with `-Xswiftc -warnings-as-errors` (`StationCore`, `StationDesignKit`, `StationPublicUI`, `StationPublicWidgets`) and `RiduStationTests` + `RiduStationPerfUITests` pass on Xcode.
- [ ] Complete physical-device smoke pass on iPhone and paired Apple Watch: cold launch (cached and uncached), HoYoLAB sign-in and captcha verification, Enka UID lookup, Pulls UIGF import, Share Studio PNG export, Home/Lock Screen widgets, Live Activities, Background App Refresh, and Watch remote check-in.

### Design and assets

- [ ] Confirm final primary app icon in Release (`Apps/RiduStation/Assets.xcassets/AppIcon.appiconset/AppIcon.png` vs prepared light/dark Wake icon via `python3 scripts/prepare-icons.py <private-art-dir>`).
- [ ] Decide whether v1.0 ships Welcome with `Poster.jpg` + `Glass.png` or bundles an approved silent `FirstSignal.mp4` + matching `Poster.jpg` in `Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Welcome/` (verify Reduce Motion and Low Power Mode fallback).
- [ ] Capture final App Store screenshots from public showcase surfaces (Today, Agents with sanitized Drive Discs, Codex, Pulls, Endgame) verifying zero raw UIDs, preserved `Planet Kosmos` wordmarks, `Tektur 800` CRT hero cards, `SF Pro` UI typography, bare `chevron.up.chevron.down` menus, 3-detent Top Drawer, native Liquid Glass, and `???` boss spoilers.

### Apple Developer Portal and entitlements

- [ ] Verify App IDs and provisioning profiles for all four bundle IDs (`com.kaush.ridustation`, `.widgets`, `.watchkitapp`, `.watchkitapp.widgets`) with App Group `group.com.kaush.ridustation` enabled on every target.
- [ ] Confirm iCloud / CloudKit capability remains disabled on v1.0 Release entitlements (`Apps/RiduStation/RiduStation.entitlements`) unless CloudKit sync is wired and tested end-to-end.
- [ ] Confirm `CFBundleShortVersionString = 1.0.0` and increment `CFBundleVersion` (`CURRENT_PROJECT_VERSION`) as needed for TestFlight and App Store uploads.

### Icon, style, privacy, and release hygiene gates

Run every automated gate before archiving and again against the final Release `.xcarchive`:

```bash
python3 scripts/generate-project.py --check
python3 scripts/check-style.py
python3 scripts/check-docs.py
python3 scripts/check-privacy-manifests.py --verbose
python3 scripts/check-release-hygiene.py --source-only
python3 scripts/test_scripts.py
python3 scripts/check-release-hygiene.py --archive /path/to/RiduStation.xcarchive
plutil -lint \
  Apps/RiduStation/PrivacyInfo.xcprivacy \
  Apps/RiduStationWatch/PrivacyInfo.xcprivacy \
  Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy \
  Extensions/RiduStationWatchWidgets/PrivacyInfo.xcprivacy
```

### App Review and App Store Connect

- [ ] Update Section 2 of `docs/APP_STORE_LAUNCH_KIT.md` to remove the obsolete `applicationNameForUserAgent` Safari override paragraph before copying App Review Notes into App Store Connect.
- [ ] Confirm `https://kaushrajesh.com/ridu-station/`, `https://kaushrajesh.com/ridu-station/privacy.html`, and `https://kaushrajesh.com/ridu-station/support.html` are live over HTTPS and match `PRIVACY.md` and `docs/privacy.html`.
- [ ] Set **Sign-in required** to **No** in App Review Information and include Guest Mode + public Enka UID review steps.
- [ ] Complete App Privacy as **Data Not Collected** (matching all four `PrivacyInfo.xcprivacy` manifests).
- [ ] Complete Export Compliance (`ITSAppUsesNonExemptEncryption = false` already declared on all four targets) and Age Rating questionnaire (no gambling, no unrestricted web browser, no UGC).
- [ ] Verify the live `catalog-data` OTA branch (`catalog-v1.json`) parses cleanly with the v1.0 binary before submitting for review.
