# Security

Ridu Station handles a HoYoLAB session, so a security bug can expose someone's game account. Reports are welcome and taken seriously.

## Reporting a vulnerability

Report it privately through [GitHub's private vulnerability reporting](https://github.com/Kaush10/ridu-station/security/advisories/new). Don't open a public issue.

Include the app version, your iOS or watchOS version, and the steps to reproduce. Don't send real session cookies, passwords, or Signal Search authorization links. Use your own test account, or describe where the secret leaks.

The maintainer aims to reply within a week. Fixes ship in the next App Store update, and the advisory credits you unless you prefer otherwise.

## Supported versions

Only the latest App Store release and the `main` branch get security fixes.

## How Ridu Station protects your data

- **No server.** Ridu Station has no backend. The iPhone talks directly to HoYoLAB, HoYoverse, Enka.Network, and the public sources in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Session in the Keychain.** HoYoLAB session cookies live only in the iPhone's device-only Keychain. They never go to widgets, the shared app container, the Apple Watch, backups, or logs.
- **Sign-in on HoYoLAB's page.** You enter your password on HoYoLAB's own sign-in page. Ridu Station never sees or stores it.
- **Redacted logs.** System log entries are fixed labels without cookies, request URLs, or raw UIDs.
- **Clean backups.** Exported backups exclude sessions, passwords, and Signal Search authorization links.

## In scope

- A HoYoLAB session, password, or Signal Search authorization link leaving the Keychain or the iPhone, or reaching a log, backup, widget snapshot, or the Watch.
- A request that sends account data to a host other than the one the [privacy page](https://kaushrajesh.com/ridu-station/privacy.html) lists for it.
- Local storage that another app, or a backup restored on another device, could read in a way that exposes account access.
- Malformed data from a public feed or showcase that crashes the app or corrupts saved records.

## Out of scope

- Vulnerabilities in HoYoLAB, HoYoverse, Enka.Network, or other third-party services. Report those to their owners.
- Attacks that need an unlocked, jailbroken, or already compromised device.
