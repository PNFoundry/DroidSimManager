# Compatibility

**English** · [Русский](../ru/COMPATIBILITY.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

|Environment|Evidence|
|---|---|
|Apple M4, arm64, macOS 27.2.1|Local build and launch|
|Neo, macOS 26.6.2 arm64|Owner tested 0.5.2, multiple windows and game audio. Phone fullscreen could crash. Retest on the latest build|
|Other macOS 14–26 on Apple Silicon|Deployment target only, untested|
|Intel Mac, Linux|No client build|
|Command Line Tools 27.2, Swift 6.4.2|SwiftPM and Swift Testing with local plugin path|
|Android CLI 1.1.17205650, droidsim 0.1.0-bazel API 37|Real counter tests|
|SDK 36, Build Tools 36.1.0, ADB 36.0.2|Fixture generation, metadata, scoped ADB|
|Standalone Java APK min API 26|Pass on phone and phone-small|
|foldable|Counter concurrently with phone-small. Three display widths verified. No hinge simulation.|
|tv, wear, tablet, auto|Enumerated only|
|x86-only synthetic library|Rejected with exit 2|
|arm64 JNI, Compose, Play Services, DRM, WebView|No application compatibility claim|
|APKS, XAPK, split installs|Outside the catalog contract|
|Interactive ADB terminal|Unsupported by tested engine|
|Other CLI/pack versions|Recheck local help and loopback behavior before using|

See [Host integration](HOST_INTEGRATION.md) for the 0.2.0 synthetic HostProbe results. The engine SDL/CoreAudio output and CLI-injected events were measured on the Mac above. No new third-party APK compatibility is inferred.

<!-- section: mcp-pair -->
## MCP check on two APKs

Both instances ran concurrently with the standard mode and `phone` profile on Android CLI 1.1.17205650 and apksim 0.1.0-bazel. Durations include time spent waiting for commands.

| APK | Observed result |
| --- | --- |
| Shattered Pixel Dungeon 4.0.4 (937) | A tap on **Enter the Dungeon** opened the hero selector. The game continued running after Telegram stopped. Manager stopped it after about 101 seconds. |
| Telegram 13.4.6 (74219) | The process ran for about 94 seconds and stopped on request. The session reported no error. The UI, authentication and media were not checked during this run. |

The observations below come from separate tests and may involve other versions.

<!-- section: selected-observations -->
## Selected observations

Results vary by machine, Manager build and APK version.

| APK | Observed scenario |
|---|---|
| PN Counter | Parallel versions and restart passed |
| Shattered Pixel Dungeon | Gameplay and audio on Neo |
| Fossify Calculator, Markor, Open Sudoku | Basic interaction worked |
| Telegram | Sign-in worked, media failures and profile crashes |
| Firefox 162.0 | JNA native loading failed |
| Instagram 461.0.0.0.0 | Native crash at startup |
| VLC | Window opened then stalled |
| Fossify Clock | Missing document picker for audio |

On a MacBook Neo under a second user account, the button appeared after clicking Done for a DMG downloaded via Google Drive. The Manager opened after two confirmations and a password prompt without Terminal. Separately, one of two testers reported success after quarantine removal. The other failure remains unexplained.
