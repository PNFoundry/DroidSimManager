# Contributing

**English** · [Русский](../ru/CONTRIBUTING.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

Search [Issues](https://github.com/PNFoundry/DroidSimManager/issues) before opening a bug, regression or feature request. Include steps, versions and a minimal synthetic example. For vulnerabilities use [private disclosure](SECURITY.md).

Build on Apple Silicon with a recent Swift toolchain. Run `scripts/test.sh` and `scripts/build.sh`. Engine changes also need `scripts/test.sh --integration` on a dedicated test Mac with the SDK installed. Keep CLI flags inside Engine, translate UI strings and cover negative cases. Do not select default ADB devices, install dependencies silently or upload user data. Describe observed results separately from mocks in your pull request. Contributions are under Apache-2.0.

Exclude private data, keys, APKs and third-party binaries. Update docs/en and docs/ru in the same pull request. Keep filenames and section order aligned. Run `python3 scripts/check-docs.py`.Keep the section markers above corresponding headings identical across languages.
