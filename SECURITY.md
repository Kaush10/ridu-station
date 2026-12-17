# Security

Ridu Station holds a HoYoLAB session, so a security bug could expose someone's game account. Reports are welcome.

## Report a vulnerability

Report it through [GitHub's private vulnerability reporting](https://github.com/Kaush10/ridu-station/security/advisories/new), not a public issue.

Include the app version, your iOS or watchOS version, and the steps to reproduce. Don't send real session cookies, passwords or Signal Search authorization links. Use a test account, or describe where the secret leaks.

The maintainer aims to reply within a week. Fixes ship in the next App Store update, and the advisory credits you unless you'd rather it didn't.

## Supported versions

The latest App Store release and the `main` branch get security fixes.

## How your data is protected

- **No server.** The iPhone talks directly to HoYoLAB, HoYoverse, Enka.Network and the public sources in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Session in the Keychain.** HoYoLAB session cookies live only in the iPhone's Keychain, marked for that device only. They never reach widgets, the shared app container, the Apple Watch, exported backups or logs.
- **Sign-in on HoYoLAB's page.** Ridu Station never sees or stores your password.
- **Check-in from the Watch.** The Watch asks the iPhone to check in. It never holds the session.
- **Photos stay put.** A photo chosen for a widget is saved in the shared app container. The app never uploads it or sends it to the Watch.
- **Fixed log labels.** System log entries omit cookies, request URLs and raw UIDs.
- **Clean backups.** Exported backups exclude sessions, passwords and Signal Search authorization links.

## In scope

- A HoYoLAB session, password or Signal Search authorization link that leaves the Keychain or the iPhone, or reaches a log, exported backup, widget snapshot or the Watch. Requests that need one to reach HoYoLAB or HoYoverse are expected.
- A request that sends account data to a host the [privacy page](https://kaushrajesh.com/ridu-station/privacy.html#hosts) doesn't list for it.
- A widget photo that leaves the iPhone.
- Local storage that another app, or a backup restored on another device, could use to reach an account.
- Malformed data from a public feed or showcase that crashes the app or corrupts saved records.

## Out of scope

- Vulnerabilities in HoYoLAB, HoYoverse, Enka.Network or other services. Report those to their owners.
- Attacks that need an unlocked, jailbroken or already compromised device.
