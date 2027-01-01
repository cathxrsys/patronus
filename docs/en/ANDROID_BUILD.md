# Building for Android

[Patronus](../../README.md) · [Русский](../ru/ANDROID_BUILD.md)

## Android Build Notes

Start in the repository root on Linux.

1. `build_android_debug.sh` — Android development build and packaging.
2. `build_android_release.sh` — Android release build and packaging.
3. Both Android scripts require the `--home-path` argument.

Android client prerequisites expected by the scripts:

1. Qt 6 (e.g. 6.9.3) desktop host kit at `Qt/<version>/gcc_64`.
2. Qt 6 (e.g. 6.9.3) Android kit at `Qt/<version>/android_arm64_v8a`.
3. Android SDK.
4. Android NDK `27.2.12479018` or a compatible override.
5. Android platform `android-35` if you want `apk`, `aab`, or `both` packaging targets.
6. Prebuilt Android third-party libraries under `client/third_party/android/arm64-v8a/` including `libsodium`, `spdlog`, `fmt`, `opus`, OpenSSL, and `liboqs`.

## Prepare `client/third_party` For Android

The repository includes [SQLCipher sources](../../client/third_party/sqlcipher/README.md). Prepare the Android libraries under `client/third_party/android/` separately before running `build_android_debug.sh` or `build_android_release.sh`.

The scripts and CMake files expect this exact prefix layout for ABI `arm64-v8a`:

```text
client/third_party/android/arm64-v8a/
├── include/
│   ├── fmt/
│   ├── nlohmann/
│   ├── openssl/
│   ├── opus/
│   ├── oqs/
│   ├── sodium/
│   ├── sodium.h
│   └── spdlog/
└── lib/
		├── libcrypto.a
		├── libfmt.a
		├── libopus.a
		├── liboqs.a
		├── libsodium.a
		├── libspdlog.a
		├── libssl.a
		└── runtime/
```

At minimum, the Android build expects these headers and libraries to exist:

1. `libsodium` headers and `libsodium.a`
2. `spdlog` headers and `libspdlog.a`
3. `fmt` headers and `libfmt.a`
4. `opus` headers and `libopus.a`
5. `OpenSSL` headers and `libssl.a` plus `libcrypto.a`
6. `liboqs` headers and `liboqs.a`
7. `nlohmann/json` headers

The practical workflow for a user building these dependencies is:

1. Install Android SDK and Android NDK.
2. Choose ABI `arm64-v8a`.
3. Choose Android API level `35` to match the rest of the Android build flow.
4. Create a common install prefix at `client/third_party/android/arm64-v8a`.
5. Build every required upstream dependency from its official source using the Android NDK toolchain.
6. Install headers into `include/` and static libraries into `lib/` under that prefix.

A typical environment looks like this:

```bash
export ANDROID_NDK_ROOT=/path/to/Android/Sdk/ndk/27.2.12479018
export ANDROID_ABI=arm64-v8a
export ANDROID_PLATFORM=android-35
export TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake"
export PREFIX="$(pwd)/client/third_party/android/$ANDROID_ABI"
mkdir -p "$PREFIX"
```

For dependencies that support CMake, the usual pattern is:

```bash
cmake -S . -B build-android -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="$ANDROID_PLATFORM" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX"

cmake --build build-android --parallel
cmake --install build-android
```

For dependencies that use Autotools or their own build system, use their official Android cross-compilation instructions, but make sure the final result is still installed into the same prefix.

Practical notes for each dependency:

1. `spdlog` is mostly header-only upstream, but this project expects `libspdlog.a`, so build and install it as a static library.
2. `fmt` must also be installed as a static library.
3. `nlohmann/json` is header-only, so only the headers need to be copied into `include/nlohmann/`.
4. `OpenSSL` must provide both headers and the static archives `libssl.a` and `libcrypto.a`.
5. `liboqs` must be compiled for Android and installed with its public headers under `include/oqs/`.
6. `libsodium` must provide `include/sodium.h`, the `include/sodium/` directory, and `libsodium.a`.
7. `opus` must provide its public headers in `include/opus/` and `libopus.a`.

Example commands for preparing the prefix:

`fmt`

```bash
git clone https://github.com/fmtlib/fmt.git
cd fmt
cmake -S . -B build-android -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="$ANDROID_PLATFORM" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DBUILD_SHARED_LIBS=OFF \
	-DFMT_TEST=OFF
cmake --build build-android --parallel
cmake --install build-android
```

`spdlog`

```bash
git clone https://github.com/gabime/spdlog.git
cd spdlog
cmake -S . -B build-android -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="$ANDROID_PLATFORM" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DSPDLOG_BUILD_SHARED=OFF \
	-DSPDLOG_BUILD_EXAMPLE=OFF \
	-DSPDLOG_BUILD_TESTS=OFF \
	-DSPDLOG_BUILD_BENCH=OFF \
	-DSPDLOG_FMT_EXTERNAL=ON \
	-DCMAKE_PREFIX_PATH="$PREFIX"
cmake --build build-android --parallel
cmake --install build-android
```

`nlohmann/json`

```bash
git clone https://github.com/nlohmann/json.git
cd json
mkdir -p "$PREFIX/include"
cp -r include/nlohmann "$PREFIX/include/"
```

`libsodium`

```bash
git clone https://github.com/jedisct1/libsodium.git
cd libsodium
export TOOLBIN="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CC="$TOOLBIN/aarch64-linux-android35-clang"
export AR="$TOOLBIN/llvm-ar"
export RANLIB="$TOOLBIN/llvm-ranlib"
./autogen.sh
./configure \
	--host=aarch64-linux-android \
	--prefix="$PREFIX" \
	--disable-shared \
	--enable-static
make -j"$(nproc)"
make install
```

`opus`

```bash
git clone https://github.com/xiph/opus.git
cd opus
cmake -S . -B build-android -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="$ANDROID_PLATFORM" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DBUILD_SHARED_LIBS=OFF \
	-DOPUS_BUILD_TESTING=OFF
cmake --build build-android --parallel
cmake --install build-android
```

`OpenSSL`

```bash
git clone https://github.com/openssl/openssl.git
cd openssl
export TOOLBIN="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
export PATH="$TOOLBIN:$PATH"
./Configure android-arm64 \
	no-shared no-tests no-unit-test \
	--prefix="$PREFIX"
make -j"$(nproc)"
make install_sw
```

`liboqs`

```bash
git clone https://github.com/open-quantum-safe/liboqs.git
cd liboqs
cmake -S . -B build-android -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="$ANDROID_PLATFORM" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PREFIX" \
	-DBUILD_SHARED_LIBS=OFF \
	-DOQS_BUILD_ONLY_LIB=ON \
	-DOQS_USE_OPENSSL=OFF
cmake --build build-android --parallel
cmake --install build-android
```

After installation, verify that the files expected by this repository are present:

```bash
test -f "$PREFIX/lib/libfmt.a"
test -f "$PREFIX/lib/libspdlog.a"
test -f "$PREFIX/lib/libsodium.a"
test -f "$PREFIX/lib/libopus.a"
test -f "$PREFIX/lib/libssl.a"
test -f "$PREFIX/lib/libcrypto.a"
test -f "$PREFIX/lib/liboqs.a"
test -f "$PREFIX/include/nlohmann/json.hpp"
test -f "$PREFIX/include/sodium.h"
test -f "$PREFIX/include/oqs/oqs.h"
```

After the static OpenSSL archives are present, the Android build scripts will automatically derive runtime shared objects in `client/third_party/android/arm64-v8a/lib/runtime/` when needed.

If the directory layout or filenames differ from the expected ones above, the Android CMake configuration will fail early with explicit missing-file errors.

## Build Android Development Artifacts

The Android development build script is `client/build_android_debug.sh`.

Minimal example:

```bash
cd client
./build_android_debug.sh --home-path "$HOME"
```

Important behavior:

1. The script selects the latest installed Qt version. Set `QT_VERSION=6.9.3` to select a specific kit.
2. The default ABI is `arm64-v8a`.
3. The default package mode is `apk`.
4. The default `ANDROID_PLATFORM` is `android-35`.
5. Packaging with `apk`, `aab`, or `both` requires `ANDROID_PLATFORM=android-35` or newer.
6. The script verifies the presence of Qt host tools, Qt Android kit, Android SDK, Android NDK, and required third-party static libraries.
7. The script builds `corecrypto` and `doubleratchet` before the Android client target.
8. The script builds shared OpenSSL runtime libraries from the static Android OpenSSL archives when needed.
9. The script configures CMake with the Qt Android toolchain and builds the project with Ninja.

Useful overrides:

1. `PACKAGE_FORMAT=none` — configure and build native Android outputs without packaging.
2. `PACKAGE_FORMAT=apk` — build APK.
3. `PACKAGE_FORMAT=aab` — build Android App Bundle.
4. `PACKAGE_FORMAT=both` — build both APK and AAB.
5. `ANDROID_SDK_ROOT=/path/to/sdk` — override SDK path.
6. `ANDROID_NDK_ROOT=/path/to/ndk` — override NDK path.
7. `BUILD_DIR=/custom/path` — override build directory.

Examples:

```bash
cd client
PACKAGE_FORMAT=none ./build_android_debug.sh --home-path "$HOME"
```

```bash
cd client
PACKAGE_FORMAT=both ./build_android_debug.sh --home-path "$HOME"
```

Expected outputs:

1. Build directory `client/build-android-arm64-v8a-debug/` by default.
2. The script prints the final APK or AAB path after packaging.

## Build Android Release Artifacts

The release-oriented Android script is `client/build_android_release.sh`.

Minimal example:

```bash
cd client
./build_android_release.sh --home-path "$HOME"
```

What differs from the development Android script:

1. It sets `CMAKE_BUILD_TYPE=Release`.
2. It uses `android-35` by default.
3. It uses a separate build directory by default: `client/build-android-arm64-v8a-release/`.
4. It prefers non-`unsigned` artifacts when searching for the final package.
5. It strips native release `.so` artifacts before packaging when the Android NDK strip tool is available.
6. It prints extra status messages and package size information for APK output.

Useful examples:

```bash
cd client
PACKAGE_FORMAT=apk ./build_android_release.sh --home-path "$HOME"
```

```bash
cd client
PACKAGE_FORMAT=both ./build_android_release.sh --home-path "$HOME"
```

Expected outputs:

1. Release build directory `client/build-android-arm64-v8a-release/`.
2. The script prints the resolved APK or AAB path.

## APK signing

Use debug for local testing. The release APK build runs [sign.sh](../../client/sign.sh). Set your own `KEYSTORE`, `KEY_ALIAS`, `APKSIGNER` and optionally `KEYSTORE_PASS_FILE` outside version control. The output is `client/artifacts/android/release/patronus_signed.apk`. Sign AAB files separately.
