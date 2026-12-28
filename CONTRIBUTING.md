# Contributing · Участие в проекте

Search [Issues](https://github.com/PNFoundry/DroidSimManager/issues) before opening a bug, regression or feature request. Include steps, versions and a minimal synthetic example. For vulnerabilities use [private disclosure](SECURITY.md).

Build on Apple Silicon with a recent Swift toolchain. Run `scripts/test.sh` and `scripts/build.sh`. Engine changes also need `scripts/test.sh --integration` on a dedicated test Mac with the SDK installed. Keep CLI flags inside Engine, translate UI strings and cover negative cases. Do not select default ADB devices, install dependencies silently or upload user data. Describe observed results separately from mocks in your pull request. Contributions are under Apache-2.0.

Проверьте открытые Issues. Укажите версии и шаги для воспроизведения на синтетических данных. Об уязвимостях сообщайте приватно. Перед Pull Request запустите тесты и сборку по инструкции выше. При изменениях движка проверьте интеграцию на тестовом Mac. Поддерживайте обе локализации. Не добавляйте личные данные, ключи, APK и сторонние бинарные файлы. Условия лицензии — Apache-2.0.
