# Changelog

**English** · [Русский](../ru/CHANGELOG.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

## 0.5.13 · Data management and ADB console

Dependencies groups disk usage, cleanup and uninstall preparation under Manage data. Storage opens the session’s folders. One-time test input is in the ••• menu. The ADB console shows examples, keeps session history and clears successful commands from the field. Arrow keys navigate APK Inspector sections on entry.

Build 25. If the CLI recreated the environment folder with mode 0755, confirm the change to 0700 when switching. Only the root directory permissions change. Packages without a matching receipt remain protected.

Build 26 simplifies the disk usage summary for compatibility with the compiler on GitHub Actions.

## 0.5.12 · Disk space management

Question marks explain eight sidebar destinations. Dependencies → Maintenance shows disk usage, large files and uninstall preparation. Manager tracks new standard system SDK and apksim package installations. Existing and unverified packages stay protected.

## 0.5.11 · First launch and About

Opening an APK through Finder offers launch, catalog import or inspection. For a single file Scanner reads only the selected APK. The saved preference orders buttons. Launch after setup requires confirmation. Window appearance inherits from macOS on reset. About reads version, build and channel from Info.plist.

## 0.5.10 · Beta preparation

During DMG packaging, guide.swift generates a bilingual README.pdf from local assets and the app version. Page 3 provides read-only diagnostics. Empty Storage and APK search results now center in the available area.

## 0.5.9 · local release candidate for testing

- Separated editable owner notes from immutable MCP results. Each eligible MCP attempt with history enabled gets one row, including retained older runs. A single functional verdict can complete the row.
- Added per-entry launch details, requested and observed Activity, independent expansion and content-only zoom. Fixed menu labels and the initial comment height. Installed components hide setup guides.
- Added a lightweight ping after manual startup, on-demand window checks, inline Foldable retry, a manual hang verdict and confirmed per-session force stop.
- The DMG now contains PN DroidSim Manager.app with a stable helper path. Local build artifacts retain their versioned names.

## 0.5.8 · local beta

- Replaced Media with per-instance Storage. Removed automatic transfers and the shared Mac folder. Existing instance identifiers and files stay in place.
- Added bounded directory scans, folder and file counts, scoped package folders, drag and drop, preview, multi-file export and confirmed Trash operations. Unassigned directories are listed by name only.
- Added a persistent compatibility journal with settings snapshots, user and MCP tabs, migration, edit and deletion, search, filters, text scaling, CSV and JSON. Launch history cleanup preserves observations.
- Catalog status blocks wrap as space changes. Selecting the latest owner assessment opens the corresponding journal entry.

## 0.5.7 · local beta

- Added On Mac and On Android views with instance selection, actual folder names, content comparisons and transfer results. Session controls open the corresponding library.
- Routed manual and automatic copies to the same category folders. Other manual files go to Download. Existing files are left untouched.
- Added streaming import and export, progress, cancellation, free-space checks and adjustable limits. Re-enable previous per-instance permissions before automatic copying.
- Fixed the UI test fixture to keep unsigned APK intermediates outside the catalog. Moved RC work to 0.5.8.

## 0.5.6 · local beta

- Bound install confirmation to an immutable plan, added step progress, disk warnings and interrupted-install recovery. Separate same-revision copies from restore actions.
- Added live CLI tree memory and CPU sampling, version hints, per-file launch defaults, theme-aware sidebar menus and beta labels.
- Added an opt-in media library, bounded copies and MediaProbe alarm checks. Separate owner and MCP ratings in Compatibility.
- Added a Finder DMG layout, bilingual README and mounted-image checks.

## 0.5.4 · tool environments and maintenance

- Added local inventory of tool locations. Preserved shared and externally installed components.
- Offered a private home for the existing CLI launcher, SDK, apksim and instance data. Made this the preferred new SDK installation target.
- Added local receipts, disk usage, reversible removal, reinstall, conflict-safe restore and separate backup disposal.
- Added owner-only interface reset, cache and history clearing, historical MCP folder discovery and explicit SDK listing. No new MCP operations.

## 0.5.3 · local beta candidate

- Added guided setup for CLI, apksim, Platform Tools and Build Tools. Added an Applications link and bilingual instructions to the disk image.
- Added a per-instance fixed window and structured native frame diagnostics.
- Cached catalog metadata locally, separated installation checks, and added incremental results, file dates, history-based ordering and clean exits.
- Separated manager theme from guest appearance. Improved MCP pairing recovery, owner renewal, selection layout and audit scrolling.

## 0.5.2 · two-Mac beta preparation

- Removed the four-file selection limit. Added filtering, selection of matching APKs, an owner-selected 1–4 active test limit and a 15–240 minute lease. Editing never extends a lease.
- Bind consent to SHA-256. Verify temporary copies on demand and release them after use. Preserve anonymous package identity across restarts without aapt2.
- Keep 500 history records. Export the local compatibility matrix and individual batch results as CSV. Use MCP digests to separate builds.
- Try more raster names and up to three XML launcher candidates within parser limits.

## 0.5.1 · local release candidate

- Edit a live grant without restarting the MCP helper. Retire removed IDs and retry only a stale pairing request once.
- Added user-selected launch policy, sequential batches, a window probe, retained reports and opt-in engine startup output.
- Added compatibility groups, readiness timing for fast exits, missing shared library names, native library paths and paged manifest access. No change to Android engine binaries.

## 0.5.0 · local release candidate · 2026-12-20

- Added date added, date modified and current session status sorting, plus independent Reverse order and Running first settings.
- Bounded vector group transforms, fill alpha and elliptical arcs. Updated synthetic artwork.
- Opt-in MCP helper with scoped APK metadata, optional test control, separate log consent, revocation and an end-to-end harness.
- Fixed MediaProbe cleanup after VideoView errors. Guest MP4 playback still fails on the tested pack.

## 0.4.0 · multiple instances · 2026-12-20

- Named instances, independent profile selection and data for simultaneous sessions. Select windows via the catalog or sidebar. Names are local and excluded from exported history.
- Foldable display presets with readback via ctl. App screens may be recreated. No hinge simulation.
- Configurable folder polling and local rendering of a bounded subset of XML launcher artwork.

## 0.3.1 · guided recovery · 2026-12-20

- Session launch options, APK inspection and user-triggered retries for stalled UI or graphics initialization. Match missing Android handlers, SoLoader and slow shutdown. Keep v1 history and separate one-shot notification consent.
- Recent launch sorting, visible scroll indicators, sidebar width handling, Intel ABI warnings and bounded bitmap icon fallbacks.
- Centered empty states. Mac-only AVKit and WebKit checks moved to the Developer tools menu.

## 0.3.0 · compatibility and media preview · 2026-12-19

- System, Russian and English UI selection, fixed launch options sheet with scrolling content and persistent actions.
- Local startup and runtime failure counts and media markers. Backward-compatible optional byte count in attempt records.
- Mac AVKit player and temporary WebKit browser, synthetic test MP4 and independent Android MediaProbe fixture. No additional browser runtime bundled.

## 0.2.2 · session navigation and JNA diagnostics · 2026-12-19

- Constrain the split view detail pane and render Diagnostics, Logcat and ADB in a dedicated scrollable text view. Add a direct history action and ⌘ return shortcut to each session.
- Recognize the JNA darwin-arm64 dispatch resource failure, retain its signal in busy logs and display older v1 JNA failures without rewriting reports.
- Add a synthetic runtime identity probe, offline regression cases and an unpublished upstream report. No engine, host library or APK patching.

## 0.2.1 · history navigation and diagnostics · 2026-12-19

- Keep history in the detail pane and provide a direct return to Applications. Reload v1 records on entry, show active sessions separately and distinguish disabled recording from empty or filtered states.
- Show a native crash classification on the selected row. Capture a bounded library basename and relative offset plus unsupported syscall numbers when available. No raw addresses or paths are added.
- Clarify local dependency version checks and unpinned Homebrew installation. No network update checks added.

## 0.2.0 · local host integration preview · 2026-12-19

- Static APK Inspector, guarded ZIP reader, XML reconstruction and structural search, resource previews, signing information and SHA-256.
- Alternate APK viewer registration, per-instance launch settings, explicit Download transfers and text entry. HTTPS addresses require manual entry and confirmation.
- Default sensitive Android permission deny list, one-launch desktop notification forwarding and opt-in appearance updates. Stricter data directory validation.
- Synthetic HostProbe, [host matrix](HOST_INTEGRATION.md), regression checks and seven unpublished upstream drafts.

## 0.1.2 · local diagnostics preview · 2026-12-19

- Local launch history, package and failure filters, one-attempt copy/save and filtered text exports.
- Capture elapsed time, launch parameters, exit status, selected failure evidence and matching crash-report hints.
- Show heuristic manifest and native library markers in launch options.
- Offline stub UI test and six isolated diagnostics tests. No Android app launched in this iteration.

## 0.1.1 · local preview · 2026-12-19

- Launch options for exported activities, longer ANR timeout, software graphics and per-file instances.
- Distinguish builds of one package. Identify manifests without activities and keep startup markers and native failure evidence across log bursts.
- Added real delayed startup and missing launcher regression scenarios.

## 0.1.0 · local preview · 2026-12-19

- Native macOS catalog, dependency diagnostics and engine sessions.
- Instance-specific Logcat, limited ADB console, screenshots and rotation.
- Swift Testing suite, synthetic Android counter, local build and disk image scripts.
- No public distribution or remote repository.
