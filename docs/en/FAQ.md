# FAQ

**English** · [Русский](../ru/FAQ.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

<!-- section: if-macos-cannot-verify-the-developer -->
## If macOS cannot verify the developer

This beta is ad hoc signed and has no Apple notarization. Verify the source and DMG checksum before launch. Stop if macOS reports damage or malware. Keep Gatekeeper enabled.

![Initial warning](../images/install/first.jpg)

1. Open PN DroidSim Manager from Applications. If Apple cannot verify the app, click **Done** in the first alert.
2. Open ** → System Settings → Privacy & Security** and scroll down to **Security**.
3. If you have verified and trust this build, click **Open Anyway** next to PN DroidSim Manager.
4. Click **Open Anyway** again in the confirmation dialog. If macOS requests a password, enter it in the system prompt.

![Open Anyway](../images/install/confirm.jpg)

If **Allow applications from** is set to **App Store** only, you can select **App Store and identified developers** to allow other sources. This Mac-wide setting does not by itself approve this beta.

If the button is missing or the app immediately exits, record the exact message and macOS version. On our MacBook Neo, the button appeared only after clicking Done. [Apple guidance](https://support.apple.com/en-us/102445)

If there was no developer warning, skip the security setting changes. Check for Apple silicon and macOS 14 or later. These commands inspect the installed copy without changing settings.

If Finder only offers OK, dismiss it and check Privacy & Security. Open Anyway has not been confirmed for this message.

![Finder](../images/install/finder.png)

```sh
sw_vers
uname -m
codesign --verify --deep --strict --verbose=2 "/Applications/PN DroidSim Manager.app"
spctl --assess --type execute --verbose=4 "/Applications/PN DroidSim Manager.app"
```

A policy rejection alone cannot identify the cause of an individual launch failure. Redact paths before sending output.

<!-- section: why-does-an-apk-fail -->
## Why does an APK fail?

Try a standalone APK with a launcher Activity. Split packages, native libraries and missing Android services can block startup. See [compatibility](COMPATIBILITY.md). For Phone fullscreen crashes try a fixed window or Foldable.

<!-- section: can-i-clear-history-safely -->
## Can I clear history safely?

Clearing launch reports preserves observations and instance data. A reset erases the entire selected instance.

<!-- section: does-the-agent-see-everything -->
## Does the agent see everything?

MCP starts disabled. Only approve synthetic tests. Control can expose screens and text. Log access needs a separate grant. [MCP](MCP.md)

<!-- section: reclaim-space -->
## How do I reclaim disk space?

Open **Dependencies → Maintenance → Manage data → Overview**. Expand an instance and inspect large files in Finder. Follow a folder link to Storage to delete individual files. Selecting an instance under Cleanup moves the entire instance to Trash, including downloads, accounts and game saves.

Before uninstalling, stop sessions and disconnect MCP. Choose **Manage data → Uninstall Manager**. Review packages from both environments. Switch to system tools before removing the entire manager environment. Package removal creates a backup. Move backups to Trash separately to reclaim storage. Selecting the entire private environment includes all its contents. Once finished, quit Manager and move it from Applications to Trash. Homebrew and the shared CLI stay installed.

Estimates depend on compression and shared APFS blocks. The catalog rebuilds its cache on the next scan. Saved history can recreate MCP records. Clearing preferences preserves installation receipts.

<!-- section: recover-environment -->
## Why can’t I switch to the manager environment?

Stop active sessions, revoke MCP access and wait for file operations and inspection to finish. Open **Dependencies → Find components**. If the original folder was moved to Trash, restore it first. If the CLI recreated it with mode `0755`, review the path in **Restore and switch**. Confirmation changes the folder to `0700` without changing files inside. A replaced folder or mismatched installation record can still block removal. Keep backups until you have checked your data.

<!-- section: session-files -->
## Why is a copied file missing in Android?

Open **Storage** from the running session and verify the instance and destination folder. A file copied to Download may be visible to a built-in file browser even when an Android system picker is unavailable. Files downloaded inside an APK stay in its instance. Export a copy before resetting it.

<!-- section: adb-command -->
## Why did the ADB console reject my command?

Try `getprop ro.droidsim` without the `adb shell` prefix. A response of `1` identifies the simulator endpoint. The console sends individual commands to the session. Pipes and chained commands are blocked. A timeout only means that a response did not arrive in time.
