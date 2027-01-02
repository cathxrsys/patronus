# Сборка из исходников

[Patronus](../../README.md) · [English](../en/BUILD.md)

Для Android есть [отдельная инструкция](ANDROID_BUILD.md). Версия Qt 6.9.3 приведена для примера. На Linux скрипты выбирают самый новый комплект `gcc_64` в `QT_ROOT`. Для выбора конкретного комплекта задайте `QT_GCC_DIR`. Нужны приватные заголовки Qt SQL той же версии. [Сборка SQLCipher](../../client/third_party/sqlcipher/README.md).

## Установщик macOS для Apple Silicon

Из корня репозитория запустите команду в оболочке arm64. Понадобятся инструменты командной строки Xcode, CMake, Ninja, pkg-config, Qt 6 с qmake и macdeployqt, OpenSSL, liboqs, libsodium, spdlog, fmt, nlohmann-json, Opus и OpenH264. Используйте инструменты и библиотеки одной версии Qt. Скрипт сам собирает corecrypto и doubleratchet.

```bash
./client/build_macos_release.sh
```

Для записи видеокружков нужен модуль FFmpeg из Qt Multimedia. Он принимает [кадры камеры](https://doc.qt.io/qt-6/qvideoframeinput.html) и записывает их в [зашифрованное устройство вывода](https://doc.qt.io/qt-6/qmediarecorder.html#setOutputDevice). Если в Qt 6.10.1 из Homebrew нет этого модуля, CMake при первой сборке загружает официальный архив Qt Multimedia, проверяет SHA-256 и добавляет модуль с библиотеками в приложение. Системная установка Qt остаётся без изменений. Для других версий используйте комплект Qt с модулем FFmpeg.

Готовый пакет — `client/artifacts/macos/release/patronus-macos-arm64.pkg`. Установщик размещает приложение в `/Applications/Patronus.app`. Профиль хранится в `~/Library/Application Support/patronus/PatronusData` отдельно от переносимых профилей. Минимальная версия macOS зависит от целевой версии сборки и библиотек внутри пакета.

По умолчанию приложение получает локальную подпись ad hoc, а установщик остаётся без подписи. Для подписи укажите в `MACOS_APP_IDENTITY` и `MACOS_INSTALLER_IDENTITY` имена соответствующих сертификатов из Связки ключей. Скрипт не выполняет нотариальную проверку Apple. Журнал упаковки Qt находится в `client/build-macos-release/macdeployqt.log`.

## Сервер для Linux

Запустите из корня репозитория с Go 1.22.2 или новее. Первая команда собирает бинарник для x86-64, вторая — для ARM64. Обе команды работают на macOS и Linux.

```bash
./server/build_linux_release.sh
GOARCH=arm64 ./server/build_linux_release.sh
```

Результаты находятся в `server/artifacts/linux/release/patronus-server-linux-{amd64,arm64}`. После скачивания дайте файлу право на запуск через `chmod +x`. PostgreSQL и TLS настраиваются отдельно.

[Установка и запуск сервера](SELF_HOSTING.md) · [Публикация релиза](UPDATES.md)

## Сборка десктопного клиента на Linux

Это основной сценарий, если вы хотите собрать и запускать десктопный клиент локально на своей Linux-машине.

### 1. Установите Qt 6.9.3 в `~/Qt`

Используйте официальный Qt Online Installer.

Полезные ссылки:

1. [Qt](https://www.qt.io/download-open-source)
2. [Qt Online Installer](https://www.qt.io/download-qt-installer-oss)
3. [Qt documentation](https://doc.qt.io/qt-6/get-and-install-qt.html)

Установите Qt `6.9.3` в стандартный каталог:

```text
~/Qt/6.9.3/gcc_64
```

В Qt Online Installer поставьте как минимум:

1. `Qt 6.9.3 -> Desktop gcc 64-bit`
2. `Linguist Tools`
3. Qt-модули, которые нужны клиенту: `Core`, `Gui`, `Network`, `Qml`, `Quick`, `Sql`, `WebSockets`, `Concurrent`, `Multimedia`, `Widgets`, `Svg`, `ShaderTools`, `DBus`, `Qt Image Formats` (WebP)

Проверить установку можно так:

```bash
ls "$HOME/Qt/6.9.3/gcc_64/lib/cmake/Qt6/qt.toolchain.cmake"
ls "$HOME/Qt/6.9.3/gcc_64/lib/cmake/Qt6LinguistTools/Qt6LinguistToolsConfig.cmake"
```

### 2. Установите системные зависимости

```bash
sudo apt install build-essential git cmake ninja-build pkg-config \
	libopus-dev libopenh264-dev libfmt-dev libsodium-dev libspdlog-dev libssl-dev \
	nlohmann-json3-dev ffmpeg
```

### 3. Установите `liboqs`

```bash
cd /tmp
git clone https://github.com/open-quantum-safe/liboqs.git
cd liboqs

mkdir build && cd build
cmake -DBUILD_SHARED_LIBS=ON ..
make -j"$(nproc)"
sudo make install
sudo ldconfig
```

Скрипты сами собирают `corecrypto` и `doubleratchet`.

### 4. Соберите десктопный клиент

```bash
cd /path/to/patronus/client
./build_debug.sh --home-path "$HOME"
```

Если Qt установлен не в `~/Qt`, можно явно переопределить `QT_ROOT`:

```bash
cd /path/to/patronus/client
QT_ROOT=/opt/Qt ./build_debug.sh --home-path "$HOME"
```

Точка входа для release-сборки:

```bash
cd /path/to/patronus/client
./build_release.sh --home-path "$HOME"
```

### 5. Результат

После успешной debug-сборки десктопный бинарник находится по пути `client/build-debug/patronus`.

После успешной release-сборки десктопный бинарник находится по пути `client/build-release/patronus`.

## Сборка переносимого AppImage для Linux

Этот сценарий нужен, если вы хотите получить переносимый AppImage для Linux-систем.

### 1. Установите инструменты и пакеты для AppImage

Инструмент упаковки AppImage скачивается автоматически внутри `client/build_appimage_release.sh` или `client/build_appimage_debug.sh`, поэтому вручную скачивать `linuxdeploy` и Qt plugin не нужно.

```bash
sudo apt install desktop-file-utils libfuse2 patchelf wget ffmpeg
```

### 2. Запустите сборку AppImage

```bash
cd /path/to/patronus/client
./build_appimage_release.sh
```

Для debug AppImage используйте:

```bash
cd /path/to/patronus/client
./build_appimage_debug.sh
```

Скрипт сам пересобирает:

1. `corecrypto`
2. `doubleratchet`
3. десктопный клиент
4. итоговый AppImage bundle

### 3. Результат

Итоговый переносимый файл:

```text
client/artifacts/appimage/release/patronus-x86_64.AppImage
client/artifacts/appimage/debug/patronus-debug-x86_64.AppImage
```

При запуске через AppImage клиент хранит свои рабочие данные в каталоге `PatronusData/`, который создаётся рядом с самим AppImage.

Если AppImage не запускается обычным способом, можно вручную запустить распакованный bundle:

```bash
./patronus-x86_64.AppImage --appimage-extract
cd squashfs-root
./AppRun
```

## Сборка переносимого Windows `.exe`

Этот сценарий нужен, если вы хотите получить переносимую Windows `.exe` сборку.

### 1. Установите Windows toolchain

Установите:

1. Microsoft Visual Studio.
2. MSVC toolsets `v145` и `v141`.
3. CMake.
4. Git.
5. Python.
6. Strawberry Perl, если он понадобится при конфигурации Qt. В рабочем workflow он отмечен как необязательный.

### 2. Соберите и установите статический Qt 6.9.3

Скачайте `qt-everywhere-src-6.9.3`, затем сконфигурируйте, соберите и установите его как статическую Qt-сборку.

Пример команд:

```bat
C:\qt-everywhere-src-6.9.3\configure.bat -release -static -static-runtime -opensource -confirm-license -platform win32-msvc -qt-zlib -qt-libpng -qt-libjpeg -nomake examples -nomake tests -prefix "C:\Qt\6.9.3-static"

ninja
ninja install
```

В этом workflow ожидается такой install prefix:

```text
C:\Qt\6.9.3-static
```

### 3. Установите зависимости через `vcpkg`

```bat
.\vcpkg install libsodium:x64-windows-static openh264:x64-windows-static opus:x64-windows-static spdlog:x64-windows-static fmt:x64-windows-static openssl:x64-windows-static nlohmann-json:x64-windows-static
```

### 4. Соберите и установите `liboqs`

```bat
git clone https://github.com/open-quantum-safe/liboqs.git C:\liboqs

cd C:\liboqs
mkdir build && cd build
cmake -G "Visual Studio 18 2026" -A x64 -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=C:/liboqs_static ..

cmake --build . --config Release --parallel
cmake --install .
```

### 5. Запустите Windows release build script

```bat
cd \path\to\patronus\client
build_windows_release.bat
```

Именно этот скрипт является точкой входа для workflow сборки переносимого Windows release в репозитории.

Для отладочной сборки запустите `build_windows_debug.bat`. Результат релизной сборки Windows — `client/artifacts/windows/release/patronus.exe`.

## Дополнительные инструменты

Для отдельной сборки библиотек и `certgen` выполните команды из корня. Утилита создаёт идентификатор и `certificate.json`. Для TLS сервера она не подходит.

```bash
for component in corecrypto doubleratchet certgen; do
    cmake -S "$component" -B "$component/build" -G Ninja
    cmake --build "$component/build" --parallel
done
```
