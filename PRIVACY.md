# Ridu Station privacy policy

Last updated December 16, 2026.

Ridu Station is an unofficial Zenless Zone Zero companion for iPhone and Apple Watch. It has no Ridu Station account and no server of its own. The developer collects no personal data through the app. The app, widgets and complications have no ads, analytics or tracking.

## Data on your device

Your iPhone stores your settings, selected game profile (Proxy), pull plans, game records and widget presets. Widgets and Live Activities read a snapshot from a container that only Ridu Station and its extensions can open. iOS schedules local notifications and Live Activities if you turn them on.

**Widget photos.** If you pick a photo in Widget Studio, the system photo picker gives the app that photo and nothing else from your library. Ridu Station saves a resized copy on your iPhone for the widget to draw. It never uploads the photo or sends it to your Watch. Deleting the preset deletes the copy.

**Apple Watch.** If you install the Watch app, your iPhone sends it a snapshot through Apple's WatchConnectivity. The snapshot holds your Proxy's name, game ID (UID), server region, Battery Charge, daily and weekly progress, endgame results and deadlines. It also says whether you own the Watch finishes, and can include a small picture of the agent on your widget. When you check in from the Watch, the iPhone sends the request.

## Linking HoYoLAB

Linking HoYoLAB is optional. You sign in on HoYoLAB's own page in a temporary browser window. HoYoLAB, or the sign-in provider you choose, handles your password and verification. Ridu Station keeps the session cookies in the iPhone's Keychain, marked for this device only. They don't sync through iCloud Keychain, and they never reach widgets, the Watch or exported backups.

To remove the session, open Account and choose **Sign out of HoYoLAB**. Your saved game records stay available offline.

## Purchases

Apple processes purchases and restores for the optional finishes. Ridu Station uses StoreKit on your device to check what you own, and saves that list on your iPhone so widgets can use it. Purchases belong to your Apple Account, not your game profile. Ridu Station never receives your payment details.

## Requests to other services

Each service receives your IP address along with the request.

- **HoYoLAB and HoYoverse.** With a linked profile, your iPhone sends your session and the game identifiers needed for your records directly to them. It also sends the check-ins and code redemptions you start. iOS can refresh a linked Proxy in the background. You can turn off Background App Refresh in iOS Settings.
- **Signal Search history.** If you import from a link, Ridu Station sends that link's authorization key to the game service to get your history. A UIGF file is read on your iPhone and never uploaded.
- **Enka.Network.** Ridu Station sends the UID you select or look up, to load its public showcase.
- **Public sources.** Catalogs, events, wiki entries and artwork load from the sources in the [third-party notices](THIRD_PARTY_NOTICES.md), even in guest mode. These requests omit your UID and HoYoLAB session. The app caches artwork on your device.

The [privacy page](https://kaushrajesh.com/ridu-station/privacy.html#hosts) lists the hosts.

## Backups and iCloud

Exporting a backup writes a JSON file to the location you choose in Files, which can be iCloud Drive. Ridu Station also tries to keep a copy on your iPhone. Backups can contain your UID and game records. They exclude HoYoLAB sessions, passwords and Signal Search authorization links.

Ridu Station does not sync to iCloud by itself. The source code includes an optional backup to your private iCloud database through CloudKit, but the app isn't signed for iCloud and never runs that code.

If you back up your whole iPhone with iCloud or a computer, Apple's backup can include the app's saved data.

## Diagnostics

Ridu Station writes fixed event labels to the system log for network, storage, sign-in, media and background refresh failures. These labels omit cookies, request URLs and raw UIDs.

The app keeps up to 16 MetricKit summaries of crashes, hangs, scroll hitches and CPU use in its local cache. They contain counts and measurements. The app never uploads them. You can share them yourself with **Export diagnostics** in Settings.

## Contact

Ask questions about Ridu Station or this policy in [GitHub Issues](https://github.com/Kaush10/ridu-station/issues). Issues are public, so leave out UIDs, account details and authorization links. To report a security problem privately, follow [SECURITY.md](SECURITY.md).
