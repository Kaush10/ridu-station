# Ridu Station privacy policy

Last updated December 22, 2026.

Ridu Station is a free, open-source, unofficial fan-made companion for *Zenless Zone Zero* on iPhone and Apple Watch. It is not affiliated with, endorsed by, or sponsored by HoYoverse or COGNOSPHERE PTE. LTD.

Ridu Station has no Ridu Station account, no in-app purchases in v1.0, and no developer-operated backend or telemetry server. The developer collects no personal data through the app. The app, widgets, Live Activities, and Apple Watch complications contain no ads, analytics, or third-party tracking SDKs.

## Data on your device

Your iPhone stores your settings, selected game profile (Proxy), pull plans, game records, and widget presets locally. Widgets and Live Activities read a snapshot from an App Group container (`group.com.kaush.ridustation`) that only Ridu Station and its extensions can open. The app reads timestamps on its own files solely to manage local cache freshness and eviction. iOS schedules local notifications and Live Activities only if you turn them on.

**Widget photos.** If you pick a photo in Widget Studio, the system photo picker grants access only to that chosen photo and nothing else in your library. Ridu Station saves a resized copy on your iPhone for the widget to draw. It never uploads the photo or sends it to your Watch. Deleting the preset deletes the copy.

**Apple Watch.** If you install the Watch app, your iPhone sends it a snapshot through Apple's WatchConnectivity. The snapshot holds your Proxy's name, game ID (UID), server region, Battery Charge, daily and weekly progress, endgame results, and deadlines. It can include a small picture of the agent on your widget. When you trigger a check-in from the Watch, the iPhone sends the request directly to HoYoLAB.

## Linking HoYoLAB (optional)

Linking HoYoLAB is completely optional. Without signing in, you can browse Events, copy redemption codes, search the Codex, plan pulls, import UIGF v4 pull history files, and look up public showcases by UID.

If you choose to link HoYoLAB, you sign in directly on HoYoLAB's own web page inside an ephemeral (non-persistent) browser window. HoYoLAB—or the third-party identity provider you select on HoYoLAB's page—handles your password and verification. Ridu Station stores the resulting session cookies exclusively in your iPhone's local Keychain, marked for this device only. Session cookies never sync through iCloud Keychain, never pass through any developer server, and never reach widgets, the Apple Watch, CloudKit backups, or exported JSON backups.

To remove your session at any time, open **Account** and choose **Sign out of HoYoLAB**. Your locally saved game records remain available offline unless you delete them.

## Requests to other services

Your iPhone communicates directly with each external service below. Each host receives your IP address and the request data described here:

- **HoYoLAB and HoYoverse (only when linked).** With a linked profile, your iPhone sends your session cookies and the game identifiers needed for your records directly to HoYoLAB/HoYoverse. It also sends daily check-ins and code redemptions that you initiate. iOS may refresh a linked Proxy in the background; you can disable Background App Refresh in iOS Settings at any time.
- **Signal Search history.** If you import pulls from a Signal Search URL, Ridu Station sends that link's authorization key directly to HoYoverse's gacha log endpoint to fetch your history. A UIGF v4 JSON file is parsed locally on your iPhone and never uploaded.
- **Enka.Network (public UID lookup).** When you look up or select a showcase UID, Ridu Station sends that public UID to `enka.network` to retrieve the player's public showcase profile and artwork paths.
- **Live remote catalog and artwork streaming.** Ridu Station bundles no HoYoverse copyrighted game artwork. Official game icons, portraits, banners, and W-Engine animations stream directly on-device from public endpoints (`enka.network`, `zenless-zone-zero.fandom.com`, `static.wikia.nocookie.net`, `sg-wiki-api-static.hoyolab.com`, `act-webstatic.hoyoverse.com`, `act-upload.hoyoverse.com`, `bbs-api-os.hoyolab.com`, `upload-os-bbs.hoyolab.com`, and `fastcdn.hoyoverse.com`), and live catalogs, event schedules, and stat tables refresh from `raw.githubusercontent.com` and `starrailassistant.top` (also credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)). These public requests occur in guest mode as well, omit your UID and HoYoLAB session cookies, and cache downloaded artwork locally on your device.

The [privacy page](https://kaushrajesh.com/ridu-station/privacy.html#hosts) lists every host contacted by the app.

## Backups and optional iCloud private database sync

- **Manual JSON backups.** Exporting a backup writes a JSON file to the location you choose in Files (which can be local storage or iCloud Drive). Ridu Station also keeps a local copy on your iPhone. Backups can contain your UID, pull plans, and game records, and always exclude HoYoLAB session cookies, passwords, and Signal Search authorization links.
- **Optional iCloud private database sync (CloudKit).** Ridu Station's source code includes an optional backup adapter for your personal Apple Account's private CloudKit database. In builds without the iCloud entitlement, CloudKit code never runs and no data is synced to iCloud by the app. In signed builds where iCloud private database sync is enabled, backups are written solely to your private CloudKit database under Apple's iCloud privacy terms, remain inaccessible to the developer, and exclude HoYoLAB session cookies, passwords, and Signal Search authorization links.
- **System device backups.** If you back up your iPhone with iCloud Backup or a computer, Apple's backup can include the app's local saved data (excluding device-only Keychain session cookies).

## Diagnostics

Ridu Station writes fixed, non-identifying event labels to Apple's on-device unified system log for network, storage, sign-in, media, and background refresh failures. These labels omit cookies, request URLs, and raw UIDs.

On iPhone, Apple's MetricKit delivers local summaries of crashes, hangs, scroll hitches, and CPU use. Ridu Station keeps at most the latest 16 summaries in its local cache and never uploads them automatically. You may optionally share them yourself via **Export diagnostics** in Settings.

## Data deletion

You are in full control of your data:

- Sign out of HoYoLAB in **Account** to immediately delete stored Keychain session cookies.
- Clear cached artwork or delete widget presets in **Settings**.
- Delete Ridu Station from your iPhone (and Apple Watch, if installed) to erase all locally stored game records, preferences, caches, and Keychain credentials.

## Non-affiliation and contact

Ridu Station is an unofficial fan project and is not affiliated with, endorsed by, or sponsored by HoYoverse or COGNOSPHERE PTE. LTD. *Zenless Zone Zero* and *HoYoLAB* are trademarks or registered trademarks of COGNOSPHERE PTE. LTD. / HoYoverse.

Ask questions about Ridu Station or this policy in [GitHub Issues](https://github.com/Kaush10/ridu-station/issues). Issues are public, so leave out UIDs, account details, and authorization links. To report a security issue privately, follow [SECURITY.md](SECURITY.md).
