# Known limitations

**English** · [Русский](../ru/KNOWN_LIMITATIONS.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

<!-- section: 0-5-4 -->
## Tool environments

The private environment uses an existing Android CLI launcher. It does not sandbox Android code. Other apps may still use the same path if configured explicitly. Inventory covers standard Homebrew, configured SDK and CLI layouts. Alternative SDK versions are shown without executing each of them. Removal is limited to recognized packages at standard paths with matching installation records in either environment. Changing files manually can invalidate an installation record. Backup storage consumes space until disposed of. A failed transfer or incomplete download may require manual review. External tools, shared CLI bootstrap files and Android app data have no package deletion action. A missing registry cannot be reconstructed from modification dates.

<!-- section: 0-5-3 -->
## 0.5.3

Phone can exit on maximize or fullscreen on the owner's Neo. Fixed window disables manual resizing in the verified pack. macOS fullscreen behavior remains unverified. A Foldable display resize is a different operation. A crash in JNI_OnLoad cannot prove a security check. No extra JNI libraries, video decoder or Google runtime are bundled. Cached metadata is for presentation, not an integrity check. Package, version code and size can match different APKs. Clearing history removes saved outcome counts.

<!-- section: engine -->
## Engine

The verified 0.1.0-bazel pack rejected interactive adb shell. The console sends individual commands. Only an external SDL window is exposed. Host execution, simulated services and permissions differ from a full device. The tested host rejects x86-only code and APKs without a resolvable launcher. Command syntax, startup markers, pack locations and loopback behavior may change.

<!-- section: manager -->
## Manager

- Apple Silicon only. macOS 14 minimum, tested on 27.2.1. Standard SDK and CLI layouts only. The new guided setup still needs a clean machine test. Homebrew itself uses the official external installer. Pack detection assumes the CLI version directory. No in-place update or license acceptance.
- Standalone APKs at folder root. No split assembly, recursive scanning or guaranteed icon. Configurable polling plus scan latency. Large catalogs with many installed packages can take time. Installation refers to the default instance and matches versionCode when available. It does not compare signatures or hashes.
- One active session per identity. Independent named identities can run concurrently. Shared package data is the default. Separate data per file path is opt-in. File moves without metadata or adding/removing aapt2 can select another sandbox. No automatic migration. Same package across differently signed builds needs special care.
- ADB is opt-in and gated to CLI 1.1.17205650 and droidsim 0.1.0-bazel. No interactive Terminal.app, arbitrary shell, quoting, piping or global device management. The reservation is released before bind. Listener identity is checked, but supervision is not a security sandbox.
- Logs are bounded. Bursts may lose records and truncation can split UTF-8. Exit diagnostics are a tail. Process cleanup assumes ordinary termination, not a host crash or force quit. No network inspector.
- Native control clicks, accessibility, real drag and drop, consent dialogs, both languages and theme combinations still need manual acceptance. No notarization, publication or real hardware coexistence tests.

<!-- section: launch-history -->
## Launch history

Only attempts entering the session worker are recorded when they finish. Preflight refusals before session creation, force quits and attempts from older versions are absent. An exit without an observed ready marker can be a short-lived app. A ready marker is not a functional UI test. A missing or unmatched engine crash report is ignored. Markers are heuristic. Package history is shared by installed copies of the same bundle ID, so use one active manager version. Export dialogs and visible layout still need manual acceptance.

<!-- section: 0-2-0-inspection-and-host-features -->
## 0.2.0 inspection and host features

- aapt2 text output is version-sensitive. XML is reconstructed, may contain numeric references and omits original source formatting. Highlighting truncates long display lines after 8192 characters. Copy and save use the full reconstructed text. Link entries show VIEW declarations without network verification. apkanalyzer was unavailable. Signing verification requires lib/apksigner.jar next to aapt2 and the standard Android Studio JBR path. Tool failures or missing tools can leave fields unknown.
- The archive limit is 1 GiB, with up to 50,000 entries, a 16 MiB central directory, 512 MiB per member and 3 GiB declared total. A member larger than 1 MiB and over 250 times its packed size is refused. Manifest limit 4 MiB, resources.arsc 64 MiB, ordinary preview 2 MiB. ZIP64 and encrypted or unusual ZIP formats are unsupported. Limits can exclude legitimate builds. Text and hex previews are excerpts. A failed catalog parse can leave only filename metadata and a path-based identity. Avoid launching if the expected package identity is missing.
- [Host observations](HOST_INTEGRATION.md) are version-specific. Desktop delivery, physical I/O, file association selection and permission behavior of third-party apps require further verification. One-time text input sends text to the focused Android field. A copied file persists in the instance until removed. Shared package data can be seen by another build using that instance.

<!-- section: 0-3-1 -->
## 0.3.1

- Diagnosis is heuristic. Unrelated messages can appear before a crash. A suggested retry changes the next run only on request. The software renderer also uses a 30 s ANR timeout.
- Recent order after reopening depends on retained history. Package-shared builds may tie. Bitmap fallback cannot reconstruct vector-only or layered adaptive artwork. Intel-only warnings require ABI metadata.
- macOS playback and browser checks remain local to the Developer tools menu. No forwarding of Android intents, OAuth callbacks or media was added. Physical mouse scrolling and sidebar animation after a live drag still require user acceptance.

<!-- section: 0-4-0 -->
## 0.4.0

- A named instance stores a local name (up to 40 characters), profile, mode and optional entry Activity. Main and file-path launch settings retain previous behavior. The installation badge still refers to the main identity. A reset erases selected Android data, not the saved profile. There is no bulk deletion or data migration. Use one manager version at a time.
- Display size is read back after a request. Manual host resizing can change it again. A configuration change may recreate an activity. There is no hinge angle, posture sensor or automatic host-window tiling.
- Adaptive artwork requires a usable XML resource path and aapt2. A resource listing above 8 MiB, unsupported transforms, gradients, strokes, masks or aliases may yield a placeholder or simplified icon. No third-party coverage percentage is claimed.

<!-- section: 0-5-0 -->
## 0.5.0

- Date added may use creation time. Session state uses the current manager process. Reverse order preserves a pinned active group. The renderer supports a subset of vector paths, translated, rotated and scaled groups and bounded elliptical arcs. Resource size limits still apply.
- MCP is an opt-in local preview. One client per grant. In 0.5.2 the owner chooses a duration of 15–240 minutes and 1–4 active slots. One temporary instance per selected APK. There is no attachment to existing user sessions. The view hierarchy can be incomplete. Commands report delivery, not UI success. A muted audio counter does not prove audible output. See [MCP](MCP.md).
- MediaProbe 1.1 recovers after a video error. The tested guest still returned -1010. No third-party playback fixes are claimed.

<!-- section: 0-5-1 -->
## 0.5.1

- The manager never promotes a start to full app compatibility. A UI probe can miss a slow or large view hierarchy, and an accessible window can ignore input. Probe results belong to the current batch report. Since 0.5.2 local Compatibility reads the last 500 finalized history entries. Previous and manual records without a digest use weaker build identifiers. An older Manager may truncate history on its next write.
- Launch batches require an approved MCP test connection and an idle test group. Data survives across rounds. Removing a target or changing the policy retires its test instance. The batch summary is temporary. Export before editing, disconnecting or starting another batch.
- Paging cannot bypass XML parser safety limits. A reported missing library name alone cannot establish whether a split, ABI, package layout, loader or engine is at fault.

<!-- section: 0-5-2 -->
## 0.5.2

- Reading an entire selection to calculate SHA-256 takes time. Each inspection and launch needs temporary storage for a verified copy. Keep the source available. Engine-side installations and test data can still consume disk per tested APK, and teardown of many identities can take time.
- The active limit is 1–4 per MCP connection. A batch processes one target at a time. The selection has no fixed four-file cap. Available memory, storage, IPC response limits and the grant deadline remain constraints. Exports distinguish control-plane timing from session readiness. No CPU or memory benchmark is inferred.
- XML launcher lookup tries at most three candidates. Unsupported artwork can still yield a placeholder. No coverage claim for third-party builds.
