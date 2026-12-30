# Concise Build Checklist

## macOS Apple Silicon installer

Run from the repository root in an arm64 shell. Install the Xcode command line tools, CMake, Ninja, pkg-config, Qt 6 with qmake and macdeployqt, OpenSSL, liboqs, libsodium, spdlog, fmt, nlohmann-json, Opus and OpenH264. Use matching Qt tools and libraries. The build includes corecrypto and doubleratchet.

```bash
./client/build_macos_release.sh
```

The output is `client/artifacts/macos/release/patronus-macos-arm64.pkg`. Installer places the app in `/Applications/Patronus.app`. Its profile lives in `~/Library/Application Support/patronus/PatronusData`. Portable profiles are separate. The minimum macOS version depends on the SDK target and bundled libraries.

By default the app is ad hoc signed and the package is unsigned. Set `MACOS_APP_IDENTITY` and `MACOS_INSTALLER_IDENTITY` to the respective signing identities in your keychain. The script does not notarize releases. Review `client/build-macos-release/macdeployqt.log` for deployment diagnostics.

## Linux server

Run from the repository root with Go installed. The first command builds for x86-64, the second for ARM64. Both work on macOS and Linux.

```bash
./server/build_linux_release.sh
GOARCH=arm64 ./server/build_linux_release.sh
```

The standalone binaries are in `server/artifacts/linux/release/patronus-server-linux-{amd64,arm64}`. After downloading a binary, run `chmod +x` on it. Configure PostgreSQL and TLS separately. Use `--server-linux` in `make_update.py` for the chosen server binary, `--linux` for the client AppImage and `--macos` for the installer.

## Linux Build

1. Install Qt 6.9.3 via Qt Online Installer into `~/Qt`.
2. Install system dependencies:

```bash
sudo apt install cmake pkg-config libopus-dev libopenh264-dev libsodium-dev libspdlog-dev libssl-dev nlohmann-json3-dev ffmpeg
```

3. Install `liboqs`.

### Clone the repository

```bash
cd /tmp
git clone https://github.com/open-quantum-safe/liboqs.git
cd liboqs
```

### Build and install

```bash
mkdir build && cd build
cmake -DBUILD_SHARED_LIBS=ON ..
make -j$(nproc)
sudo make install
```

### Update library cache

```bash
sudo ldconfig
```

4. Build the `corecrypto/` and `doubleratchet/` libraries.
5. Run `client/build_debug.sh` for a debug build or `client/build_release.sh` for a release build.

## Linux Portable AppImage Build

1. Install packages:

```bash
sudo apt install desktop-file-utils libfuse2 patchelf ffmpeg
```

2. Run:

```bash
./build_appimage_release.sh
```

For a debug AppImage, run:

```bash
./build_appimage_debug.sh
```

If the AppImage does not start normally, you can launch the extracted bundle manually:

```bash
./patronus-x86_64.AppImage --appimage-extract
cd squashfs-root
./AppRun
```

## Windows `.exe` Build

1. Install Microsoft Visual Studio and MSVC toolsets `v145` and `v141`.
2. Install CMake, Git, Python, and Strawberry Perl if needed.
3. Download `qt-everywhere-src-6.9.3`, then build and install Qt.

```bat
C:\qt-everywhere-src-6.9.3\configure.bat -release -static -static-runtime -opensource -confirm-license -platform win32-msvc -qt-zlib -qt-libpng -qt-libjpeg -nomake examples -nomake tests -prefix "C:\Qt\6.9.3-static"
ninja
ninja install
```

4. Install dependencies via `vcpkg`:

```bat
.\vcpkg install libsodium:x64-windows-static openh264:x64-windows-static opus:x64-windows-static spdlog:x64-windows-static fmt:x64-windows-static openssl:x64-windows-static nlohmann-json:x64-windows-static
```

5. Install `liboqs`:

```bat
git clone https://github.com/open-quantum-safe/liboqs.git C:\liboqs

cd C:\liboqs
mkdir build && cd build
cmake -G "Visual Studio 18 2026" -A x64 -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=C:/liboqs_static ..

cmake --build . --config Release --parallel
cmake --install .
```

6. Run `build_windows_release.bat` for release or `build_windows_debug.bat` for debug.

# Сжатый чеклист по сборке

## Установщик macOS для Apple Silicon

Из корня репозитория запустите команду в оболочке arm64. Понадобятся инструменты командной строки Xcode, CMake, Ninja, pkg-config, Qt 6 с qmake и macdeployqt, OpenSSL, liboqs, libsodium, spdlog, fmt, nlohmann-json, Opus и OpenH264. Используйте инструменты и библиотеки одной версии Qt. Скрипт сам собирает corecrypto и doubleratchet.

```bash
./client/build_macos_release.sh
```

Готовый пакет — `client/artifacts/macos/release/patronus-macos-arm64.pkg`. Установщик размещает приложение в `/Applications/Patronus.app`. Профиль хранится в `~/Library/Application Support/patronus/PatronusData` отдельно от переносимых профилей. Минимальная версия macOS зависит от целевой версии сборки и библиотек внутри пакета.

По умолчанию приложение получает локальную подпись ad hoc, а установщик остаётся без подписи. Для подписи укажите в `MACOS_APP_IDENTITY` и `MACOS_INSTALLER_IDENTITY` имена соответствующих сертификатов из Связки ключей. Скрипт не выполняет нотариальную проверку Apple. Журнал упаковки Qt находится в `client/build-macos-release/macdeployqt.log`.

## Сервер для Linux

Запустите из корня репозитория с установленным Go. Первая команда собирает бинарник для x86-64, вторая — для ARM64. Обе команды работают на macOS и Linux.

```bash
./server/build_linux_release.sh
GOARCH=arm64 ./server/build_linux_release.sh
```

Результаты находятся в `server/artifacts/linux/release/patronus-server-linux-{amd64,arm64}`. После скачивания дайте файлу право на запуск через `chmod +x`. PostgreSQL и TLS настраиваются отдельно. В `make_update.py` укажите выбранный бинарник сервера через `--server-linux`, клиентский AppImage через `--linux`, а установщик для Mac через `--macos`.

## Сборка на Linux

1. Установите Qt 6.9.3 через Qt Online Installer в `~/Qt`.
2. Установите системные зависимости:

```bash
sudo apt install cmake pkg-config libopus-dev libopenh264-dev libsodium-dev libspdlog-dev libssl-dev nlohmann-json3-dev ffmpeg
```

3. Установите `liboqs`.

### Клонирование репозитория

```bash
cd /tmp
git clone https://github.com/open-quantum-safe/liboqs.git
cd liboqs
```

### Сборка и установка

```bash
mkdir build && cd build
cmake -DBUILD_SHARED_LIBS=ON ..
make -j$(nproc)
sudo make install
```

### Обновление кэша библиотек

```bash
sudo ldconfig
```

4. Соберите библиотеки `corecrypto/` и `doubleratchet/`.
5. Запустите `client/build_debug.sh` для debug-сборки или `client/build_release.sh` для release-сборки.

## Сборка переносимого AppImage для Linux

1. Установите пакеты:

```bash
sudo apt install desktop-file-utils libfuse2 patchelf ffmpeg
```

2. Запустите:

```bash
./build_appimage_release.sh
```

Для debug AppImage используйте:

```bash
./build_appimage_debug.sh
```

Если AppImage не запускается обычным способом, можно вручную запустить распакованный bundle:

```bash
./patronus-x86_64.AppImage --appimage-extract
cd squashfs-root
./AppRun
```

## Сборка Windows `.exe`

1. Установите Microsoft Visual Studio и MSVC toolsets `v145` и `v141`.
2. Установите CMake, Git, Python и Strawberry Perl при необходимости.
3. Скачайте `qt-everywhere-src-6.9.3`, затем соберите и установите Qt.

```bat
C:\qt-everywhere-src-6.9.3\configure.bat -release -static -static-runtime -opensource -confirm-license -platform win32-msvc -qt-zlib -qt-libpng -qt-libjpeg -nomake examples -nomake tests -prefix "C:\Qt\6.9.3-static"
ninja
ninja install
```

4. Установите зависимости через `vcpkg`:

```bat
.\vcpkg install libsodium:x64-windows-static openh264:x64-windows-static opus:x64-windows-static spdlog:x64-windows-static fmt:x64-windows-static openssl:x64-windows-static nlohmann-json:x64-windows-static
```

5. Установите `liboqs`:

```bat
git clone https://github.com/open-quantum-safe/liboqs.git C:\liboqs

cd C:\liboqs
mkdir build && cd build
cmake -G "Visual Studio 18 2026" -A x64 -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=C:/liboqs_static ..

cmake --build . --config Release --parallel
cmake --install .
```

6. Запустите `build_windows_release.bat` для release или `build_windows_debug.bat` для debug.