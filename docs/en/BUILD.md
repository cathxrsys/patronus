# Building from source

[Patronus](../../README.md) · [Русский](../ru/BUILD.md)

See the [Android guide](ANDROID_BUILD.md) for mobile builds. Qt 6.9.3 is an example. On Linux the scripts select the newest `gcc_64` kit under `QT_ROOT`. Set `QT_GCC_DIR` to choose one. Install matching Qt SQL private headers for the [bundled SQLCipher driver](../../client/third_party/sqlcipher/README.md).

## macOS Apple Silicon installer

Run from the repository root in an arm64 shell. Install the Xcode command line tools, CMake, Ninja, pkg-config, Qt 6 with qmake and macdeployqt, OpenSSL, liboqs, libsodium, spdlog, fmt, nlohmann-json, Opus and OpenH264. Use matching Qt tools and libraries. The build includes corecrypto and doubleratchet.

```bash
./client/build_macos_release.sh
```

Video notes require the Qt Multimedia FFmpeg plugin for [custom video frames](https://doc.qt.io/qt-6/qvideoframeinput.html) and [recording to an encrypted device](https://doc.qt.io/qt-6/qmediarecorder.html#setOutputDevice). If Homebrew Qt 6.10.1 lacks that plugin, CMake downloads the official Qt Multimedia archive on the first build, checks its SHA-256 and bundles the plugin and its libraries with the app. The system Qt installation stays unchanged. For other versions, use a Qt kit with the FFmpeg plugin.

The output is `client/artifacts/macos/release/patronus-macos-arm64.pkg`. Installer places the app in `/Applications/Patronus.app`. Its profile lives in `~/Library/Application Support/patronus/PatronusData`. Portable profiles are separate. The minimum macOS version depends on the SDK target and bundled libraries.

By default the app is ad hoc signed and the package is unsigned. Set `MACOS_APP_IDENTITY` and `MACOS_INSTALLER_IDENTITY` to the respective signing identities in your keychain. The script does not notarize releases. Review `client/build-macos-release/macdeployqt.log` for deployment diagnostics.

## Linux server

Run from the repository root with Go 1.22.2 or newer installed. The first command builds for x86-64, the second for ARM64. Both work on macOS and Linux.

```bash
./server/build_linux_release.sh
GOARCH=arm64 ./server/build_linux_release.sh
```

The standalone binaries are in `server/artifacts/linux/release/patronus-server-linux-{amd64,arm64}`. After downloading a binary, run `chmod +x` on it. Configure PostgreSQL and TLS separately.

[Server deployment](SELF_HOSTING.md) · [Publishing a release](UPDATES.md)

## Linux Desktop Build

This is the normal workflow if you want to run the desktop client on your own Linux machine.

### 1. Install Qt 6.9.3 into `~/Qt`

Use the official Qt Online Installer.

Download pages:

1. [Qt](https://www.qt.io/download-open-source)
2. [Qt Online Installer](https://www.qt.io/download-qt-installer-oss)
3. [Qt documentation](https://doc.qt.io/qt-6/get-and-install-qt.html)

Install Qt `6.9.3` under `~/Qt` and make sure the desktop kit is present at:

```text
~/Qt/6.9.3/gcc_64
```

In the Qt Online Installer, install at least:

1. `Qt 6.9.3 -> Desktop gcc 64-bit`
2. `Linguist Tools`
3. The Qt modules required by this client: `Core`, `Gui`, `Network`, `Qml`, `Quick`, `Sql`, `WebSockets`, `Concurrent`, `Multimedia`, `Widgets`, `Svg`, `ShaderTools`, `DBus`, `Qt Image Formats` (WebP)

You can verify the installation like this:

```bash
ls "$HOME/Qt/6.9.3/gcc_64/lib/cmake/Qt6/qt.toolchain.cmake"
ls "$HOME/Qt/6.9.3/gcc_64/lib/cmake/Qt6LinguistTools/Qt6LinguistToolsConfig.cmake"
```

### 2. Install Linux build dependencies

```bash
sudo apt install build-essential git cmake ninja-build pkg-config \
	libopus-dev libopenh264-dev libfmt-dev libsodium-dev libspdlog-dev libssl-dev \
	nlohmann-json3-dev ffmpeg
```

### 3. Install `liboqs`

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

The scripts build `corecrypto` and `doubleratchet` automatically.

### 4. Build the desktop client

```bash
cd /path/to/patronus/client
./build_debug.sh --home-path "$HOME"
```

If Qt is installed somewhere other than `~/Qt`, override `QT_ROOT` explicitly:

```bash
cd /path/to/patronus/client
QT_ROOT=/opt/Qt ./build_debug.sh --home-path "$HOME"
```

The release build entry point is:

```bash
cd /path/to/patronus/client
./build_release.sh --home-path "$HOME"
```

### 5. Result

After a successful debug build, the desktop binary is created as `client/build-debug/patronus`.

After a successful release build, the desktop binary is created as `client/build-release/patronus`.

## Linux Portable AppImage Build

Use this workflow if you want a portable Linux AppImage.

### 1. Install AppImage tooling and system packages

The AppImage packaging tool is downloaded automatically inside `client/build_appimage_release.sh` or `client/build_appimage_debug.sh`, so you do not need to download `linuxdeploy` or any Qt plugin manually.

```bash
sudo apt install desktop-file-utils libfuse2 patchelf wget ffmpeg
```

### 2. Run the AppImage build script

```bash
cd /path/to/patronus/client
./build_appimage_release.sh
```

If you need a debug AppImage instead, run:

```bash
cd /path/to/patronus/client
./build_appimage_debug.sh
```

This script rebuilds:

1. `corecrypto`
2. `doubleratchet`
3. the desktop client itself
4. the final AppImage bundle

### 3. Result

The resulting portable artifact is:

```text
client/artifacts/appimage/release/patronus-x86_64.AppImage
client/artifacts/appimage/debug/patronus-debug-x86_64.AppImage
```

When launched as AppImage, the client stores its working data in a `PatronusData/` directory located next to the AppImage itself.

If the AppImage does not start normally, you can run the extracted bundle manually:

```bash
./patronus-x86_64.AppImage --appimage-extract
cd squashfs-root
./AppRun
```

## Windows Portable EXE Build

Use this workflow if you want a portable Windows `.exe` build.

### 1. Install the required Windows toolchain

Install:

1. Microsoft Visual Studio.
2. MSVC toolsets `v145` and `v141`.
3. CMake.
4. Git.
5. Python.
6. Strawberry Perl if Qt configuration asks for it. In the workflow note it is optional.

### 2. Build and install static Qt 6.9.3

Download `qt-everywhere-src-6.9.3`, then configure, build, and install it as a static Qt distribution.

Example commands:

```bat
C:\qt-everywhere-src-6.9.3\configure.bat -release -static -static-runtime -opensource -confirm-license -platform win32-msvc -qt-zlib -qt-libpng -qt-libjpeg -nomake examples -nomake tests -prefix "C:\Qt\6.9.3-static"

ninja
ninja install
```

The expected install prefix in this workflow is:

```text
C:\Qt\6.9.3-static
```

### 3. Install third-party dependencies with `vcpkg`

```bat
.\vcpkg install libsodium:x64-windows-static openh264:x64-windows-static opus:x64-windows-static spdlog:x64-windows-static fmt:x64-windows-static openssl:x64-windows-static nlohmann-json:x64-windows-static
```

### 4. Build and install `liboqs`

```bat
git clone https://github.com/open-quantum-safe/liboqs.git C:\liboqs

cd C:\liboqs
mkdir build && cd build
cmake -G "Visual Studio 18 2026" -A x64 -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=C:/liboqs_static ..

cmake --build . --config Release --parallel
cmake --install .
```

### 5. Run the Windows release build script

```bat
cd \path\to\patronus\client
build_windows_release.bat
```

This script is the repository entry point for the Windows portable release workflow.

The debug counterpart is:

```bat
build_windows_debug.bat
```

Windows output is `client/artifacts/windows/release/patronus.exe`.

## Optional tools

To build the libraries and `certgen` separately, run these commands from the root. The tool creates an identity and `certificate.json`. Server TLS uses separate certificates.

```bash
for component in corecrypto doubleratchet certgen; do
    cmake -S "$component" -B "$component/build" -G Ninja
    cmake --build "$component/build" --parallel
done
```
