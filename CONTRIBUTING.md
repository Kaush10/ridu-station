# Contributing

One person maintains Ridu Station. A clear report helps more than anything else.

## Issues

- **Bugs.** Use the [bug report form](https://github.com/Kaush10/ridu-station/issues/new?template=bug_report.yml).
- **Ideas.** Use the [feature request form](https://github.com/Kaush10/ridu-station/issues/new?template=feature_request.yml). Describe what you're trying to do in the game, not only the feature you picture.
- **Code audits.** Findings about correctness, privacy or network behavior are welcome as issues.
- **Security problems.** Report them privately, as [SECURITY.md](SECURITY.md) explains.

Issues are public. Leave UIDs, account details, cookies, backups and Signal Search links out of text and screenshots.

## Pull requests

Open an issue before you write code. Ridu Station is GPLv3 and distributed through the Apple App Store, so outside pull requests need copyright assignment to the maintainer. The issue is where you agree on both the change and the assignment.

Before you open the pull request:

- Run the checks in the [README](README.md#build-and-test). `scripts/check-style.py` enforces the design tokens and rendering rules, and each failure message explains its fix.
- Change `scripts/generate-project.py` and rerun it instead of editing the Xcode project.
- Don't add game artwork, or screenshots that show it. Graphics in `docs/assets` are original drawings.
