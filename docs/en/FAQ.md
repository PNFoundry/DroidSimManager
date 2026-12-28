# FAQ

**English** · [Русский](../ru/FAQ.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

<!-- section: if-macos-cannot-verify-the-developer -->
## If macOS cannot verify the developer

This beta is ad hoc signed and has no Apple notarization. Verify the source and DMG checksum before launch. Stop if macOS reports damage or malware. Keep Gatekeeper enabled.

1. Open ** → System Settings → Privacy & Security** and scroll down to **Security**.
2. If **Allow applications from** is set to **App Store** only, you can select **App Store and identified developers** to allow other sources. This Mac-wide setting does not by itself approve this beta.
3. Try opening **PN DroidSim Manager** from Applications again. Return to **Security**.
4. If **Open Anyway** appears specifically for PN DroidSim Manager and you trust this build, click it and confirm.

If the button is missing or the app immediately exits, record the exact message and macOS version. The cause of the two reported failures remains unknown. [Apple guidance](https://support.apple.com/en-us/102445)

If there was no developer warning, skip the security setting changes. Check for Apple silicon and macOS 14 or later. These commands inspect the installed copy without changing settings.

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
