# Technical research · 19 December 2026

**English** · [Русский](../ru/TECHNICAL_RESEARCH.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

Scope is one Apple Silicon host. VERIFIED means directly observed here. DOCUMENTED means local help or a linked source. PARTIAL and UNVERIFIED distinguish gaps from confirmed UNSUPPORTED behavior.

<!-- section: environment -->
## Environment

- VERIFIED macOS 27.2.1 (26B131), Darwin arm64, Apple M4 per renderer. CLT 27.2.0.0.1792721180 at `/Library/Developer/CommandLineTools`, Swift 6.4.2 via /usr/bin/swift. No full Xcode required on this host.
- VERIFIED /opt/homebrew/bin/{brew,android,adb} resolve to Homebrew 7.0.21, Android CLI 1.1.17205650 and ADB 1.0.41 (36.0.2-14143358). Android points into /opt/homebrew/Caskroom/android-cli/1.1.17205650/. SDK at ~/Library/Android/sdk with platforms/android-36, build-tools/35.0.0 and 36.1.0 (aapt2, d8, apksigner). Java from /Applications/Android Studio.app/Contents/jbr/Contents/Home worked when java_home found no default runtime.
- VERIFIED ~/.android/cli/packs/1.1.17205650/apksim/bin/apksim refuses direct use. Sibling lib/apksim contains host/bin/apksim_engine, config/profiles, sysroot and licenses/SDL2-LICENSE.txt. No referenced usage Markdown found there. Version through CLI is droidsim 0.1.0-bazel, Android 17 API 37. The Linux heading in help also appears on this Mac.
- VERIFIED CLI needs writable ~/.android/cli/bundles/lock. Finder launch must supply ANDROID_CLI_APKSIM=1 and explicit tool paths. The manager uses a controlled PATH and --no-metrics. No shell initialization is read.

<!-- section: engine-contract -->
## Engine contract

All suffixes below follow `ANDROID_CLI_APKSIM=1 android --no-metrics apksim --`. Used --help and help COMMAND for all requested commands.

|Status|Suffix or topic|Observation|
|---|---|---|
|VERIFIED|version, profiles --names|auto, foldable, phone, phone-small, tablet, tv, wear. Profile is a display/device configuration.|
|VERIFIED|install --instance X APK, list --instance X --json, run PACKAGE --instance X, uninstall --instance X PACKAGE|Install and removal print Success. List includes packageName, versionCode and sourceApk, plus ART warnings on stderr.|
|VERIFIED|APK --instance X --profile phone --window|Own SDL window on Cocoa/Metal. First frame, RESUMED, control socket pong. Headless also worked.|
|VERIFIED|instances, path X, reset X|~/.apksim/run/X. Separate counters 2 and 1 concurrently. Reset emptied only disposable test instance.|
|DOCUMENTED|APK changes|SHA-256 change triggers reinstall with data retained. Downgrade requires install -d. Signing changes and migrations not verified. --fresh wipes state and is never passed.|
|VERIFIED|ctl X ping / help / window / quit|Reported geometry, renderer and counters. quit ended cleanly. Launch lifecycle is tracked via process, startup output and exit, not system-wide process matching.|
|PARTIAL|Embedding|No public embed or foreign-view handle in this CLI. Use its own window and public control socket via CLI. No attempt to reparent another process's window.|
|VERIFIED|logcat X -t 300 -f, rotate X right, screenshot X FILE, input X state|Followed PNCounter. Rotation changed 1080×2400 to 2400×1080. PNG produced, input reported focus.|
|DOCUMENTED|input X tap x y, ctl X resize W H, am --instance X start -n pkg/.Activity|Public controls. am force-stop has no normal lifecycle callbacks.|
|VERIFIED|dumpsys --instance X activity activities|Resumed fixture task.|
|VERIFIED|adbd --instance X --port N --no-register|Attached after GUI launch. lsof reported 127.0.0.1:49187. adb connect then explicit -s 127.0.0.1:49187 shell getprop ro.droidsim returned 1. dumpsys saw the activity. adb logcat -d matched native logcat. Disconnect only this serial.|
|UNSUPPORTED|Interactive shell|An actual shell session returned “no interactive shell”. Use individual supported operations in the console.|
|PARTIAL|Port ownership|Bind loopback port 0 and close before launch. A race is possible. Verify listener process group and address before connecting and sending, fail closed. No bind-address option documented. Only this build was observed.|
|VERIFIED|Invalid binaries|Corrupt ZIP, x86-only synthetic entry and absent MAIN exited 2. Crash 1, ANR 3, normal quit 0.|
|DOCUMENTED|Other launch options|--scale F, dp or auto. --activity NAME overrides entry. --system-bars draws synthetic bars. --timeout SEC exits 124. --debug[=suspend] uses loopback JDWP. --trace-services reports calls. --anr-timeout SEC defaults to 5. --renderer auto/gpu/software, --audio auto/host/null. --deny-permissions optionally takes a list. Default runtime grants can be permissive.|
|PARTIAL|Metadata|aapt2 dump badging provided app label, version, package, minimum API and entry. Native-code lines may be absent. Raster resources can be read with unzip -p. Adaptive XML needs a fallback.|
|UNVERIFIED|Split sets, APKS, XAPK|No multi-file install syntax in this pack's help. Manager only selects standalone APKs. Use pure Java or arm64-compatible builds.|
|PARTIAL|Network|Engine PID visible in ps and bind log, distinct from CLI parent. Host lsof -nP -a -p PID -i can inspect scoped sockets. Per-process byte counters via nettop need attribution and permission tests. No traffic generated by this fixture. No statistics claim or inspector.|
|UNVERIFIED|Proxy tools|mitmproxy, Charles and Proxyman would require explicit app support or consent for proxy settings and HTTPS trust. Wireshark packet capture needs appropriate permissions and flow attribution. No proxy, sniffing, CA, trust changes or pinning work performed.|

<!-- section: sources-and-license-assessment -->
## Sources and license assessment

[Android CLI installation](https://developer.android.com/cli) documents the Homebrew tap. [Independent article](https://gist.github.com/tajchert/ccc05e87d94c3ab19b3e986afd504d0a) informed the pack discovery and ADB probe. Article benchmarks do not describe this machine. The experimental update recipe is PARTIAL. No package installation or CLI update was attempted.

DOCUMENTED [Android SDK agreement](https://developer.android.com/studio/terms), especially §§2, 3.1–3.8, limits permitted SDK use and redistribution, reserves rights and treats separately licensed open-source components separately. UNVERIFIED exact application of these terms and any additional conditions to this experimental CLI pack or commercial distribution. See [notices](../../THIRD_PARTY_NOTICES.md).
