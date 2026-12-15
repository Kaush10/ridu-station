# Ridu Station privacy policy

Ridu Station is an unofficial Zenless Zone Zero companion for iPhone and Apple Watch. It has no Ridu Station account and no server of its own. The developer does not collect personal data through the app. The app, widgets, and complications have no ads, analytics, or tracking.

## Data on your device

Ridu Station saves your settings, selected game profile (Proxy), pull plans, and game records on your iPhone. Widgets read a snapshot from the app's shared container. iOS schedules local notifications and Live Activities if you turn them on.

If you install the Apple Watch app, your iPhone sends it your selected Proxy's name, game ID (UID), server region, Battery Charge, tasks, and deadlines through Apple's WatchConnectivity. HoYoLAB session cookies stay on your iPhone.

## Linking HoYoLAB

Linking HoYoLAB is optional. You sign in on HoYoLAB's own page in a temporary browser window. HoYoLAB, or the sign-in provider you choose, handles your password and verification. Ridu Station keeps the session cookies in the iPhone's device-only Keychain. Widgets, the Watch, and backups never receive them.

To remove the session, open Account and choose **Sign out of HoYoLAB**. Your saved game records stay available offline.

## Optional icon collection

Apple processes purchases and restores for the alternate app icons. Ridu Station uses StoreKit to verify access on your device. The purchase belongs to your Apple Account and is independent of your game profile. Ridu Station does not receive your payment details.

## Requests to other services

- With a linked profile, your iPhone sends your HoYoLAB session and the game identifiers needed for your records directly to HoYoLAB and HoYoverse. It also sends the requests you start for daily check-in and code redemption. iOS can refresh a linked Proxy in the background. You can turn off Background App Refresh in iOS Settings.
- If you import Signal Search history, Ridu Station sends the authorization link you provide to the game service to retrieve your history.
- Ridu Station sends the UID you select or look up to Enka.Network to load its public showcase.
- Even in guest mode, the app loads public catalogs, events, wiki entries, and artwork from the sources in the [third-party notices](THIRD_PARTY_NOTICES.md). These services receive ordinary request metadata such as your IP address.
- When you view HoYoWiki artwork, Ridu Station looks up public W-Engine entries at `sg-wiki-api-static.hoyolab.com` and downloads icons, portraits, or animations from `act-webstatic.hoyoverse.com` and `act-upload.hoyoverse.com`. These hosts receive ordinary request metadata such as your IP address. These requests omit your UID and HoYoLAB session. The app caches the artwork on your device.

The [privacy page](https://kaushrajesh.com/ridu-station/privacy.html) lists every host the app contacts.

## Backups and diagnostics

Exporting a backup writes a copy to the location you choose in Files, including iCloud Drive. Ridu Station also tries to keep a copy on your iPhone. Backups can contain your UID and game records. They exclude HoYoLAB sessions, passwords, and Signal Search authorization links.

Ridu Station writes fixed event labels to the system log for network, storage, sign-in, media, and background refresh failures. These labels omit cookies, request URLs, and raw UIDs.

On iPhone, the app keeps up to 16 MetricKit summaries of crashes, hangs, scroll hitches, and CPU use in its local cache. They contain counts and measurements, and the app never uploads them.

## Contact

Ask questions about Ridu Station or this policy in [GitHub Issues](https://github.com/Kaush10/ridu-station/issues). Issues are public, so leave out UIDs, account details, and authorization links. To report a security problem privately, follow [SECURITY.md](SECURITY.md).
