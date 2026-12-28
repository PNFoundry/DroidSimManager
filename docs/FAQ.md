# FAQ · Частые вопросы

### Manager will not open / Менеджер не открывается

Confirm Apple Silicon, macOS version, download source and checksum. Copy the application to Applications before launching. Ad hoc builds may be blocked. Follow [Apple’s guidance](https://support.apple.com/102445) for a trusted build. Stop on malware or damage warnings. Keep Gatekeeper enabled.

Проверьте чип, версию macOS, источник и контрольную сумму. Скопируйте приложение в «Программы». Для доверенной сборки с локальной подписью см. [инструкцию Apple](https://support.apple.com/ru-ru/102445). При предупреждении о повреждении или вредоносном ПО остановитесь. Не отключайте Gatekeeper.

Read-only checks for the installed copy / Проверки установленной копии без изменения настроек

```sh
sw_vers
uname -m
codesign --verify --deep --strict --verbose=2 "/Applications/PN DroidSim Manager.app"
spctl --assess --type execute --verbose=4 "/Applications/PN DroidSim Manager.app"
```

A policy rejection alone cannot identify the cause of an individual launch failure. Redact paths before sending output. Отказ политики сам по себе не доказывает причину конкретного сбоя. Перед отправкой скройте личные пути.

### Why does an APK fail? / Почему APK не запускается?

Try a standalone APK with a launcher Activity. Split packages, native libraries and missing Android services can block startup. See [compatibility](COMPATIBILITY.md). For Phone fullscreen crashes try a fixed window or Foldable.

Проверьте одиночный APK со стартовой Activity. Запуску могут помешать раздельные пакеты, нативные библиотеки и отсутствующие сервисы Android. При вылете Phone в полном экране попробуйте фиксированное окно или Foldable.

### Can I clear history safely? / Что удаляет очистка истории?

Clearing launch reports preserves observations and instance data. A reset erases the entire selected instance. Очистка истории сохраняет наблюдения и данные экземпляров. Сброс полностью удаляет данные выбранного экземпляра.

### Does the agent see everything? / Что доступно агенту?

MCP starts disabled. Only approve synthetic tests. Control can expose screens and text. Log access needs a separate grant. MCP выключен по умолчанию. Выбирайте только синтетические тесты. Управление открывает доступ к экрану и тексту. Журналы требуют отдельного разрешения. [MCP](MCP.md)
