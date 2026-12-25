# Contributing to InchBar

For a bug report, include your macOS version, Mac model, steps to reproduce, expected result and what you observed. For display issues, include the connection type and whether DDC/CI is enabled. Please remove usernames, local paths, account data and tokens from screenshots and logs.

1. Fork the repository and create a branch for one change.
2. Follow the surrounding Swift or C style. Add a regression test where practical. Use synthetic data and temporary preferences for tests.
3. Run `bash check.sh` and `bash build.sh`. Run `bash shot-check.sh` for image processing changes. For quota changes, exercise builds with and without CodexBarCLI.
4. Open a pull request describing the change, tests run and hardware or permissions needed for manual verification. Include redacted screenshots for visible changes.

Keep third-party provenance and license files intact. Report security issues through [SECURITY.md](SECURITY.md).
