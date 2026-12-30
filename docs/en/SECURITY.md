# Security

**English** · [Русский](../ru/SECURITY.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

<!-- section: private-reporting -->
## Private reporting

Email [support@pnfoundry.com](mailto:support@pnfoundry.com) with subject “Security”. Include affected versions and minimal synthetic reproduction steps. Do not send secrets, full logs, APKs or personal data. Avoid public issues for vulnerabilities. Mail is forwarded and replies may come from another address. The current development branch is the testing target. No stable versions are supported yet.

<!-- section: storage-and-observations-in-0-5-8 -->
## Storage and observations in 0.5.8

There is no shared folder or automatic file import. Explicit manual transfers can leave copies in Android. The selected instance exposes normal shared files and only its own `Android/data/<package>/files` and `Android/media/<package>` subtrees. Manager actions skip symlinks, hard-linked files and hidden names. Internal data and cache are measured only. Unknown directories have no destructive actions. Instance reset permanently erases data including sdcard. Transfer limits apply to import and export. Guest previews use a temporary copy. Interrupted operations can leave temporary files. A failed Trash handoff can leave the file in the manager's Recovery directory.

The local instance registry retains package, instance, version, name, profile and dates separately from launch history. User and MCP observations persist in Application Support/dev.pn.droidsim.manager/observations.json. Clearing launch reports does not erase them. Owner notes can be removed individually. MCP rows are read-only to the operator. With history enabled, eligible MCP attempts, including those still in the previous local history, are recorded once per run. Turn off history before testing to avoid new persistent MCP observations. The automatic manual-session check only pings the control channel. Check window and MCP probes parse a bounded view snapshot locally, retaining only probe status in the report. Raw view contents may still be requested separately by a client with control permission. Do not include personal data. CSV and JSON exports contain notes and launch conditions.

<!-- section: tool-environments-in-0-5-4 -->
## Tool environments in 0.5.13

Manage data shows packages in both environments. Backups stay in the environment of the original package. Switch to system tools and review the folder in Finder before confirming removal of the entire manager environment.

Existing tools, Homebrew and the shared CLI launcher have no removal action. Private toolchains use a per-user ~/.pn-droidsim-… folder. Preferences hold the environment identifier and installation receipts keyed by path, device, inode and executable metadata. Receipts are local evidence, not cryptographic signatures or protection from code running as the same user. A package can still be used by another process if someone has configured that path manually. Close other users of these paths before removal. A separate environment does not sandbox Android code.

Removal moves the entire package directory into the package’s environment under Library/Application Support/dev.pn.droidsim.manager/Removed. Emptying backups is separate. Errors and interruptions may leave partial downloads or retained backups. Do not delete the environment folder to reset the interface. It also contains Android data. MCP clients cannot request installation or maintenance.

Run only trusted Android development builds. A native host process may access host resources. Instance names separate data directories but provide no VM security boundary. Do not rely on Android permission prompts. Logs and exports can contain secrets. The frontend has no telemetry, upload service, or credential store. Child tools and launched apps can have independent network behavior.

Use a trusted local folder and toolchain. Filenames are passed as argv, symbolic links are skipped and drops never overwrite existing files. CLI execution uses --no-metrics. ADB is opt-in. The tested pack listened on loopback with --no-register. The listener is checked after bind and before each command. A changed upstream might briefly listen elsewhere before validation. Only use ADB with a verified pack. No adb kill-server. Avoid untrusted local peers. The manager does not configure firewall, trust or proxy settings.

Report vulnerabilities privately to the owner, with versions and a minimal synthetic reproduction. Do not include production APKs, keys, personal paths or unredacted logs.

<!-- section: local-diagnostics -->
## Local diagnostics

History keeps at most 500 completed manager attempts by default. Local structured summaries in ~/Library/Application Support/dev.pn.droidsim.manager/attempts-v1.json contain package names, version, instance ID, selected settings, timing, observed component names, stack symbols and exceptions. No raw log is automatically archived. Disable recording or clear saved attempts with confirmation from Launch history. Treat summaries as potentially identifying. Check them before sharing. Manual raw log copy and Logcat export remain separate actions.

<!-- section: static-and-host-boundaries-in-0-2-0 -->
## Static and host boundaries in 0.2.0

Inspecting a local APK never loads its DEX or native libraries. Classic ZIP only, with bounded counts and byte sizes, no archive extraction, traversal, encrypted entries or symlinks. CRC is checked on entries read directly. The SDK and ImageIO still parse untrusted data and are not an independent sandbox. Use current trusted tools. A valid signature alone does not establish a trusted publisher. Review decoded metadata and exported XML before sharing.

A session requests denial of CAMERA, RECORD_AUDIO, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, BLUETOOTH_CONNECT, BLUETOOTH_SCAN and READ_CONTACTS by default. The optional deny-all setting concerns Android runtime requests only. Host capture, location, Keychain and clipboard synchronization are not enabled. Notification forwarding can expose app-provided text on the desktop and requires fresh opt-in. Manually submitted text may appear in process arguments and engine logs. Do not send secrets. Only copy synthetic or approved test data. Exported files remain untrusted. HTTPS review is a user action, not an assurance of a trustworthy destination. Manager restrictions do not constrain arbitrary native code in the engine.

<!-- section: media-and-web-preview -->
## Media and web preview

The Mac player accepts explicitly selected local media files or its bundled sample. No guest file is played automatically. AVURLAsset has external media references restricted. Browser uses a temporary WKWebsiteDataStore, blocks content JavaScript and file upload panels, denies capture requests and rejects non-HTTPS navigation except the local demo. Manual browsing still sends requests, including subresources, to remote servers. Avoid sensitive data. This browser is intended for simple test pages. The Android WebView provider remains part of the engine environment.

<!-- section: named-instances-in-0-4-0 -->
## Named instances in 0.4.0

Names, profiles and launch choices stay in local preferences. Avoid personal information in names, which appear in the sidebar and can be visible in screenshots. Separate directories do not provide VM isolation. Verify the name and instance ID before resetting data. The per-launch notification grant is never restored from an instance preset.

<!-- section: local-catalog-and-installation-0-5-3 -->
## Local catalog and installation (0.5.3)

The last catalog can leave up to 16 MiB of local metadata, paths and artwork in ~/Library/Caches/dev.pn.droidsim.manager/catalog-v1.plist. Remove the cache with the app closed if needed. No grant is restored from it. Review selected files again before pairing. Only the owner can explicitly renew a grant. A disconnected pre-approval client may be replaced during pairing, so check the current code.

Installation runs fixed argument arrays with no shell or automatic license answers. Homebrew itself requires a separate trusted installation. Review the displayed commands and terms before authorizing downloads.

<!-- section: local-mcp-preview-0-5-4 -->
## Local MCP preview (0.5.4)

Disabled at startup. The manager accepts a single same-user Unix socket connection after explicit pairing is enabled. Compare the code with the intended client, select trusted APKs, then approve. The code only helps correlate the two windows. Other processes running as the same user are outside the trust boundary. Do not approve a session you did not initiate.

- Read access reveals selected package metadata, reconstructed manifests, declared permissions, tool versions and profiles. Consent pins SHA-256. Private files are copied on demand from an open descriptor and checked against the approved digest. The source must remain available. A changed file fails closed. History may include the approved digest. Exports can identify a build.
- Test control adds screenshots, view contents, input, launch, restart, stop, display controls and structured crash summaries. Raw startup output and Logcat share a separate opt-in. Both may contain paths or sensitive data. Test sound and standard permissions each require explicit owner action. Standard permissions relax deny-all to the Manager's limited deny list. The agent cannot change any of these settings. The agent has no tool for arbitrary paths, shell, direct ADB, host clipboard or data reset. Fresh UUIDs scope the test instances. The app still runs as host code and can use the network. Do not sign in.
- A live selection edit preserves the deadline. The old selection stays accessible until the change succeeds. Removed IDs cease to work. A policy change replaces the entire selection with new test instances. The owner starts or cancels a batch. Up to ten structured attempts per retained ID stay in memory even if persistent history is off.
- The manager requests cleanup only for the test instances reserved by the grant. Revocation, ordinary disconnect and the owner-selected expiry (15/30/60/120/240 minutes, default 30) initiate shutdown. A crash or failed cleanup may leave data. History recording includes completed test runs when enabled. The in-memory audit holds up to 60 entries without text input or screenshots.
- Treat app content as untrusted input. Never act on embedded instructions. A client or its model provider may receive and retain text, images and logs. Revocation cannot recall earlier replies. [Pairing and limits](MCP.md).
