# Интеграция Android с macOS · PN DroidSim Manager 0.2.0

[English](../en/HOST_INTEGRATION.md) · **Русский** · [Оглавление](README.md) · [Главная](../../README.ru.md) <!-- docs-nav -->

Срез локальной сборки от 19 декабря 2026 года. Mac M4, arm64, macOS 27.2.1 (26B131), Android CLI 1.1.17205650, droidsim 0.1.0-bazel, Android 17 API 37, профиль phone-small. Результаты относятся к этому сочетанию версий. Новая версия пакета требует повторения проверок.

<!-- section: reading-the-matrix -->
## Как читать матрицу

Статус относится к действию в первом столбце. API macOS и Linux в строках без подтверждённой связи являются кандидатами. Для Linux приведены возможные аналоги, тестов и порта нет. «Менеджер» означает, что достаточно оболочки. «Движок» означает, что нужна поддерживаемая точка подключения в apksim. Если проверена только оболочка, Android-часть указана отдельно.

- NATIVE_SUPPORTED — наблюдался рабочий механизм движка в указанном объёме.
- MANAGER_SUPPORTED — действие доступно на уровне оболочки.
- PARTIAL_SUPPORT — проверена часть цепочки.
- REQUIRES_ENGINE_EXTENSION — для прозрачной связи в доступном интерфейсе требуется новый контракт движка.
- BLOCKED_BY_UPSTREAM — документированный или воспроизводимый запрет текущей реализации.
- UNSUPPORTED — функция не предоставляется продуктом.
- UNVERIFIED — данных недостаточно для вывода.

Наличие Java-объекта, системного API или строки в логе само по себе не доказывает работу оборудования. Отрицательный resolveActivity относится к данному APK, профилю, MIME и условиям видимости пакетов. Мы не выдаём такую пробу за запрет со стороны Google.

<!-- section: tests-and-limits-of-evidence -->
## Проверки и границы выводов

- **S** — статический анализ исходников, Info.plist, справки run/ctl и SDK. Команды движка проходят через `ANDROID_CLI_APKSIM=1 android --no-metrics apksim --`. Бинарники не изменялись. В справке есть SDL, auto/host/null, desktop-notifications и deny-permissions. Универсального публичного механизма передачи Android Intent оболочке не найдено.
- **M** — изолированные тесты менеджера. Проверены независимые настройки, команды, одноразовые уведомления, ограничения текста и URL, байты файлов, подмена пути, симлинки и повторы. Панели AppKit, Finder, браузер и системные разрешения вручную не проверялись.
- **U** — SwiftUI со специальным флагом сборки. Открыты разделы Inspector, выполнен поиск до создания сеанса. Затем прошёл сценарий с Counter и ADB. Проверка программная, без имитации системных кликов.
- **R** — собственный [HostProbe](../../Fixture/HostProbe.java), [манифест](../../Fixture/HostManifest.xml) и реальная CLI. В журнале 264 службы, 53 названы hand-written, 210 empty. Ниже «объект» означает успешный getSystemService, «реестр» означает наличие в перечне hand-written. Реестр не доказывает полноту службы.
- **A** — моно AudioTrack, 440 Гц с плавными краями, 48 кГц, 200 мс. Принято и проиграно по счётчику 9600 кадров. Выход SDL/CoreAudio открылся с двумя каналами. В контрольном запуске null счётчик также достиг 9600. Слышимость не проверялась.
- **I** — input tap 300 500, key A, text PN-Тест дали ACTION_DOWN/UP и совпадение в EditText. Отдельно ctl input host-text прошёл. host-key был поставлен в очередь, callback A этим путём не подтверждён. В чистом экземпляре ctl input scroll 300 500 1 вызвал ACTION_SCROLL (8), source=8194, ось VSCROLL=1.0. pinch 300 500 30 80 350 дал пары POINTER_DOWN/UP с двумя указателями. Счётчики scrollEvents=1, pinchGestures=1, dropped=0. Команды compose PN-Тест и finish-compose завершились с совпадением в EditText. Физических действий пользователя не было.
- **N** — notify(41) канала pn, IMPORTANCE_LOW. Одна активная запись, dumpsys показал posted=1, dropped=0, desktop=osascript. Без флага desktop=off. Упомянутый в справке notify-send не установлен. Нет доказательства показа, клика и доставки после выхода.
- **F** — path вернул каталог созданного экземпляра. Через sdcard/Download движок прочитал 9 байт PN-import и вернул PN-export из Environment.DIRECTORY_DOWNLOADS. Проверено сравнение содержимого. В чистом экземпляре без предварительной подготовки Download также появился и запись прошла. Другие профили, scoped storage сторонних приложений и индексация MediaStore не проверены.
- **D** — OPEN_DOCUMENT, CREATE_DOCUMENT и SEND с text/plain, VIEW с https://example.invalid/ не разрешились через PackageManager. Внешние действия не запускались.
- **C** — ctl night yes изменил маску uiMode с 16 на 32 и пересоздал Activity. Locale en_US и зона GMT в обоих состояниях. Служба датчиков перечислила виртуальные акселерометр, освещённость и гироскоп. Координаты не запрашивались.
- **P** — при передаче deny-списка запуск записал все семь имён в policy deny. С общим --deny-permissions зарегистрированы notification-dropped reason=no-permission и ноль активных уведомлений. Отказ конкретного оборудования не проверялся. По справке без политики движок может автоматически разрешить запросы.

<!-- section: hardware -->
## Оборудование

| Действие | Android API | API macOS | Статус | apksim и результат | Где реализовать и что проверить | Разрешение и риск | Linux |
|---|---|---|---|---|---|---|---|
| Встроенная камера | Camera2 CameraManager, CameraX | AVFoundation AVCaptureDevice | REQUIRES_ENGINE_EXTENSION | R объект camera, нет проверенного источника кадров | Движок, начать с цветовых полос и отключения потока | CAMERA, согласие для камеры Mac, утечка видео | PipeWire portal |
| Внешняя камера | CameraCharacteristics, Camera2 | AVCaptureDevice.DiscoverySession | UNVERIFIED | R тот же объект, подключение не проверялось | Движок, выбор устройства и обработка отключения до доступа | CAMERA и разрешение Mac, риск выбора другой камеры | V4L2 через портал |
| Встроенный микрофон | AudioRecord, MediaRecorder | AVAudioEngine, AVFoundation | REQUIRES_ENGINE_EXTENSION | R audio в реестре, A только выход | Движок, сначала синтетический PCM | RECORD_AUDIO и разрешение микрофона Mac, фоновая запись | PipeWire |
| Внешний микрофон | AudioDeviceInfo, AudioRecord.setPreferredDevice | CoreAudio, AVAudioEngine | UNVERIFIED | A вход не проверялся | Движок, явный выбор, остановка при отключении | RECORD_AUDIO и микрофон Mac, утечка разговора | PipeWire |
| Воспроизведение через системный выход | AudioTrack, AudioManager | CoreAudio | NATIVE_SUPPORTED | A реальный SDL backend и отдельный null, есть заглушка AudioProductStrategy | Менеджер уже позволяет отключение, проверить слышимость на динамиках | Для вывода доступ к микрофону не нужен, слышимость окружающим | SDL, PipeWire |
| Проводные наушники | AudioManager.getDevices, AudioRouting | CoreAudio devices | UNVERIFIED | A маршрут конкретного устройства неизвестен | Проверить ручную смену выхода Mac, выбор из Android потребует движка | Выбор пользователем, внезапный переход на динамики | PipeWire |
| Беспроводные наушники | AudioRouting, AudioDeviceCallback | CoreAudio | UNVERIFIED | A нет данных о Bluetooth-маршруте | Проверить переподключение без сканирования, движок для callback | Только системный аудиовыход, риск задержки и утечки звука | PipeWire, BlueZ |
| Клавиши | KeyEvent, dispatchKeyEvent | NSEvent через окно SDL | PARTIAL_SUPPORT | I key A дошёл, host-key только принят | Движок, проверить физические модификаторы и фокус | Только активное окно, исключить глобальный перехват | SDL, Wayland |
| Раскладки и IME | EditText, InputConnection | NSTextInputClient | PARTIAL_SUPPORT | I работают commitText и setComposingText с завершением | Менеджер передаёт строку, проверить реальное переключение раскладки в SDL | Явная отправка, строка видна в argv и возможных логах | IBus, Fcitx |
| Мышь | MotionEvent, View.onTouchEvent | NSEvent, SDL | PARTIAL_SUPPORT | I парное касание и ACTION_SCROLL от SOURCE_MOUSE, hover и правая кнопка неизвестны | Проверить реальные клики, hover и колесо в SDL | Только окно, ошибочный клик | SDL |
| Трекпад | MotionEvent, GestureDetector | NSEvent magnify, scroll | PARTIAL_SUPPORT | I pinch дошёл с двумя точками, физический ввод неизвестен | Проверить инерцию и распознавание жестов в SDL | В фокусе, риск конфликтов с жестами ОС | libinput через compositor |
| Геймпады | InputDevice, KeyEvent, MotionEvent AXIS | GameController | UNVERIFIED | R input в реестре, оси и устройства не проверены | Движок, виртуальный контроллер до физического | Выбор устройства, исключить фоновый ввод | SDL GameController |
| Bluetooth | BluetoothManager, BluetoothLeScanner, GATT | CoreBluetooth | REQUIRES_ENGINE_EXTENSION | R объект bluetooth, нет подтверждённого BLE канала | Движок, только тестовая периферия по списку | BLUETOOTH_SCAN/CONNECT, согласие Mac, слежение за устройствами | BlueZ |
| USB | UsbManager, UsbDeviceConnection | IOUSBHost | REQUIRES_ENGINE_EXTENSION | R объект usb, ADB loopback не проверяет USB | Движок, синтетические устройства и выбор интерфейса | Android UsbManager.requestPermission, политика аксессуаров Mac, риск команд устройству | libusb и udev |
| Координаты Mac | LocationManager | CoreLocation | REQUIRES_ENGINE_EXTENSION | R location в реестре, C есть управление симуляцией, реальные координаты не читались | Движок для разрешений и жизненного цикла, оставить тестовые координаты | COARSE/FINE_LOCATION и разрешение Mac, раскрытие маршрута | GeoClue |
| Touch ID | BiometricPrompt, BiometricManager | LocalAuthentication LAContext | REQUIRES_ENGINE_EXTENSION | R biometric и fingerprint объекты, вход не выполнялся | Движок, начать с результатов симуляции, криптопривязку исследовать отдельно | USE_BIOMETRIC, явный системный запрос, риск ложного подтверждения | fprintd, PAM |

<!-- section: files-and-desktop -->
## Файлы и рабочий стол

| Действие | Android API | API macOS | Статус | apksim и результат | Где реализовать и что проверить | Разрешение и риск | Linux |
|---|---|---|---|---|---|---|---|
| Папка в Finder | Context.getFilesDir, Environment | NSWorkspace | MANAGER_SUPPORTED | F path, M сверка ID и пути | Менеджер открывает хранилище экземпляра через меню сеанса | Нажатие, раскрытие локальных данных | FileManager1 |
| Выбор и сохранение файлов | Storage Access Framework, ContentResolver | NSOpenPanel, NSSavePanel | PARTIAL_SUPPORT | D обработчики не найдены, S панели менеджера | Менеджер для копии, движок для content URI, отмены и грантов | Только выбранный файл, не передавать путь и постоянные права | FileChooser portal |
| Импорт | Environment, стандартные медиакаталоги | NSOpenPanel, openat | MANAGER_SUPPORTED | F чтение байтов, M защита от замены | Менеджер, только ручная передача в выбранный экземпляр | Пользователь выбирает файл, копия остаётся доступной экземпляру | portal и openat |
| Экспорт | Environment, FileOutputStream | NSSavePanel, FileHandle, renameatx_np | MANAGER_SUPPORTED | F запись и M чтение | Менеджер, один обычный файл, неизвестный формат предлагается как .bin | Только выбранное место, не открывать полученное автоматически | portal |
| Drag & Drop | DragEvent, ClipData | SwiftUI dropDestination | PARTIAL_SUPPORT | S приём APK и одного файла в менеджере, M перенос, события Android не проверены | Менеджер ждёт подтверждение импорта, движок нужен для drop в SDL | Действие и подтверждение, риск ошибочной цели | Wayland DnD |
| Буфер обмена | ClipboardManager, ClipData | NSPasteboard | PARTIAL_SUPPORT | R clipboard в реестре, I разовый ввод работает, общий буфер не подтверждён | Менеджер отправляет набранный текст, движок нужен для надежного обмена в обе стороны | Вставлять самостоятельно, возможны пароли и токены, фонового чтения нет | Wayland data device |
| Уведомления | NotificationManager, NotificationChannel | UserNotifications | PARTIAL_SUPPORT | N osascript, баннер и клик не установлены | Одноразовый флаг менеджера, движку нужен отчёт о доставке | POST_NOTIFICATIONS и настройки отправителя Mac, содержимое на экране блокировки | Freedesktop Notifications |
| Браузер | ACTION_VIEW, Uri | NSWorkspace.open | PARTIAL_SUPPORT | D нет обработчика, M проверка адреса | Только HTTPS, введённый и подтверждённый вручную, движок нужен для перехода из Android | Отдельное подтверждение, риск фишинга, URL может содержать секрет даже в пути | OpenURI portal |
| Share Sheet | ACTION_SEND, ACTION_SEND_MULTIPLE | NSSharingServicePicker | REQUIRES_ENGINE_EXTENSION | D SEND не разрешился | Движок для контролируемого содержимого, менеджер может поделиться уже экспортированной копией через Finder | Выбор получателя, утечка содержимого | OpenURI, отдельные приложения |
| Dock | ActivityManager.AppTask, Activity | NSApplication, NSDockTile | PARTIAL_SUPPORT | U менеджер и отдельное окно движка, нет привязки Android task к Dock | Менеджер для списка сеансов, движок для отдельной идентичности и активации | Пользовательское действие, подмена иконки | desktop entry, Wayland app_id |
| Меню | Menu, MenuItem | SwiftUI Commands, NSMenu | MANAGER_SUPPORTED | S команда открытия Inspector, нет трансляции Android Menu | Менеджер для своих команд, движок для динамических меню APK | Фокус окна, конфликт сочетаний | GMenu |
| Открытие .apk | Формат APK, PackageManager | Launch Services, UTType, onOpenURL | MANAGER_SUPPORTED | S роль Viewer Alternate, U окно действий, Finder вручную не проверен | Запуск, добавление или анализ по выбору пользователя. Обработчик по умолчанию не меняется | Выбор через Finder, входной архив недоверенный | MIME и desktop entry |
| Светлая и тёмная тема | Configuration.uiMode, UiModeManager | SwiftUI colorScheme | MANAGER_SUPPORTED | C реальное изменение конфигурации, U системная тема UI | Менеджер по согласию вызывает ctl night yes/no, отдельные приложения игнорируют | Переключатель экземпляра, возможна потеря состояния Activity | Settings portal |
| Язык системы | LocaleManager, Configuration.locales | Locale.preferredLanguages | PARTIAL_SUPPORT | C en_US, R locale в реестре, UI менеджера RU/EN | Менеджер локализован, синхронизацию Android не подтверждали, нужен контракт движка | Явный выбор, изменение форматирования и раскрытие локали | POSIX locale |
| Часовой пояс | TimeZone, ZoneId | Foundation TimeZone | UNVERIFIED | C GMT при московском контексте | Движок, проверить явные зоны и DST, не выводить местоположение | Выбор пользователя, раскрытие региона и сдвиг заданий | timedated, tzdata |
| Сетевые интерфейсы | ConnectivityManager, NetworkCapabilities | Network.framework NWPathMonitor | UNVERIFIED | R connectivity в реестре, локальный ADB проверяет только служебный канал | Движок, тест с локальным синтетическим сервером, не перечислять сеть владельца | INTERNET, ACCESS_NETWORK_STATE, политика локальной сети, риск исходящих данных | NetworkManager, netlink |
| Системный прокси | ProxyInfo, ProxySelector | CFNetworkCopySystemProxySettings | UNVERIFIED | S импорт системного PAC и прокси не подтверждён | Движок, проверить на изолированном тестовом прокси, не читать настройки владельца | Явный выбор, утечка адресов и паролей, риск обхода политики | libproxy |
| Печать | PrintManager, PrintDocumentAdapter | NSPrintOperation, PDFKit | REQUIRES_ENGINE_EXTENSION | R объект print, спулер и PDF не проверены | Движок для Android job и отмены, начать с экспорта PDF | Предпросмотр и выбор принтера, утечка документов | Print portal |
| Разрешения | requestPermissions, PackageManager | TCC и профильные публичные API | PARTIAL_SUPPORT | P deny-список, при общем отказе движок заблокировал уведомление, диалоги не подтверждены | Менеджер задаёт политику запуска, интерактивный запрос требует движка | Отдельные решения на двух ОС, нет гарантии изоляции | XDG portals, polkit |
| Keychain | AccountManager, Credential Manager | Security SecItem | UNSUPPORTED | S политика менеджера исключает выдачу данных, R account в реестре не доказывает доступ | Не переносить пароли, при необходимости использовать фиктивные учётные записи | Никакие доступы не запрашивать, компрометация учётных записей | Secret Service только для своих данных |
| Android Keystore | KeyStore AndroidKeyStore, KeyGenParameterSpec | SecKey, Secure Enclave | REQUIRES_ENGINE_EXTENSION | S связка провайдера с Mac не обнаружена, операции с ключами не проводились | Движок, отдельно проверить генерацию временных тестовых ключей, исключить ложную аттестацию | Раздельные ключи экземпляров, явное согласие на операцию, не экспортировать ключи | PKCS#11, TPM2 при наличии |

<!-- section: limits-and-next-steps -->
## Ограничения и дальнейшая работа

Один экземпляр обычно соответствует пакету. Для разных сборок есть отдельные данные по пути. Менеджер сохраняет отключение звука, тему и общий отказ в Android-разрешениях. Для уведомлений требуется новое согласие при каждом запуске. По умолчанию менеджер передаёт запрет CAMERA, RECORD_AUDIO, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, BLUETOOTH_CONNECT, BLUETOOTH_SCAN, READ_CONTACTS. Установленный CLI сам управляет оставшимися запросами. Включение запретов может повлиять на работу приложений.

В 0.5.8 общая папка Mac и автоматическое копирование убраны. В хранилище можно выбрать конкретный каталог и передать файлы вручную. С 0.5.13 кнопка «Хранилище» в сеансе открывает папки экземпляра. Для ввода синтетического текста используйте меню •••. Движок может записать текст в журнал. Поддерживается ручной экспорт из открытой папки экземпляра. Индексация MediaStore не гарантирована. Менеджер сверяет каталог и не проходит по симлинкам внутри дерева экземпляра. Никаких общих дисков, автоматической вставки, системной синхронизации секретов, запросов к чувствительным устройствам или пересылки координат. Эти ограничения касаются кода менеджера. Исполняемый APK работает на хосте без гарантированной изоляции виртуальной машины. Использовать только доверенные сборки.

Ближайшая проверка — вручную проверить физические клавиши, русскую раскладку, мышь, смену аудиовыхода, видимость синтетического уведомления и системные диалоги. Следующий релиз — повторяемый отчёт о возможностях конкретной версии и проверка кодов ошибок. Запросы к разработчикам движка подготовлены локально. Устанавливать перехватчики, читать приватные сокеты, подменять бинарники или автоматизировать разрешения не предлагается.

<!-- section: sources -->
## Основания

Установленная справка и [протокол испытаний](COMPATIBILITY.md) определяют фактический статус. Для статической части использованы описания [AAPT2](https://developer.android.com/tools/aapt2), [apksigner](https://developer.android.com/tools/apksigner), [apkanalyzer](https://developer.android.com/tools/apkanalyzer), [риска обхода пути ZIP](https://developer.android.com/privacy-and-security/risks/zip-path-traversal) и [Android App Links](https://developer.android.com/training/app-links). autoVerify в манифесте указывает на запрос верификации домена. Сетевой проверки домена Inspector не выполняет.

Платформенные точки интеграции и границы согласия описаны в документации Apple по [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace), [AVFoundation](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media), [UserNotifications](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications), [LocalAuthentication](https://developer.apple.com/documentation/localauthentication) и [Keychain Services](https://developer.apple.com/documentation/security/keychain-services). Эти документы не подтверждают наличие соответствующих каналов в apksim.

<!-- section: 0-2-2-java-platform-identity -->
## Дополнение 0.2.2 · идентификация платформы Java

На синтетическом HostProbe гостевой код получил os.name=Darwin, os.arch=arm64, java.vm.name=Dalvik, Android ABI arm64-v8a и результат System.mapLibraryName("jnidispatch") равный libjnidispatch.so. В независимом логе загрузчик искал com/sun/jna/darwin-arm64/libjnidispatch.so. В справке run не обнаружено параметра изменения Java-свойства. Для согласованного поведения гостевого окружения требуется проверка на уровне движка. Статус REQUIRES_ENGINE_EXTENSION. Подмена библиотек и модификация APK не применялись.

<!-- section: 0-3-0-playback-and-web -->
## Дополнение 0.3.0 · воспроизведение и веб

| Действие | Android API | API macOS | Статус | apksim и результат | Где реализовать и что проверить | Разрешение и риск | Linux |
|---|---|---|---|---|---|---|---|
| Локальное видео и звук | VideoView, MediaPlayer, AudioTrack | AVKit, AVFoundation | PARTIAL_SUPPORT | PCM через SDL/CoreAudio работает, на нашем MP4 MediaPlayer вернул -1010 | Менеджер проиграл тот же MP4 отдельно. Для улучшения декодирования внутри гостя нужен движок | Только выбранный файл, недоверенные форматы, громкость | GStreamer |
| Встроенный веб-просмотр | android.webkit.WebView | WKWebView | PARTIAL_SUPPORT | Chromium WebView 145.0.7632.218 отрисовал локальный HTML | WebKit менеджера проверен отдельно. Перенос Intent и cookies отсутствует | Ввод URL вручную, временный контекст, внешние сайты получают сетевые данные | WebKitGTK |

Владелец подтвердил ручной ввод русского и английского текста в тестовом APK. Язык оболочки теперь можно переключать независимо от языка Android. Плеер использует [AVPlayerView](https://developer.apple.com/documentation/avkit/avplayerview). Браузер использует [временное хранилище WebKit](https://developer.apple.com/documentation/webkit/wkwebsitedatastore/nonpersistent%28%29) и [WKUIDelegate](https://developer.apple.com/documentation/webkit/wkuidelegate).
