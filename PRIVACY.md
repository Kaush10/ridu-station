# Ridu Station privacy policy

Ridu Station is an unofficial iOS companion for Zenless Zone Zero. It has no Ridu Station account, analytics SDK, or advertising tracker.

## Data on your device

Ridu Station saves your selected Proxy, settings, and game records on your device. The associated widgets read a snapshot from the app's shared container. iOS schedules local notifications and Live Activities if you enable them.

If you install Ridu Station on a paired Apple Watch, your iPhone sends it your selected Proxy's name, battery, tasks, and deadlines through Apple's WatchConnectivity. HoYoLAB session cookies stay on your iPhone.

When you link HoYoLAB, you sign in on HoYoLAB's website. Ridu Station keeps the session cookies in the device Keychain. HoYoLAB handles your password and any verification prompts. Sign out in Account to remove the session from Ridu Station. Your saved game records remain available offline.

## Requests to other services

- Ridu Station sends your HoYoLAB session and the game identifiers needed to fetch your records directly to HoYoLAB. It also sends the requests you initiate for daily check-in and code redemption. iOS can run a background refresh for a linked Proxy. You can disable Background App Refresh in Settings.
- If you import Signal Search history, Ridu Station sends the authorization link you provide to the game service to retrieve your history.
- Ridu Station sends the UID you select or look up to Enka.Network to fetch the public showcase. It also fetches public reference data and artwork from the sources listed in the third-party notices. Those services receive ordinary request metadata such as your IP address. [Third-party notices](THIRD_PARTY_NOTICES.md)

## Backups and diagnostics

Exporting a backup writes a copy to the location you choose in Files. Ridu Station also tries to retain a copy on your device. Backups can contain your UID and game records. They exclude HoYoLAB sessions, passwords, and Signal Search authorization links.

Ridu Station uses the system log for network, storage, sign-in, media, and background refresh failures. The diagnostic messages omit cookies, authorization links, and raw UIDs.

The iPhone app keeps up to 16 MetricKit summaries of crashes, hangs, scroll hitches, and CPU use. These summaries contain counts and measurements and stay in the app's local cache.

## Contact

Use GitHub Issues for questions about Ridu Station or this policy. Keep account identifiers and session information out of public issues. [Ridu Station issues](https://github.com/Kaush10/ridu-station/issues)
