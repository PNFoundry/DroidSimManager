# PN: DroidSim Manager

[Русский](README.ru.md) · [Compatibility](docs/en/COMPATIBILITY.md) · [Documentation](docs/en/README.md) · [MCP](docs/en/MCP.md) · [Releases](https://github.com/PNFoundry/DroidSimManager/releases)

A native SwiftUI manager for testing standalone Android APKs on Apple Silicon Macs. Inspect a manifest before launching, run two builds with separate data, and compare what actually worked in a local journal. Android execution uses the experimental apksim tool from Google’s Android CLI.

**Pre-release · 0.5.9.** Two testers have reported that the manager did not open. The cause is under investigation. Local builds use ad hoc signing and lack notarization. See [first launch](docs/en/FAQ.md) and [known limitations](docs/en/KNOWN_LIMITATIONS.md).

> Use trusted development APKs only. Android code runs in a host process without full VM isolation. Separate instances keep app data apart but do not provide a security boundary. [Security and privacy](docs/en/SECURITY.md)

## APKs to try first

After [installation](#install), download the APKs to a dedicated folder on your Mac. In **Applications**, click **Choose folder**, select that folder and click **Launch** on the game card.

1. **[Shattered Pixel Dungeon on F-Droid](https://f-droid.org/en/packages/com.shatteredpixel.shatteredpixeldungeon/)** — start here. Choose **Download APK** under the version you want. Start a new game, take a few turns and check the sound. Gameplay was smooth with working audio on our MacBook Neo.
2. **[Telegram for Android](https://telegram.org/android)** — try this for an example of partial compatibility. Reaching the sign-in screen is enough for a first check. Use a separate test account if you go further. In our tests we could sign in and browse channels, but video, audio and stories did not play, and opening a profile could crash the app.

Results vary by APK and engine version. Both apps are separate downloads.

## Try a comparison

1. Open **APK Inspector** and select an APK to inspect its package, permissions, activities, files, native libraries and signing information. Static inspection does not run the APK.
2. In **Applications**, choose a folder with two builds of the same package. Open launch options and create a different named instance for each. The main instance shares data and may replace the installed build.
3. Launch both. In **Storage**, check which files each instance can see. Transfers are manual. Resetting an instance erases its data.
4. Stop the apps. In **Compatibility**, expand launch settings, compare the selected and observed Activity, and add notes. A ready window alone does not establish that the app works.

![Launch history and functional notes using a synthetic package](docs/images/screenshots/compatibility.png)

<details><summary>Recording an observation · synthetic example in Russian</summary>

![Launch settings and status editor](docs/images/screenshots/observation.png)
</details>

## Install

Apple Silicon only. macOS 14 is the build target. Support across all macOS releases is unverified. For the tested runtime use Android CLI 1.1.17205650 and apksim 0.1.0-bazel. SDK Build Tools 36.1.0 provide aapt2. ADB is optional for the console.

If a DMG is available in Releases, verify the published checksum, mount it and drag the app into Applications. Read README.rtf before opening the installed copy. Otherwise build from source below.

### If macOS cannot verify the developer

This beta is ad hoc signed and has no Apple notarization. Verify the source and DMG checksum before launch. Stop if macOS reports damage or malware. Keep Gatekeeper enabled.

1. Open ** → System Settings → Privacy & Security** and scroll down to **Security**.
2. If **Allow applications from** is set to **App Store** only, you can select **App Store and identified developers** to allow other sources. This Mac-wide setting does not by itself approve this beta.
3. Try opening **PN DroidSim Manager** from Applications again. Return to **Security**.
4. If **Open Anyway** appears specifically for PN DroidSim Manager and you trust this build, click it and confirm.

If the button is missing or the app immediately exits, record the exact message and macOS version. The cause of the two reported failures remains unknown. [Apple guidance](https://support.apple.com/en-us/102445) · [Diagnostics](docs/en/FAQ.md)

### Set up Android tools

1. In **Dependencies → Find components**, review detected paths. Choose a separate environment if desired. Review each installation prompt and the SDK terms. Google tools are installed separately.
2. Select a trusted APK folder. Start with a simple app. For automation see [MCP setup](docs/en/MCP.md). Access is off by default. Grant only the test builds and capabilities needed.

## Build from source

Use Swift 6.4.2 (tested locally) with Swift Testing on an Apple Silicon Mac. Swift 6.1.2 fails to type-check several SwiftUI views. The isolated suite and app build require no Android SDK.

```sh
git clone https://github.com/PNFoundry/DroidSimManager.git
cd DroidSimManager
scripts/test.sh
scripts/build.sh
open "dist/PN DroidSim Manager 0.5.9.app"
```

For a disk image, install the pinned Python dependencies into the build directory and run the packaging script. Eject a mounted image of the same version first.

```sh
python3 -m pip install --target .build/dmgtools --only-binary=:all: -r scripts/dmg-requirements.txt
scripts/build.sh --dmg
scripts/check-release.sh
```

Optional integration tests launch synthetic apps and require a graphical session, Android CLI and pack, JDK, SDK platform 36 and Build Tools 36.1.0. Set JAVA_HOME and ANDROID_HOME as needed. Run `scripts/test.sh --integration` on a test Mac.

## Feedback

[Manager issues and feature requests](https://github.com/PNFoundry/DroidSimManager/issues) · [Telegram](https://t.me/pnfoundry/2) · [Email](mailto:support@pnfoundry.com)

Report reproducible manager bugs and regressions. Record individual APK limitations in Compatibility. Redact personal data from screenshots and logs. For vulnerabilities use [private disclosure](docs/en/SECURITY.md).

[FAQ](docs/en/FAQ.md) · [Architecture](docs/en/ARCHITECTURE.md) · [Roadmap](docs/en/ROADMAP.md) · [Changes](docs/en/CHANGELOG.md) · [Contributing](docs/en/CONTRIBUTING.md)

Independent project with no affiliation with Google. Android is a trademark of Google LLC. Original code is licensed under [Apache-2.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md).
