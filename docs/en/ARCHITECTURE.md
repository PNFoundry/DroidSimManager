# Architecture and decisions

**English** · [Русский](../ru/ARCHITECTURE.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

1. Probe local help and a Java counter. Prefer the CLI contract to assumptions about packaging.
2. Keep the macOS 14+ SwiftUI/AppKit presentation in Manager. Use native dialogs, sidebar navigation, system colors and a separate simulator window. The application delegate coordinates orderly termination.
3. Put reusable Foundation types in Core. Tools discovers executables and verifies the versioned pack before an apksim probe. Engine owns the Android CLI argument vocabulary and accepts an Executing implementation. Stub tests exercise parsing without live tools. Runner creates streaming jobs. Command.display is only for copying.
4. Scanner serializes directory reads and caches metadata by URL, size, date and parser path. The model cancels superseded scans, requests a refresh at the selected interval (10 seconds by default) and requests targeted installation checks after lifecycle changes. Settings stores the folder in UserDefaults. Package identity drives a 96-bit SHA-256 prefix. Without metadata, the absolute path supplies identity. This choice supports upgrades but a change in parser availability can change identity.
5. The main actor owns Session transitions. Each session has a launch, log and optional adbd process. Starting becomes running after an idle or first-content marker. Stopping requests ctl quit, then terminates a still-owned process group on timeout. A completed launch is mapped by exit status. Only a stopped session allows confirmed reset. One active session per identity, independent tools per session.
6. A separate pipe drain and bounded tail decouple log ingestion from UI rendering. The model batches updates every 200 ms. Each stream has a 256 KiB transport tail. Logcat retains 1500 entries truncated to 2048 bytes each. ADB uses a separate console. No global selected-device state.
7. For Linux, replace SwiftUI and AppKit, Darwin sockets/imports, CryptoKit where necessary, lsof ownership checks, discovery and preferences. Preserve Engine contracts and integration fixtures. No Linux build is claimed.

The project has no package dependencies. The CLI remains experimental. Treat parsing changes as engine-adapter changes and rerun the real smoke test on upgrades.

## 0.1.1 · Launch options

LaunchMode preserves default arguments unless the user opts in. A separate instance uses a hash of the package plus the absolute path and a namespace prefix. An explicit Activity is allowlisted against manifest components reported as exported by aapt2. Missing or truncated XML leaves the launch decision to the engine. LaunchTrace preserves readiness, a bounded prefix, selected events and the first fatal signal independently of the rolling tail. A native signal takes precedence over a later ANR in the summary, with the original exit code retained.

## 0.1.2 · Diagnostic history

The main actor records request state, using a monotonic clock for durations. A detached task reads only bounded evidence for failed launches. A crash report is eligible only at the fixed per-instance location with an engine report marker, matching PID, header, owner and fresh mtime. Symlinks and hard links are rejected. Evidence extracts structured identifiers. HistoryStore serializes writes in process, atomically retains 30 summaries and refuses to replace unreadable history without a confirmed clear. Off-device export is never automatic. The PN_HISTORY_TEST configuration isolates the stub from live tools and history.

## 0.2.0 · Static inspection and desktop controls

Core.Archive reads the central directory and bounded stored or raw-deflate entries via system zlib. It performs no extraction. CryptoKit hashes the file incrementally. Scanner reuses archive checks. Inspection has no Engine dependency and runs SDK tools as child processes with time and output limits. Manifest converts aapt2's version-sensitive tree into escaped display XML and indexed sections. InspectorModel cancels superseded work and discards stale results. SwiftUI uses ImageIO thumbnails. The ordinary CLI still retains a bounded tail, while static binary reads reject truncation.

HostOptions keys preferences by the existing instance ID. Session translates options at launch and sends appearance updates only after readiness. The switch for desktop notifications expires at the end of the attempt. GuestFiles verifies the instance and opens its shared storage and standard directories with no-follow semantics. Relative file operations use a directory descriptor. HostPanel separates user-selected local paths from names in the instance and never launches exported files. There is no daemon, shared volume, global input hook or new package dependency. See [the matrix](HOST_INTEGRATION.md).

## 0.2.1 · History presentation

Keep the existing NavigationSplitView. Restore sidebar visibility when selecting history. A bounded detail view uses individual row buttons and independent scrolling for the report. Selection falls back to the newest visible attempt without writing selection during layout. History reloads from the existing actor on each entry. The v1 schema is unchanged. The new native evidence is serialized only into the summary for new attempts. Module-relative offsets are retained without absolute process addresses.

## 0.2.2 · Bounded session output

The split detail column receives the available pane dimensions from GeometryReader. A separate NSScrollView with a read-only NSTextView owns the long document and viewport. This keeps scroll extent independent of the sidebar and window size. A command shortcut and direct history action remain above the logs. The JNA classifier requires the precise missing Darwin dispatch resource and retains only a fixed marker in the summary. Existing reports use the captured JNA stack for a generic label.

## 0.3.0 · Compatibility, interface and media

Compatibility aggregates only failed, timed-out or unready attempts for the same package name, version code and byte size. The new optional apkBytes field falls back to the existing structured size line. A readiness timestamp or first-content evidence distinguishes a runtime failure. No APK hash or remote service is required. These observations cannot establish an immutable build identity.

InterfaceLanguage is observable and localized labels are computed on demand. The application-specific preference is independent of Android settings and OS display language. Only the middle of LaunchOptions scrolls. PlayerPane and BrowserPane use system views, without sharing Android cookies, files or media streams. The MP4 sample is copied as an inert bundle resource. The Android media fixture is built separately and is excluded from distribution.

## 0.3.1 · Recovery

Session and catalog share one launch sheet on Root. Explicit retries reuse the failed APK, activity, profile and instance, preserve file guards and never replay notification consent. LaunchTrace keeps bounded evidence when a verbose log rolls over. A signal takes priority over an ANR. Only a specific graphics failure or a default-timeout ANR gets a suggested mode. A zero exit with a shutdown deadline warning keeps its original outcome and a separate issue in the v1 summary. It appears under issues without counting as a crash.

Recent sorting combines session start times with v1 history and pins active paths. No new usage database. The scanner checks up to 12 bounded raster candidates, preferring declared resources and validating thumbnails with ImageIO. Later releases add a separate adaptive icon reader.

## 0.4.0 · Instances and profile controls

The package-based and file-path keys are unchanged. Each named slot has a UUID and a separate hashed engine identity. Renaming or changing its display profile preserves that identity. UserDefaults stores names, profiles, mode and optional exported activity under the main identity. The session, host preferences, guest file operations and reset use the selected identity. History records the hashed ID and profile. Names are joined for display from local entries, never added to exported summaries.

A cancellable timer follows the saved interval. Off disables only periodic scans. Explicit and lifecycle scans remain available. Foldable uses ctl resize and rereads ctl display after the debounce period. The size is a snapshot and can be refreshed manually.

After bitmap fallbacks, launcher artwork can use aapt2 XML tree and a bounded resource dump. Only local CRC-checked archive members are considered. Rendering uses a 104 px Core Graphics canvas, static color or image layers, and a subset of vector paths. Parser and path limits bound complexity. No SVG, script execution or network requests.

## 0.5.0 · Catalog and local test control

The existing catalogSort values 0–3 retain their meanings. Date added (directory date with a creation fallback), modification and live status are values 4–6. Separate preferences reverse each group or pin active paths. Historical attempts contribute to recency only. The bounded artwork reader now handles group transforms up to depth 12, fill alpha and endpoint elliptical arcs, including oversized-radius rejection.

DroidSimMCP is a bundled stdio executable. It validates JSON-RPC envelopes and typed arguments, then sends a bounded length-prefixed request over a per-user Unix socket. The manager validates the schema again. Only the manager owns approval, the snapshot map, audit, timeout, sessions and teardown. No additional HTTP service, global device selection or engine patch is required.

AgentAccess uses separate Session objects and UUID-backed named identities without saving them into the owner's InstanceLibrary. It can only target opaque APK keys assigned on approval. The existing CLI adapter handles input, display and screenshot requests. Data limits include 32 KiB requests, 12 MiB responses, 8 MiB PNG, 512 KiB unpaged manifest and view dumps, 100 log lines with a 16,000 byte cap and 32 KiB of launch output. Test-only scripted consent is compiled with PN_AGENT_TEST and a dedicated endpoint. The packaged helper runs without that flag. See [MCP](MCP.md).

## 0.5.1 · Live edits and batch checks

AgentAccess serializes grant replacement with the worker on MainActor. Requests arriving during preparation receive a retry message. Copies for additions are staged before the map changes. Reusing the same source identity, size and modification date keeps the pinned copy under unchanged settings. The original expires after 30 minutes. Removed opaque IDs are retired for this manager lifetime. Cleanup only handles reserved test identities. Changing a grant never replaces a normal Session. A stale connection can be retried once by agent_connect alone.

The owner starts a sequential batch using the same launch path with one fixed profile and settings. The worker blocks remote control during the batch. Each readiness marker is timed on arrival before UI polling. A bounded dump-views probe reports timing and a window count. Attempts and the most recent decoded manifest are bounded in memory and invalidated on removal. Raw output is excluded from persistent history. The optional conditions field preserves decoding of old history. Compatibility groups known builds by package, reported version, byte count, profile, launch mode, tool versions, activity, source and host flags. Unclassified legacy records stay separate.

## 0.5.2 · Large catalogs

The approved map retains catalog metadata and one SHA-256 pin per build. The owner selects a lease of 15, 30 (default), 60, 120 or 240 minutes and an active limit of 1–4 (default 4). The monotonic deadline survives selection changes. There is no four-file selection limit. Starting, running and stopping consume a slot. Launch and restart share the same guard. Batches remain sequential for comparable timings.

AgentPin reads the archive and hashes the approved source. On demand it streams from the checked file descriptor to a fresh, exclusive mode-0600 file in a private directory. Only a matching digest reaches a tool or engine. A scope mismatch, cancellation or expiration after copying discards the copy. Static work releases its copy on return. Session completion releases the launch copy and retains bounded diagnostic text only with consent. The fallback owner for a nameless snapshot uses the pin plus the separate named UUID. Standard launch identities are unchanged. Engine-side installed data is separate and can still grow until revocation. No general filesystem sweeper is used.

HistoryStore retains 500 records using the existing file and optional fields. MCP runs include the digest, which participates in matrix grouping. CSV includes individual batch rows or grouped history. Strings are quoted, embedded quotes escaped and leading formula characters guarded. No device serial, path or raw log column is added.

## 0.5.3 · Catalog cache and access renewal

Scanner checks the file size, dates, device, inode, nanosecond change time and aapt2 path before publishing cached metadata. The first uncached APK and subsequent batches appear before the CLI checks installation. Explicit rebuild ignores cached rows. Installation status is discarded on disk cache load. Test builds do not use the release disk cache. AgentPin still independently hashes approved sources. The Manager observes application appearance separately from the preferred SwiftUI window scheme.

The helper retries only pairing on a broken channel. An idle socket must request a code within eight seconds. Disconnection before approval reopens pairing. Expiry and disconnection after approval revoke access. A user-confirmed renewal replaces the continuous clock deadline. Editing the allowed files alone never renews it.

## 0.5.4 · Tool environments and maintenance

Tools.scoped limits SDK discovery to a private root while reusing the host CLI launcher and Homebrew. Commands pass HOME, ANDROID_USER_HOME, ANDROID_HOME and ANDROID_SDK_ROOT to child processes for CLI operations. Guest files, crash attribution and installation checks use the engine run root. Neither the system nor the manager's own process environment is globally changed. The catalog and history remain shared.

Installation receipts use UserDefaults and are issued for successful verified private package installs. PackageStore derives source and destination from a known component layout, checks directory and tool identity and moves via directory descriptors with exclusive rename. A group failure attempts rollback. Reinstall keeps a backup even if the new download fails. Restoration rejects conflicts. System tools and unrecognized installations stay read-only for removal.

## 0.5.6 · Installation plans and monitoring

The installer binds confirmation to a fixed plan, tracks each step and detects interrupted work. A backup matching the installed revision stays separate from the restore action. Monitoring samples the CLI process tree for active sessions at one shared interval. The catalog keeps launch defaults per APK file. The first media library supported opt-in bounded copies. Compatibility distinguishes operator and MCP assessments.

## 0.5.7 · Media transfers

The media library exposed source files on Mac and destination files in the selected Android instance. Manual and automatic transfers shared category routing, with Download as the manual fallback. The streaming copy path checked free space, reported progress and supported cancellation and adjustable limits. Existing files were skipped. Automatic copying required renewed consent. This historical model was retired in 0.5.8.

## 0.5.8 · Storage and compatibility

StorageModel keys instance records by environment root and stable instance identifier. The package determines the main ID. A separate build uses its path and a named instance uses its UUID. A catalog and retained reports help recover known identities. Unmatched directories have no file browser. The manager never renames existing instance directories.

InstanceDisk uses descriptor-based directory enumeration and no-follow opens. The scan is bounded by 50,000 entries per instance, 10,000 per directory, 4,096 folders and a depth of 24. The active folder list refreshes every ten seconds. Standard transfers write a temporary file, check source stability and publish without replacement. A Trash request rechecks the input and stages a regular file in a private recovery directory before invoking Finder services.

Reviews atomically stores structured entries independently of the bounded launch reports. An old saved rating becomes a journal row linked by run UUID. A missing old report leaves the observation without recoverable settings. Entries retain only display fields and conditions, excluding raw logs. An observation without a verdict does not replace the latest user verdict. The MCP tool schema remains unchanged.

## 0.5.9 · Run ownership and diagnostics

Attempt.isAgent reads the persisted source from launch conditions, with a fallback to the structured summary. Both launch groups and journal ingestion exclude preflight errors and cancellations without content. With history enabled, History records the structured attempt first. Reviews then inserts a neutral MCP row if that run UUID is missing. Loading retained history retries this step, leaving existing verdicts intact. These are two atomic file writes, so a failed second write needs the original history record to recover. Operator submission requires a manual source. The MCP path requires a scoped, completed, digest-matched run and changes only the pending verdict, note, display name and edit date.

LaunchDetails consumes stored settings and the filtered entry component. The component may be absent. No intent URL is collected. Zoom is applied to individual log text views. Each expandable region has its own UUID key.

After manual readiness a bounded ping checks the control channel. A user-requested window check and an approved MCP probe share a bounded view query. Only the result category enters the structured report. A timeout does not imply ANR. Foldable errors are scoped to the display controls. Force stop delegates to the existing owned Job termination path, preserving its process group checks. It is recorded independently of a crash and excluded from clean exit statistics.

## 0.5.10 · Beta preparation

During DMG packaging, guide.swift generates a bilingual README.pdf from local assets and the app version. Page 3 provides read-only diagnostics. Empty Storage and APK search results now center in the available area.

## 0.5.11 · First launch and About

Opening an APK through Finder offers launch, catalog import or inspection. For a single file Scanner reads only the selected APK. The saved preference orders buttons. Launch after setup requires confirmation. Window appearance inherits from macOS on reset. About reads version, build and channel from Info.plist.

## 0.5.12 · Disk space management

Question marks explain eight sidebar destinations. Dependencies → Maintenance shows disk usage, large files and uninstall preparation. Manager tracks new standard system SDK and apksim package installations. Existing and unverified packages stay protected.

DiskUsage walks directories relative to descriptors without following symlinks. Cleanup rechecks metadata snapshots. Moving an instance to Trash requires a Manager launch record and a matching instance ID. Package checks cover the path, its absence before install, the receipt and current identity.

## 0.5.13 · Data management and ADB console

Activation and launch checks compare environment and executable identities. A missing environment invalidates launch readiness. Both package inventories use installation receipts. Whole-environment removal requires a switch to system tools and revalidation.
