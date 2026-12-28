# Техническое исследование · 19 декабря 2026 года

[English](../en/TECHNICAL_RESEARCH.md) · **Русский** · [Оглавление](README.md) · [Главная](../../README.ru.md) <!-- docs-nav -->

Проверки относятся к одному Mac с Apple Silicon. VERIFIED означает прямое наблюдение, DOCUMENTED — локальную справку или источник. PARTIAL и UNVERIFIED отмечают пробелы в проверке. UNSUPPORTED означает подтверждённое отсутствие поддержки.

<!-- section: environment -->
## Среда

- VERIFIED macOS 27.2.1 (26B131), Darwin arm64, рендерер определил Apple M4. CLT 27.2.0.0.1792721180 в `/Library/Developer/CommandLineTools`, Swift 6.4.2 через /usr/bin/swift. На этом Mac полный Xcode не потребовался.
- VERIFIED /opt/homebrew/bin/{brew,android,adb} указывают на Homebrew 7.0.21, Android CLI 1.1.17205650 и ADB 1.0.41 (36.0.2-14143358). Android находится в /opt/homebrew/Caskroom/android-cli/1.1.17205650/. SDK в ~/Library/Android/sdk включает platforms/android-36, build-tools/35.0.0 и 36.1.0 (aapt2, d8, apksigner). При отсутствии стандартной Java через java_home подошёл JBR из /Applications/Android Studio.app/Contents/jbr/Contents/Home.
- VERIFIED пакет ~/.android/cli/packs/1.1.17205650/apksim/bin/apksim не поддерживает прямой запуск. В lib/apksim есть host/bin/apksim_engine, config/profiles, sysroot и licenses/SDL2-LICENSE.txt. Упомянутая в справке инструкция Markdown там не найдена. Версия через CLI — droidsim 0.1.0-bazel, Android 17 API 37. В справке на Mac также присутствует заголовок Linux.
- VERIFIED для CLI нужна запись в ~/.android/cli/bundles/lock. При запуске из Finder требуются ANDROID_CLI_APKSIM=1 и явные пути. Менеджер задаёт PATH и --no-metrics без чтения настроек оболочки.

<!-- section: engine-contract -->
## Контракт движка

Команды ниже дополняют `ANDROID_CLI_APKSIM=1 android --no-metrics apksim --`. Использованы --help и help COMMAND.

|Статус|Аргументы или тема|Наблюдение|
|---|---|---|
|VERIFIED|version, profiles --names|auto, foldable, phone, phone-small, tablet, tv, wear. Профиль определяет конфигурацию устройства и дисплея.|
|VERIFIED|install --instance X APK, list --instance X --json, run PACKAGE --instance X, uninstall --instance X PACKAGE|Установка и удаление возвращают Success. В списке есть packageName, versionCode и sourceApk, в stderr предупреждения ART.|
|VERIFIED|APK --instance X --profile phone --window|Окно SDL на Cocoa/Metal, первый кадр, RESUMED и pong. Запуск без окна тоже прошёл.|
|VERIFIED|instances, path X, reset X|~/.apksim/run/X. Параллельные счётчики 2 и 1. Сброшен только одноразовый экземпляр.|
|DOCUMENTED|Смена APK|Изменение SHA-256 вызывает переустановку с сохранением данных. Для понижения версии нужен install -d. Смена подписи и миграции не проверены. --fresh стирает состояние и не используется.|
|VERIFIED|ctl X ping / help / window / quit|Получены геометрия, рендерер и счётчики. quit завершил сеанс штатно. Отслеживаются конкретный процесс, вывод и код выхода.|
|PARTIAL|Встраивание|Открытого интерфейса встраивания нет. Используются окно движка и команды CLI без переподчинения окон другого процесса.|
|VERIFIED|logcat X -t 300 -f, rotate X right, screenshot X FILE, input X state|Отслеживался PNCounter. Поворот изменил 1080×2400 на 2400×1080. Получен PNG и статус фокуса.|
|DOCUMENTED|input X tap x y, ctl X resize W H, am --instance X start -n pkg/.Activity|Публичные команды. am force-stop не вызывает штатные события жизненного цикла.|
|VERIFIED|dumpsys --instance X activity activities|Видна активная тестовая задача.|
|VERIFIED|adbd --instance X --port N --no-register|После запуска GUI lsof показал 127.0.0.1:49187. После adb connect запрос с явным -s 127.0.0.1:49187 shell getprop ro.droidsim вернул 1. dumpsys показал Activity. adb logcat -d совпал с нативным журналом. Отключался только этот адрес.|
|UNSUPPORTED|Интерактивная оболочка|Ответ «no interactive shell». В консоли доступны отдельные операции.|
|PARTIAL|Владелец порта|Резервирование loopback на порту 0 завершается до запуска. Возможна гонка. Проверяем группу и адрес до соединения и команд. Если проверка не прошла, отказываем. Выбор адреса привязки не описан.|
|VERIFIED|Ошибочные APK|Повреждённый ZIP, синтетическая запись только для x86 и отсутствие MAIN дали код 2. Сбой 1, ANR 3, обычный выход 0.|
|DOCUMENTED|Параметры запуска|--scale F, dp или auto. --activity NAME задаёт компонент. --system-bars имитирует панели. --timeout SEC даёт код 124. --debug[=suspend] использует JDWP на loopback. --trace-services выводит вызовы. --anr-timeout SEC по умолчанию 5. --renderer auto/gpu/software, --audio auto/host/null. --deny-permissions принимает необязательный список. По умолчанию разрешения могут выдаваться автоматически.|
|PARTIAL|Метаданные|aapt2 dump badging вернул имя, версию, пакет, минимальный API и точку входа. Native-code бывает пропущен. Для растровых ресурсов доступен unzip -p. Адаптивному XML нужен запасной вариант.|
|UNVERIFIED|Split, APKS, XAPK|Справка не содержит синтаксиса многофайловой установки. Используйте отдельные APK на Java или с поддержкой arm64.|
|PARTIAL|Сеть|PID движка виден в ps и логе привязки и отличается от родителя CLI. lsof -nP -a -p PID -i показывает сокеты процесса. Для nettop нужно проверить привязку счётчиков и разрешения. Тест не создавал трафик. Инспектора и статистики нет.|
|UNVERIFIED|Прокси|mitmproxy, Charles и Proxyman требуют поддержки приложения или согласия на прокси и доверие HTTPS. Wireshark требует прав и определения источника трафика. Перехват, настройка прокси и изменения сертификатов, доверия или pinning не проводились.|

<!-- section: sources-and-license-assessment -->
## Источники и оценка лицензий

[Инструкция Android CLI](https://developer.android.com/cli) описывает Homebrew tap. [Независимая статья](https://gist.github.com/tajchert/ccc05e87d94c3ab19b3e986afd504d0a) помогла найти пакет и проверить ADB. Её замеры не относятся к этому Mac. Рецепт обновления проверен частично. При исследовании пакет не устанавливался и CLI не обновлялся.

DOCUMENTED [Соглашение Android SDK](https://developer.android.com/studio/terms), особенно разделы 2, 3.1–3.8, ограничивает использование и распространение SDK, сохраняет права и отдельно рассматривает компоненты с открытой лицензией. UNVERIFIED применимость конкретных условий к экспериментальному пакету CLI и коммерческому распространению требует проверки. См. [уведомления](../../THIRD_PARTY_NOTICES.md).
