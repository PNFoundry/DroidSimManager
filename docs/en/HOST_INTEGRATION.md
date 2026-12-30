# Android and macOS integration · PN DroidSim Manager 0.2.0

**English** · [Русский](../ru/HOST_INTEGRATION.md) · [Contents](README.md) · [Project home](../../README.md) <!-- docs-nav -->

Local snapshot from 19 December 2026 on an M4 Mac, arm64, macOS 27.2.1 (26B131), Android CLI 1.1.17205650, droidsim 0.1.0-bazel, Android 17 API 37, phone-small. Retest after any pack change.

<!-- section: reading-the-matrix -->
## Reading the matrix

Each status applies to the action in the first column. Platform APIs are candidates where no bridge was verified. Linux equivalents are untested. No Linux port exists.

- NATIVE_SUPPORTED — observed in the engine within the stated scope.
- MANAGER_SUPPORTED — the frontend can provide the action.
- PARTIAL_SUPPORT — only part of the path was verified.
- REQUIRES_ENGINE_EXTENSION — transparent integration needs an engine contract.
- BLOCKED_BY_UPSTREAM — documented or reproducible upstream restriction.
- UNSUPPORTED — the product does not offer the feature.
- UNVERIFIED — insufficient evidence.

A Java object, platform API or log entry cannot establish hardware access. A negative resolveActivity result applies only to the tested APK, profile, MIME type and package visibility.

<!-- section: tests-and-limits-of-evidence -->
## Tests and limits of evidence

- **S** Static review of source, Info.plist, run/ctl help and SDK. Engine commands used `ANDROID_CLI_APKSIM=1 android --no-metrics apksim --`. Help exposed SDL, auto/host/null, desktop-notifications and deny-permissions. No general public Intent bridge was found. Binaries were unchanged.
- **M** Isolated tests covered settings, command construction, one-use notifications, text and URL limits, bytes, path replacement, symlinks and duplicate copies. AppKit panels, Finder, browser and OS grants were outside these tests.
- **U** Instrumented SwiftUI opened Inspector and searched before creating a session, then exercised Counter and ADB without physical clicks.
- **R** [HostProbe](../../Fixture/HostProbe.java) and its [manifest](../../Fixture/HostManifest.xml) ran on the real CLI. The log listed 264 services, 53 hand-written and 210 empty. An object means getSystemService succeeded. Registration means listed as hand-written. Neither guarantees implementation.
- **A** Mono AudioTrack played a 440 Hz, 48 kHz, 200 ms tone with fades. SDL/CoreAudio opened two channels. Both real and null counters reached 9,600 frames. Audibility was not checked.
- **I** Tap 300 500, key A and text PN-Тест produced down/up events and matching EditText. host-text passed. host-key queued without a confirmed A callback. In a clean instance, scroll 300 500 1 gave ACTION_SCROLL (8), source 8194 and VSCROLL 1.0. Pinch 300 500 30 80 350 produced two pointers with paired down/up, one scroll, one pinch and zero drops. compose and finish-compose matched PN-Тест. No physical input was used.
- **N** notify(41) on channel pn at IMPORTANCE_LOW produced one active entry, posted=1, dropped=0 and desktop=osascript. Without the flag desktop=off. notify-send was absent. Banner delivery, clicks and delivery after exit remain open.
- **F** path returned the instance folder. The engine read nine bytes of PN-import and wrote PN-export via sdcard/Download and Environment.DIRECTORY_DOWNLOADS. Contents matched. A fresh instance also created Download. Other profiles, third-party scoped storage and MediaStore indexing remain untested.
- **D** PackageManager found no handlers for OPEN_DOCUMENT, CREATE_DOCUMENT and SEND with text/plain or VIEW with https://example.invalid/. No external actions ran.
- **C** ctl night yes changed uiMode from 16 to 32 and recreated the Activity. Locale stayed en_US and zone GMT. Virtual accelerometer, light and gyroscope were listed. No location was requested.
- **P** All seven requested denials appeared in policy deny. With --deny-permissions the engine logged notification-dropped reason=no-permission and no active notifications. Individual hardware denials remain untested. Help indicates automatic grants are possible.

<!-- section: hardware -->
## Hardware

|Action|Android API|macOS API|Status|Engine evidence|Implementation and next check|Consent and risk|Linux|
|---|---|---|---|---|---|---|---|
|Built-in camera|Camera2 CameraManager, CameraX|AVFoundation AVCaptureDevice|REQUIRES_ENGINE_EXTENSION|R camera service, no verified frames|Engine, start with color bars and stream shutdown|CAMERA and Mac consent, video exposure|PipeWire portal|
|External camera|CameraCharacteristics, Camera2|AVCaptureDevice.DiscoverySession|UNVERIFIED|R same service, hot-plug untested|Engine, select device and handle disconnect before access|CAMERA and Mac consent, wrong device|V4L2 via portal|
|Built-in microphone|AudioRecord, MediaRecorder|AVAudioEngine, AVFoundation|REQUIRES_ENGINE_EXTENSION|R audio registered, A output only|Engine, use synthetic PCM first|RECORD_AUDIO and Mac consent, background recording|PipeWire|
|External microphone|AudioDeviceInfo, AudioRecord.setPreferredDevice|CoreAudio, AVAudioEngine|UNVERIFIED|A input untested|Engine, explicit selection and stop on disconnect|RECORD_AUDIO and Mac consent, conversation exposure|PipeWire|
|System audio output|AudioTrack, AudioManager|CoreAudio|NATIVE_SUPPORTED|A real SDL and null backends, AudioProductStrategy stub|Manager can mute, check speakers by ear|No microphone permission needed, bystanders may hear audio|SDL, PipeWire|
|Wired headphones|AudioManager.getDevices, AudioRouting|CoreAudio devices|UNVERIFIED|A route unknown|Check system switching, in-app routing needs engine|User selection, unexpected speaker fallback|PipeWire|
|Wireless headphones|AudioRouting, AudioDeviceCallback|CoreAudio|UNVERIFIED|A Bluetooth route unverified|Test reconnect without scanning, engine for callbacks|System output only, latency and audible leakage|PipeWire, BlueZ|
|Keys|KeyEvent, dispatchKeyEvent|NSEvent via SDL|PARTIAL_SUPPORT|I key A received, host-key only queued|Engine, verify physical modifiers and focus|Focused window only, avoid global hooks|SDL, Wayland|
|Layouts and IME|EditText, InputConnection|NSTextInputClient|PARTIAL_SUPPORT|I commitText and completed composition worked|Manager sends text, verify SDL layout switching|Explicit send, text may appear in argv and logs|IBus, Fcitx|
|Mouse|MotionEvent, View.onTouchEvent|NSEvent, SDL|PARTIAL_SUPPORT|I paired touches and SOURCE_MOUSE scroll, hover and right click unknown|Check physical clicks, hover and wheel in SDL|Window only, accidental clicks|SDL|
|Trackpad|MotionEvent, GestureDetector|NSEvent magnify, scroll|PARTIAL_SUPPORT|I two-point pinch received, physical input unknown|Test inertia and gestures in SDL|Focus required, OS gesture conflicts|libinput via compositor|
|Gamepads|InputDevice, KeyEvent, MotionEvent AXIS|GameController|UNVERIFIED|R input registered, axes and hardware untested|Engine, start with a virtual controller|Select device, avoid background input|SDL GameController|
|Bluetooth|BluetoothManager, BluetoothLeScanner, GATT|CoreBluetooth|REQUIRES_ENGINE_EXTENSION|R service object, BLE path unconfirmed|Engine, allowlisted test peripherals only|BLUETOOTH_SCAN/CONNECT and Mac consent, tracking|BlueZ|
|USB|UsbManager, UsbDeviceConnection|IOUSBHost|REQUIRES_ENGINE_EXTENSION|R service object, loopback ADB does not exercise USB|Engine, synthetic devices and interface selection|UsbManager.requestPermission and Mac accessory policy, device commands|libusb and udev|
|Mac location|LocationManager|CoreLocation|REQUIRES_ENGINE_EXTENSION|R location registered, C simulation controls only|Engine for permissions and lifecycle, retain synthetic locations|COARSE/FINE_LOCATION and Mac consent, route exposure|GeoClue|
|Touch ID|BiometricPrompt, BiometricManager|LocalAuthentication LAContext|REQUIRES_ENGINE_EXTENSION|R biometric and fingerprint services, no sign-in|Engine, start with simulated results and study key binding separately|USE_BIOMETRIC and system prompt, false confirmation|fprintd, PAM|

<!-- section: files-and-desktop -->
## Files and desktop

|Action|Android API|macOS API|Status|Engine evidence|Implementation and next check|Consent and risk|Linux|
|---|---|---|---|---|---|---|---|
|Finder folder|Context.getFilesDir, Environment|NSWorkspace|MANAGER_SUPPORTED|F path, M ID and path checks|Manager opens instance storage from session menu|Explicit action, local data exposure|FileManager1|
|Open and save|Storage Access Framework, ContentResolver|NSOpenPanel, NSSavePanel|PARTIAL_SUPPORT|D no handlers, S Manager dialogs|Manager for copies, engine for content URIs, cancellation and grants|Selected file only, avoid persistent grants or exposing paths|FileChooser portal|
|Import|Environment, standard media folders|NSOpenPanel, openat|MANAGER_SUPPORTED|F bytes read, M replacement protection|Manager, manual transfer to selected instance|File selection, copy persists|portal and openat|
|Export|Environment, FileOutputStream|NSSavePanel, FileHandle, renameatx_np|MANAGER_SUPPORTED|F write and M read|Manager, one regular file, unknown types default to .bin|Chosen destination, never auto-open output|portal|
|Drag and drop|DragEvent, ClipData|SwiftUI dropDestination|PARTIAL_SUPPORT|S APK and single-file drop in Manager, M copy, Android events untested|Manager confirms imports, engine for SDL drop|Explicit confirmation, wrong target|Wayland DnD|
|Clipboard|ClipboardManager, ClipData|NSPasteboard|PARTIAL_SUPPORT|R registered, I one-shot input, shared buffer unconfirmed|Manager submits text, engine for reliable bidirectional transfer|Manual paste only, possible passwords and tokens|Wayland data device|
|Notifications|NotificationManager, NotificationChannel|UserNotifications|PARTIAL_SUPPORT|N osascript, banner and click unknown|Single-launch Manager flag, engine for delivery reports|POST_NOTIFICATIONS and Mac sender settings, lock screen exposure|Freedesktop Notifications|
|Browser|ACTION_VIEW, Uri|NSWorkspace.open|PARTIAL_SUPPORT|D no handler, M address validation|Manager reviews manual HTTPS links, engine for guest navigation|Explicit confirmation, phishing and path secrets|OpenURI portal|
|Share sheet|ACTION_SEND, ACTION_SEND_MULTIPLE|NSSharingServicePicker|REQUIRES_ENGINE_EXTENSION|D unresolved SEND|Engine for scoped sharing, Finder for exported copies|Choose recipient, content leakage|OpenURI, individual apps|
|Dock|ActivityManager.AppTask, Activity|NSApplication, NSDockTile|PARTIAL_SUPPORT|U separate Manager and engine windows, no task binding|Manager session list, engine for distinct app identity and activation|User action, spoofed icon|desktop entry, Wayland app_id|
|Menus|Menu, MenuItem|SwiftUI Commands, NSMenu|MANAGER_SUPPORTED|S Inspector shortcut, no Android menu translation|Manager for own commands, engine for dynamic APK menus|Focus, shortcut conflicts|GMenu|
|Open .apk|APK format, PackageManager|Launch Services, UTType, onOpenURL|MANAGER_SUPPORTED|S alternate viewer, U action sheet, Finder untested|Explicit launch, import or inspection. Default handler unchanged|Finder choice, untrusted archive|MIME and desktop entry|
|Appearance|Configuration.uiMode, UiModeManager|SwiftUI colorScheme|MANAGER_SUPPORTED|C configuration changed, U system appearance|Manager sends ctl night yes/no on opt-in, apps may ignore it|Per instance, Activity may lose state|Settings portal|
|System language|LocaleManager, Configuration.locales|Locale.preferredLanguages|PARTIAL_SUPPORT|C en_US, R locale registered, EN/RU Manager|Manager localized, guest sync needs engine contract|Explicit choice, locale disclosure and formatting|POSIX locale|
|Time zone|TimeZone, ZoneId|Foundation TimeZone|UNVERIFIED|C GMT in Moscow context|Engine, test explicit zones and DST without inferring location|User choice, region exposure and schedule shifts|timedated, tzdata|
|Network interfaces|ConnectivityManager, NetworkCapabilities|Network.framework NWPathMonitor|UNVERIFIED|R connectivity registered, ADB only tests control channel|Engine, synthetic local server without enumerating owner networks|INTERNET, ACCESS_NETWORK_STATE and local policy, outbound data|NetworkManager, netlink|
|System proxy|ProxyInfo, ProxySelector|CFNetworkCopySystemProxySettings|UNVERIFIED|S PAC and proxy import unconfirmed|Engine, isolated test proxy without reading owner settings|Explicit selection, credentials and policy risks|libproxy|
|Printing|PrintManager, PrintDocumentAdapter|NSPrintOperation, PDFKit|REQUIRES_ENGINE_EXTENSION|R print object, spooler and PDF untested|Engine for job and cancellation, begin with PDF export|Preview and printer selection, document exposure|Print portal|
|Permissions|requestPermissions, PackageManager|TCC and specific public APIs|PARTIAL_SUPPORT|P list and blocked notification under global denial, dialogs unverified|Manager sets startup policy, engine for interactive prompts|Separate decisions on each OS, no isolation guarantee|XDG portals, polkit|
|Keychain|AccountManager, Credential Manager|Security SecItem|UNSUPPORTED|S Manager excludes access, R account registration insufficient|Never transfer passwords, use synthetic accounts|Request no access, credential compromise|Secret Service for own data only|
|Android Keystore|KeyStore AndroidKeyStore, KeyGenParameterSpec|SecKey, Secure Enclave|REQUIRES_ENGINE_EXTENSION|S no provider bridge found, no key operations|Engine, disposable test keys only, avoid false attestation|Per-instance keys, explicit approval, no key export|PKCS#11, TPM2 if available|

<!-- section: limits-and-next-steps -->
## Limits and next steps

The main identity normally follows the package. Separate builds can use path-based identities. Mute, theme and blanket Android permission denial persist. Notification forwarding needs consent each launch. By default the Manager requests denial of CAMERA, RECORD_AUDIO, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, BLUETOOTH_CONNECT, BLUETOOTH_SCAN and READ_CONTACTS. The CLI handles remaining requests. Denial may affect functionality.

As of 0.5.8, Storage replaces automatic copies and shared Mac folders. Choose a specific folder for manual transfers. From 0.5.13, the session Storage button opens instance folders. Use ••• for one-time synthetic input. The engine may log text. Export is manual. MediaStore indexing is not guaranteed. The Manager checks directories and skips symlinks. It provides no shared drive, automatic paste, secret sync, device capture or location forwarding. These restrictions apply to Manager code. APKs run on the host without full VM isolation. Use trusted builds only.

Repeat physical input, output switching, notification visibility and OS dialog checks after upgrades. Record capabilities and error codes per version. Engine proposals remain local. Avoid hooks, private sockets, binary modifications and automated permission grants.

<!-- section: sources -->
## Sources

Local help and [test observations](COMPATIBILITY.md) determine support. Static references include [AAPT2](https://developer.android.com/tools/aapt2), [apksigner](https://developer.android.com/tools/apksigner), [apkanalyzer](https://developer.android.com/tools/apkanalyzer), [ZIP traversal](https://developer.android.com/privacy-and-security/risks/zip-path-traversal) and [App Links](https://developer.android.com/training/app-links). autoVerify requests domain validation. Inspector does not verify domains online.

Apple documents [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace), [AVFoundation](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media), [UserNotifications](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications), [LocalAuthentication](https://developer.apple.com/documentation/localauthentication) and [Keychain Services](https://developer.apple.com/documentation/security/keychain-services). These APIs alone do not establish an apksim bridge.

<!-- section: 0-2-2-java-platform-identity -->
## 0.2.2 · Java platform identity

HostProbe saw os.name=Darwin, os.arch=arm64, java.vm.name=Dalvik, ABI arm64-v8a and System.mapLibraryName("jnidispatch") returning libjnidispatch.so. A separate log showed a search for com/sun/jna/darwin-arm64/libjnidispatch.so. No run option for this Java property was found. Consistent guest identity requires engine investigation (REQUIRES_ENGINE_EXTENSION). No APK or library was modified.

<!-- section: 0-3-0-playback-and-web -->
## 0.3.0 · Playback and web

|Action|Android API|macOS API|Status|Engine evidence|Implementation and next check|Consent and risk|Linux|
|---|---|---|---|---|---|---|---|
|Local video and audio|VideoView, MediaPlayer, AudioTrack|AVKit, AVFoundation|PARTIAL_SUPPORT|PCM through SDL/CoreAudio worked, MediaPlayer returned -1010 for MP4|Manager played that file separately, guest decoder needs engine work|Selected file only, untrusted formats and volume|GStreamer|
|Embedded web content|android.webkit.WebView|WKWebView|PARTIAL_SUPPORT|Chromium WebView 145.0.7632.218 rendered local HTML|Manager WebKit tested separately, no Intent or cookie transfer|Manual URL in temporary context, sites receive network data|WebKitGTK|

The owner confirmed physical Russian and English input in a test APK. The Manager language is independent of Android. Playback uses [AVPlayerView](https://developer.apple.com/documentation/avkit/avplayerview). Browsing uses a [temporary WebKit store](https://developer.apple.com/documentation/webkit/wkwebsitedatastore/nonpersistent%28%29) and [WKUIDelegate](https://developer.apple.com/documentation/webkit/wkuidelegate).
