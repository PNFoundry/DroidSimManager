# Roadmap · План развития

## Before public beta · До публичной беты

- Reproduce independent first-launch failures on Apple Silicon. Verify signing, updates and rollback. Проверить отказы первого запуска, подпись, обновление и откат.
- Test both themes, centered empty screens, multiple expanded journal entries and Finder layout on different Macs. Проверить темы, центровку заглушек, раскрытие записей и оформление DMG на разных Mac.
- Check the installed MCP helper after an upgrade. Проверить путь MCP после обновления.
- Validate engine capabilities before enabling new tool versions. Проверять возможности движка при смене версий.

## Research · Исследования

No committed dates. Сроки не назначены.

- Compare [aglose/apksim](https://github.com/aglose/apksim) with the Google CLI runtime using synthetic fixtures. Сравнить два движка на тестовых APK.
- Study the [Megler community reports](https://megler-reports.github.io/) as a reference for opt-in, redacted compatibility reports. Изучить добровольную отправку обезличенных отчётов на примере [Megler](https://github.com/Computershik73/megler-w10m).
- Investigate an owner-only login pause that suspends agent control, screenshots, logs and UI inspection until explicit handback. Изучить ручной вход с приостановкой управления и наблюдения MCP до явного разрешения.
