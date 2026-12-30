# PN: DroidSim Manager

[Русский](README.ru.md) · [Compatibility](docs/en/COMPATIBILITY.md) · [Documentation](docs/en/README.md) · [MCP](docs/en/MCP.md) · [Releases](https://github.com/PNFoundry/DroidSimManager/releases)

A native SwiftUI manager for testing standalone Android APKs on Apple Silicon Macs. Inspect a manifest before launching, run two builds with separate data, and compare what actually worked in a local journal. Android execution uses the experimental apksim tool from Google’s Android CLI.

**Beta 0.5.13 · build 26.** macOS may require explicit approval on first launch. Local builds use ad hoc signing and lack notarization. See [first launch](docs/en/FAQ.md) and [known limitations](docs/en/KNOWN_LIMITATIONS.md).

> Use trusted development APKs only. Android code runs in a host process without full VM isolation. Separate instances keep app data apart but do not provide a security boundary. [Security and privacy](docs/en/SECURITY.md)

[Install](#install) · [First APK](#apks-to-try-first) · [Compare builds](#try-a-comparison) · [Diagnostics](#session-tools) · [Build](#build-from-source) · [Feedback](#feedback)

## Install

Apple Silicon only. macOS 14 is the build target. Support across all macOS releases is unverified. For the tested runtime use Android CLI 1.1.17205650 and apksim 0.1.0-bazel. SDK Build Tools 36.1.0 provide aapt2. ADB is optional for the console.

1. Open [GitHub Releases](https://github.com/PNFoundry/DroidSimManager/releases). For this build, look for `PN-DroidSim-0.5.13-arm64.dmg` and the matching `.dmg.sha256` file. If only source code is available, [build locally](#build-from-source).
2. Save both files to Downloads. Verify them in Terminal using the commands below. Expect the DMG filename followed by `OK`. If verification fails, stop and check the download and version.
3. Mount the DMG, read **README.pdf**, and drag **PN DroidSim Manager** to **Applications**. Eject the image and open the installed copy.

```sh
cd "$HOME/Downloads"
shasum -a 256 -c PN-DroidSim-0.5.13-arm64.dmg.sha256
```

### If macOS cannot verify the developer

This beta is ad hoc signed and has no Apple notarization. Verify the source and DMG checksum before launch. Stop if macOS reports damage or malware. Keep Gatekeeper enabled.

1. Open PN DroidSim Manager from Applications. If Apple cannot verify the app, click **Done** in the first alert.
2. Open ** → System Settings → Privacy & Security** and scroll down to **Security**.
3. If you have verified and trust this build, click **Open Anyway** next to PN DroidSim Manager.
4. Click **Open Anyway** again in the confirmation dialog. If macOS requests a password, enter it in the system prompt.

If **Allow applications from** is set to **App Store** only, you can select **App Store and identified developers** to allow other sources. This Mac-wide setting does not by itself approve this beta.

If the button is missing or the app immediately exits, record the exact message and macOS version. On our MacBook Neo, the button appeared only after clicking Done. [Apple guidance](https://support.apple.com/en-us/102445) · [Diagnostics](docs/en/FAQ.md)

### Set up Android tools

1. Open **Dependencies → Find components**. Check the detected versions and paths. Android tools are installed separately.
2. Choose **System environment** to reuse your SDK. Choose **Create separate environment** for a dedicated SDK, runtime packages and Android app data. Both environments use the shared Android CLI launcher. Homebrew is optional if you already have the CLI.
3. Click **Install missing components**. Review the destination, downloads and SDK terms before confirming. If the launcher is missing, follow its setup guide first.
4. Check that **Android CLI** and **apksim** show versions, then return to **Applications**. Install **aapt2** for APK metadata and manifest decoding, and **ADB** for console commands.

## APKs to try first

For a single file, choose Open With → PN DroidSim Manager in Finder or drop the APK into **Applications** in Manager. Choose **Launch app**. If tools are missing, complete setup and confirm the launch. You can also add the file to the catalog or inspect it without running it.

For a catalog, download the APKs to a dedicated folder on your Mac. In **Applications**, click **Choose folder**, select that folder and click **Launch** on the game card.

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

## Session tools

Choose a device profile in **Applications**. Start with `phone`. Open **Launch options** on the APK card to change the instance, profile, launch mode or starting Activity. If maximizing the Phone window closes the app, try a fixed window or compare with `foldable`.

| Task | Where to look |
| --- | --- |
| Find an APK | **Applications** reads standalone `.apk` files at the top level of the selected folder. Refresh after copying. Split bundles, XAPK and APKS are outside the supported workflow. |
| Investigate a failure | Check the session’s **Diagnostics** and **Logcat**. Use **Launch history** to compare earlier attempts. Save the relevant lines before the log rolls over. |
| Watch resource use | The sidebar shows CPU and memory per running APK. One interval of 2, 5, 10 or 30 seconds applies to all sessions. |
| Transfer a file | Open **Storage** from the session, choose a folder and add or drop a file. Export saves a copy on your Mac. Android apps may require a picker or media index even when the file is present. |
| Send sample input | Focus a field in Android. Under **••• → One-time text input**, send `test_user`. The engine may log the text. Never send passwords or tokens. |
| Record a result | **Compatibility** separates launch reports, your observations and read-only MCP entries. Add an assessment to a manual run. Include the action you tried and the result. |

### ADB console

On the tested CLI and pack versions, open **ADB** in a running session. Select a command for help and click an example to insert it. Run one line at a time without the `adb shell` prefix.

```text
getprop ro.product.model
dumpsys battery
pm list packages -3
settings get system screen_brightness
```

Enter runs the command. ↑ and ↓ recall session commands and return to your draft. Successful commands clear the field. The console accepts only the four command families above. Available services and keys depend on apksim.

### Optional MCP automation

Open **MCP** and copy the installed helper path. Register it as a stdio server in your client using the [MCP guide](docs/en/MCP.md). Compare the pairing codes, select only trusted test APKs and grant only the actions you need. Start with `apps_list`. Grant control for a launch, then stop the instance and revoke access. Screenshots, UI text and logs can contain personal data and may reach the agent provider.

## Cleanup and removal

Open **Dependencies → Maintenance → Manage data → Overview**. Expand an instance and inspect large files in Finder. Follow a folder link to Storage to delete individual files. Selecting an instance under Cleanup moves the entire instance to Trash, including downloads, accounts and game saves.

Before uninstalling, stop sessions and disconnect MCP. Choose **Manage data → Uninstall Manager**. Review packages from both environments. Switch to system tools before removing the entire manager environment. Package removal creates a backup. Move backups to Trash separately to reclaim storage. Selecting the entire private environment includes all its contents. Once finished, quit Manager and move it from Applications to Trash. Homebrew and the shared CLI stay installed.

If you moved the environment in Finder, restore the original folder or switch to system tools. When Manager offers **Restore and switch**, it changes the saved folder’s permissions from `0755` to `0700` after confirmation. It does not restore deleted files.

## Build from source

Use Swift 6.4.2 (tested locally) with Swift Testing on an Apple Silicon Mac. Swift 6.1.2 fails to type-check several SwiftUI views. The isolated suite and app build require no Android SDK.

```sh
git clone https://github.com/PNFoundry/DroidSimManager.git
cd DroidSimManager
scripts/test.sh
scripts/build.sh
open "dist/PN DroidSim Manager 0.5.13.app"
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

Include your Mac chip, macOS version, Manager build, CLI and apksim versions, profile, steps, expected result and actual result. Attach a redacted screenshot and a short diagnostic excerpt. Email replies may come from a different address.

Report reproducible manager bugs and regressions. Record individual APK limitations in Compatibility. Redact personal data from screenshots and logs. For vulnerabilities use [private disclosure](docs/en/SECURITY.md).

[FAQ](docs/en/FAQ.md) · [Architecture](docs/en/ARCHITECTURE.md) · [Roadmap](docs/en/ROADMAP.md) · [Changes](docs/en/CHANGELOG.md) · [Contributing](docs/en/CONTRIBUTING.md)

Independent project with no affiliation with Google. Android is a trademark of Google LLC. Original code is licensed under [Apache-2.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md).

---

**PN FOUNDRY**<br>
Built by curiosity.<br>
Powered by imagination.

*Made by PN.*
