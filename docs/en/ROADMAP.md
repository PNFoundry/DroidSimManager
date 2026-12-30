# Roadmap

**English** · [Русский](../ru/ROADMAP.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

<!-- section: before-public-beta -->
## Before public beta

- Reproduce independent first-launch failures on Apple Silicon. Verify signing, updates and rollback.
- Test both themes, centered empty screens, multiple expanded journal entries and Finder layout on different Macs.
- Check the installed MCP helper after an upgrade.
- Validate engine capabilities before enabling new tool versions.

<!-- section: after-beta -->
## After public beta

- Keep quick restart and add a separate action to edit the last launch settings. Canceling should leave the running session intact.

<!-- section: research -->
## Research

No committed dates.

- Compare [aglose/apksim](https://github.com/aglose/apksim) with the Google CLI runtime using synthetic fixtures.
- Study the [Megler community reports](https://megler-reports.github.io/) as a reference for opt-in, redacted compatibility reports.
- Investigate an owner-only login pause that suspends agent control, screenshots, logs and UI inspection until explicit handback.
