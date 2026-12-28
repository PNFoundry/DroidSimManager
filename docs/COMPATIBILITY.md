# Compatibility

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

## Selected observations · Отдельные наблюдения

These results span development builds and specific APK versions. They do not predict behavior on another machine. Проверялись разные версии менеджера и APK. Результаты нельзя переносить на все сборки.

| APK | Observed scenario / Проверенный сценарий |
|---|---|
| PN Counter | Parallel versions and restart passed / Параллельные версии и перезапуск работают |
| Shattered Pixel Dungeon | Gameplay and audio on Neo / Игра и звук на Neo |
| Fossify Calculator, Markor, Open Sudoku | Basic interaction worked / Базовые функции работали |
| Telegram | Sign-in worked, media failures and profile crashes / Вход работает, проблемы с медиа и профилями |
| Firefox 162.0 | JNA native loading failed / Ошибка загрузки JNA |
| Instagram 461.0.0.0.0 | Native crash at startup / Нативный сбой при запуске |
| VLC | Window opened then stalled / Окно открылось и зависло |
| Fossify Clock | Missing document picker for audio / Нет обработчика выбора мелодии |

Two independent reports of Manager failing to open remain unresolved. One involves an M2 on macOS 15.0. Gatekeeper attribution is unconfirmed. Два отказа первого запуска менеджера ещё исследуются.
