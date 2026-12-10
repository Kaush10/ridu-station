# Contributing to Ridu Station

Thanks for your interest. Ridu Station is a solo-maintained project, and the most useful contributions are clear reports.

## Issues

- **Bugs.** Use the [bug report form](https://github.com/Kaush10/ridu-station/issues/new?template=bug_report.yml). Include the app version, device, and steps to reproduce.
- **Ideas.** Use the [feature request form](https://github.com/Kaush10/ridu-station/issues/new?template=feature_request.yml). Describe what you're trying to do in the game, not only the feature you picture.
- **Code audits.** Findings about correctness, privacy, or network behavior are welcome as issues.
- **Security problems.** Report them privately, as [SECURITY.md](SECURITY.md) explains.

Issues are public. Leave UIDs, account details, cookies, backups, and Signal Search links out of text and screenshots.

## Pull requests

Ridu Station is licensed under GPLv3 and distributed through the Apple App Store. To keep App Store distribution possible, external pull requests need copyright assignment to the maintainer. Open an issue to discuss the change and the assignment before you write code.

Before you open a pull request, run the checks in the [README](README.md#testing). `scripts/check-style.py` enforces the design tokens and rendering rules. Each failure message explains its fix. `scripts/generate-project.py` owns the Xcode project, so change the generator and rerun it instead of editing the project file.
