# Сборка Android

[Patronus](../../README.md) · [English](../en/ANDROID_BUILD.md)

## Заметки по Android-сборке

Начните в корне репозитория на Linux.

1. `build_android_debug.sh` — Android dev-сборка и упаковка.
2. `build_android_release.sh` — Android release-сборка и упаковка.
3. Оба Android-скрипта требуют аргумент `--home-path`.

Требования для Android-сборки, которые проверяют скрипты:

1. Qt 6 (например, 6.9.3) host kit по пути `Qt/<version>/gcc_64`.
2. Qt 6 (например, 6.9.3) Android kit по пути `Qt/<version>/android_arm64_v8a`.
3. Android SDK.
4. Android NDK `27.2.12479018` или совместимый override.
5. Android platform `android-35`, если вы хотите собирать `apk`, `aab` или `both`.
6. Предсобранные Android third-party библиотеки в `client/third_party/android/arm64-v8a/`, включая `libsodium`, `spdlog`, `fmt`, `opus`, OpenSSL и `liboqs`.

## Подготовка `client/third_party` для Android

В репозиторий входят [исходники SQLCipher](../../client/third_party/sqlcipher/README.md). Перед запуском `build_android_debug.sh` или `build_android_release.sh` отдельно подготовьте библиотеки для Android в `client/third_party/android/`.

Скрипты и CMake-файлы ожидают именно такую структуру prefix для ABI `arm64-v8a`:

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

Минимально Android-сборка ожидает наличие следующих заголовков и библиотек:

1. заголовки `libsodium` и `libsodium.a`
2. заголовки `spdlog` и `libspdlog.a`
3. заголовки `fmt` и `libfmt.a`
4. заголовки `opus` и `libopus.a`
5. заголовки `OpenSSL` и `libssl.a` плюс `libcrypto.a`
6. заголовки `liboqs` и `liboqs.a`
7. заголовки `nlohmann/json`

Практический workflow для пользователя, который будет собирать эти зависимости сам:

1. Установить Android SDK и Android NDK.
2. Выбрать ABI `arm64-v8a`.
3. Использовать Android API level `35`, чтобы он совпадал с остальным Android build flow.
4. Создать общий install prefix по пути `client/third_party/android/arm64-v8a`.
5. Собрать каждую нужную upstream-зависимость из её официальных исходников через Android NDK toolchain.
6. Установить заголовки в `include/`, а статические библиотеки в `lib/` внутри этого prefix.

Типичное окружение выглядит так:

```bash
export ANDROID_NDK_ROOT=/path/to/Android/Sdk/ndk/27.2.12479018
export ANDROID_ABI=arm64-v8a
export ANDROID_PLATFORM=android-35
export TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake"
export PREFIX="$(pwd)/client/third_party/android/$ANDROID_ABI"
mkdir -p "$PREFIX"
```

Для зависимостей, которые поддерживают CMake, общий паттерн обычно такой:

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

Для библиотек, которые используют Autotools или собственную build-систему, нужно следовать их официальным инструкциям по Android cross-compilation, но итог всё равно должен быть установлен в тот же prefix.

Практические замечания по зависимостям:

1. `spdlog` upstream в основном header-only, но этот проект ожидает `libspdlog.a`, поэтому его нужно собрать и установить как static library.
2. `fmt` тоже должен быть установлен как static library.
3. `nlohmann/json` является header-only библиотекой, поэтому достаточно положить заголовки в `include/nlohmann/`.
4. `OpenSSL` должен дать и заголовки, и статические архивы `libssl.a` и `libcrypto.a`.
5. `liboqs` должен быть собран под Android и установлен вместе с публичными заголовками в `include/oqs/`.
6. `libsodium` должен дать `include/sodium.h`, директорию `include/sodium/` и `libsodium.a`.
7. `opus` должен дать публичные заголовки в `include/opus/` и `libopus.a`.

Примеры команд для подготовки prefix:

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

После установки полезно проверить, что файлы, ожидаемые этим репозиторием, действительно лежат на месте:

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

После того как статические OpenSSL-архивы уже лежат на месте, Android build scripts автоматически построят runtime shared objects в `client/third_party/android/arm64-v8a/lib/runtime/`, если это потребуется.

Если структура директорий или имена файлов отличаются от ожидаемых выше, Android CMake configuration завершится сразу с явной ошибкой о недостающем файле.

## Сборка Android dev-артефактов

Скрипт Android dev-сборки — это `client/build_android_debug.sh`.

Минимальный пример:

```bash
cd client
./build_android_debug.sh --home-path "$HOME"
```

Важные детали поведения:

1. Скрипт выбирает последнюю установленную версию Qt. Для выбора версии укажите `QT_VERSION=6.9.3`.
2. ABI по умолчанию — `arm64-v8a`.
3. Режим упаковки по умолчанию — `apk`.
4. По умолчанию `ANDROID_PLATFORM=android-35`.
5. Упаковка в `apk`, `aab` или `both` требует `ANDROID_PLATFORM=android-35` или новее.
6. Скрипт заранее проверяет наличие Qt host tools, Qt Android kit, Android SDK, Android NDK и необходимых third-party static libraries.
7. Скрипт сначала собирает `corecrypto` и `doubleratchet`, а потом Android-клиент.
8. При необходимости скрипт собирает shared OpenSSL runtime библиотеки из статических Android OpenSSL архивов.
9. Затем он конфигурирует CMake через Qt Android toolchain и собирает проект через Ninja.

Полезные overrides:

1. `PACKAGE_FORMAT=none` — только нативная Android-сборка без упаковки.
2. `PACKAGE_FORMAT=apk` — собрать APK.
3. `PACKAGE_FORMAT=aab` — собрать Android App Bundle.
4. `PACKAGE_FORMAT=both` — собрать и APK, и AAB.
5. `ANDROID_SDK_ROOT=/path/to/sdk` — переопределить путь к SDK.
6. `ANDROID_NDK_ROOT=/path/to/ndk` — переопределить путь к NDK.
7. `BUILD_DIR=/custom/path` — переопределить путь к build directory.

Примеры:

```bash
cd client
PACKAGE_FORMAT=none ./build_android_debug.sh --home-path "$HOME"
```

```bash
cd client
PACKAGE_FORMAT=both ./build_android_debug.sh --home-path "$HOME"
```

Ожидаемые результаты:

1. По умолчанию build directory `client/build-android-arm64-v8a-debug/`.
2. После упаковки скрипт печатает итоговый путь к APK или AAB.

## Сборка Android release-артефактов

Release-ориентированный Android скрипт — это `client/build_android_release.sh`.

Минимальный пример:

```bash
cd client
./build_android_release.sh --home-path "$HOME"
```

Чем он отличается от dev Android script:

1. Он устанавливает `CMAKE_BUILD_TYPE=Release`.
2. По умолчанию использует `android-35`.
3. По умолчанию использует отдельную директорию сборки `client/build-android-arm64-v8a-release/`.
4. При поиске итогового пакета предпочитает не-`unsigned` артефакты.
5. При наличии `llvm-strip` из Android NDK удаляет отладочные символы из native release `.so` перед упаковкой.
6. Печатает дополнительные статусные сообщения и размер APK.

Полезные примеры:

```bash
cd client
PACKAGE_FORMAT=apk ./build_android_release.sh --home-path "$HOME"
```

```bash
cd client
PACKAGE_FORMAT=both ./build_android_release.sh --home-path "$HOME"
```

Ожидаемые результаты:

1. Release build directory `client/build-android-arm64-v8a-release/`.
2. Скрипт печатает финальный путь к APK или AAB.

## Подпись APK

Для локальной проверки используйте debug. Release APK автоматически подписывает [sign.sh](../../client/sign.sh). Укажите собственные `KEYSTORE`, `KEY_ALIAS`, `APKSIGNER` и при необходимости `KEYSTORE_PASS_FILE` вне Git. Результат — `client/artifacts/android/release/patronus_signed.apk`. Сценарий AAB требует отдельной подписи.
