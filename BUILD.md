# Build · Сборка

[Desktop and server dependencies](docs/en/BUILD.md) · [Android toolchain](docs/en/ANDROID_BUILD.md) · [Tests](docs/en/DEVELOPMENT.md)

[Зависимости клиента и сервера](docs/ru/BUILD.md) · [Подготовка Android](docs/ru/ANDROID_BUILD.md) · [Тесты](docs/ru/DEVELOPMENT.md)

After installing the dependencies, run the command for your target from the repository root. Each client script builds its own support libraries.

Установите зависимости по инструкции выше и выберите команду для своей платформы. Запускайте из корня репозитория. Скрипты клиента сами собирают внутренние библиотеки.

| Target · Платформа | Command · Команда |
| --- | --- |
| Linux Debug | `./client/build_debug.sh --home-path "$HOME"` |
| Linux Release | `./client/build_release.sh --home-path "$HOME"` |
| Linux AppImage | `./client/build_appimage_release.sh` |
| Windows x64 | `client\build_windows_release.bat` |
| macOS Apple Silicon | `./client/build_macos_release.sh` |
| Android Debug | `./client/build_android_debug.sh --home-path "$HOME"` |
| Android Release | `./client/build_android_release.sh --home-path "$HOME"` |
| Linux Server AMD64 · Go ≥ 1.22.2 | `./server/build_linux_release.sh` |
| Linux Server ARM64 · Go ≥ 1.22.2 | `GOARCH=arm64 ./server/build_linux_release.sh` |

[Install a prebuilt server](docs/en/SELF_HOSTING.md) · [Установить готовый сервер](docs/ru/SELF_HOSTING.md)
