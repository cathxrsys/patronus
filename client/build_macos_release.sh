#!/usr/bin/env bash
set -euo pipefail
# The payload is installed as root and must be readable by all local users.
umask 022

if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
    echo "Run on Apple Silicon using a native arm64 shell." >&2
    exit 1
fi

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
build="$src/build-macos-release"
out="${ARTIFACTS_DIR:-$src/artifacts/macos/release}"
deploy="${MACDEPLOYQT:-macdeployqt}"
for tool in cmake ninja "$deploy" qmake pkgbuild codesign; do
    command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done

cmake -S "$src" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DBUILD_MACOS_PKG=ON -DBUILD_SHARED_LIBS=OFF
cmake --build "$build" --parallel "${BUILD_JOBS:-$(sysctl -n hw.ncpu)}" --target patronus

# Stage only build outputs, never a developer's portable profile or a previous deployment.
mkdir -p "$out"
stage=$(mktemp -d "$build/package.XXXXXX")
trap 'rm -r "$stage" </dev/null' EXIT
source_contents="$build/patronus.app/Contents"
app="$stage/root/Patronus.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS"
cp "$source_contents/Info.plist" "$contents/"
cp "$source_contents/MacOS/patronus" "$contents/MacOS/"
ditto "$source_contents/Resources" "$contents/Resources"
version=$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")
identifier=$(plutil -extract CFBundleIdentifier raw "$contents/Info.plist")
lipo -verify_arch arm64 "$contents/MacOS/patronus"

# Use the QML module copied by Qt, avoiding unrelated build trees and tests.
echo "Deploying Qt and native dependencies..."
identity="${MACOS_APP_IDENTITY:--}"
log="$build/macdeployqt.log"
"$deploy" "$app" -qmldir="$build/client" -appstore-compliant -no-strip \
    -codesign="$identity" >"$log" 2>&1 || { cat "$log" >&2; exit 1; }

# macdeployqt only knows about plugins in its own Qt installation.
backend=PlugIns/multimedia/libffmpegmediaplugin.dylib
if [[ -f "$source_contents/$backend" ]]; then
    mkdir -p "$contents/PlugIns/multimedia"
    for lib in "$source_contents/$backend" "$source_contents"/Frameworks/lib{av,sw}*.dylib; do
        dest="$contents/${lib#"$source_contents/"}"
        cp "$lib" "$dest"
        codesign --force --sign "$identity" "$dest"
    done
fi

# Homebrew Qt recursively copies optional modules inside QtQuick and QtQml
# even when the app never imports them. Their add-on frameworks may be absent.
(
    cd "$contents"
    shopt -s nullglob
    for path in Resources/qml/QtQml/StateMachine Resources/qml/QtQuick/{Pdf,Scene2D,Scene3D,Timeline,VirtualKeyboard} \
        PlugIns/quick/{libqtqmlstatemachine,libqtquickscene?d,libqtquicktimeline*,libpdfquick,libqtvkb*,libvirtualkeyboard}plugin.dylib \
        PlugIns/platforminputcontexts/libqtvirtualkeyboardplugin.dylib PlugIns/imageformats/libqpdf.dylib \
        PlugIns/sqldrivers; do
        if [[ -e "$path" ]]; then rm -r "$path"; fi
    done </dev/null
    qt_libs=$(qmake -query QT_INSTALL_LIBS)
    if otool -l MacOS/patronus | grep -F "path $qt_libs (offset " >/dev/null; then
        if otool -l MacOS/patronus | grep -F 'path @executable_path/../Frameworks (offset ' >/dev/null; then
            install_name_tool -delete_rpath "$qt_libs" MacOS/patronus
        else
            install_name_tool -rpath "$qt_libs" @executable_path/../Frameworks MacOS/patronus
        fi
    fi
    # macdeployqt can report unresolved libraries while returning success.
    # Check the final payload, excluding each dylib's own install name.
    find MacOS Frameworks PlugIns -type f \( -name patronus -o -name '*.dylib' -o -path '*/Versions/A/Qt*' \) \
        -print0 | xargs -0 otool -L | awk '
        /^[^[:space:]]/ { file=$0; sub(/:$/, "", file); next }
        /compatibility version/ {
            sub(/^[[:space:]]+/, ""); sub(/ \(compatibility version.*/, "")
            if (sub(/^Frameworks\//, "", file) && index($0, file)) next
            print
        }' | sort -u | while read -r dep; do
        case "$dep" in
            /usr/lib/*|/System/Library/*|@loader_path/*) continue ;;
            @rpath/*) dep="Frameworks/${dep#@rpath/}" ;;
            @executable_path/*) dep="MacOS/${dep#@executable_path/}" ;;
            *) echo "External dependency: $dep (see $log)" >&2; exit 1 ;;
        esac
        [[ -e "$dep" ]] || { echo "Missing dependency: $dep (see $log)" >&2; exit 1; }
    done
)
for required in "$backend" PlugIns/platforms/libqcocoa.dylib Resources/qt.conf Resources/qml/QtQuick/Controls/Material/qmldir; do
    [[ -f "$contents/$required" ]] || { echo "Missing $required (see $log)" >&2; exit 1; }
done
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"

# Do not let Installer relocate the app to a developer's build directory.
pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
plutil -replace 0.BundleOverwriteAction -string upgrade "$stage/components.plist"
set -- --root "$stage/root" --component-plist "$stage/components.plist" \
    --identifier "$identifier" --version "$version" --install-location /Applications
if [[ -n ${MACOS_INSTALLER_IDENTITY:-} ]]; then
    set -- "$@" --sign "$MACOS_INSTALLER_IDENTITY"
fi
name="patronus-macos-arm64.pkg"
pkgbuild "$@" "$stage/$name"
mv -f "$stage/$name" "$out/$name"
echo "macOS $version: $out/$name"
