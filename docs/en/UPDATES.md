# Updates

[Patronus](../../README.md) · [Русский](../ru/UPDATES.md)

## Publishing

Run [make_update.py](../../make_update.py) from the root of the checkout used to build the packages. Authenticate with `gh auth login`, `GH_TOKEN` or `GITHUB_TOKEN` with release write access. Verify the repository and files before confirming. The script creates a draft, uploads the files and manifest with the protocol version and publishes Latest. Keep all six filenames for the README links. The client and server must use the same protocol version.

```sh
python3 make_update.py --repo cathxrsys/patronus \
  --linux client/artifacts/appimage/release/patronus-x86_64.AppImage \
  --windows client/artifacts/windows/release/patronus.exe \
  --macos client/artifacts/macos/release/patronus-macos-arm64.pkg \
  --android client/artifacts/android/release/patronus_signed.apk \
  --server-linux server/artifacts/linux/release/patronus-server-linux-amd64 \
  --server-linux-arm64 server/artifacts/linux/release/patronus-server-linux-arm64
```

## Overview

The client update flow is driven by `UpdateManager` in the desktop and Android client.

The updater supports two repository formats:

1. A GitHub repository in `owner/repo` form.
2. A direct `http://` or `https://` URL pointing to a manifest JSON file.

In both cases, the final source of truth is a JSON manifest that contains:

1. The latest application version.
2. The optional protocol version for compatibility checks.
3. Release notes.
4. A downloadable artifact for the current platform.

If the manifest is missing a version or does not contain an artifact for the current platform, the update check fails.

The updater supports Linux AppImage, portable Windows `.exe`, macOS Apple Silicon `.pkg` and Android `.apk`.

## Repository Setting

The client reads the update source from the `updatesRepository` text setting.

Examples:

```text
your-org/patronus
```

```text
https://downloads.example.com/patronus/manifest.json
```

Behavior:

1. If the value starts with `http://` or `https://`, the client treats it as a direct manifest URL.
2. Otherwise, the client treats it as a GitHub repository slug and builds the download URL for the latest release manifest.

## GitHub Release Flow

When `updatesRepository` is set to `owner/repo`, the client requests:

```text
https://github.com/owner/repo/releases/latest/download/manifest.json
```

The latest release must contain an asset named exactly:

```text
manifest.json
```

The updater follows redirects, reads the manifest, and selects the artifact for the current platform.

Important consequences:

1. The asset name `manifest.json` is mandatory when you use GitHub releases.
2. Artifact file names are otherwise flexible because the manifest points to the artifact URL explicitly.
3. The manifest may point to GitHub release assets, another HTTPS host, or any other reachable download URL.

## Manifest Format

The manifest must be a JSON object.

### Required data

The updater accepts any of these keys for the application version:

1. `version`
2. `appVersion`
3. `latestVersion`

At least one of them must be present and non-empty.

### Optional protocol version

The updater also understands these keys:

1. `protocolVersion`
2. `protocol_version`

This field is optional.

If it is present and does not match the client's compiled protocol version, the client marks a protocol mismatch. At the time of writing, the current protocol version in this repository is:

```text
5
```

### Optional release notes

The updater accepts release notes from:

1. `notes`
2. `releaseNotes`
3. `description`

`notes` may be either:

1. A string.
2. An array of strings or primitive values that can be converted to strings.

### Artifact selection

The updater selects artifacts by platform key.

Recognized runtime platforms are:

1. `linux`
2. `windows`
3. `android`
4. `macos`

Use `--server-linux` for AMD64 and `--server-linux-arm64` for ARM64. Clients ignore both server entries. Use `--linux` for AppImage.

For Linux, `appimage` is also accepted as a synonym during manifest lookup.

An artifact object is valid when it contains a non-empty download URL in one of these fields:

1. `url`
2. `browser_download_url`
3. `downloadUrl`

Optional file name fields are:

1. `fileName`
2. `filename`
3. `name`

### Supported manifest layouts

The updater supports three layouts.

#### 1. `artifacts` as an object

```json
{
  "version": "1.2.0",
  "protocolVersion": "5",
  "notes": "Bug fixes and protocol hardening.",
  "artifacts": {
    "linux": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus-x86_64.AppImage",
      "fileName": "patronus-x86_64.AppImage"
    },
    "windows": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus.exe",
      "fileName": "patronus.exe"
    },
    "android": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus_signed.apk",
      "fileName": "patronus_signed.apk"
    }
  }
}
```

#### 2. `artifacts` as an array

```json
{
  "version": "1.2.0",
  "protocol_version": "5",
  "releaseNotes": [
    "Improved delivery reliability",
    "Fixed update download edge cases"
  ],
  "artifacts": [
    {
      "platform": "linux",
      "url": "https://downloads.example.com/patronus/patronus-x86_64.AppImage",
      "name": "patronus-x86_64.AppImage"
    },
    {
      "platform": "windows",
      "url": "https://downloads.example.com/patronus/patronus.exe",
      "name": "patronus.exe"
    },
    {
      "platform": "android",
      "url": "https://downloads.example.com/patronus/patronus_signed.apk",
      "name": "patronus_signed.apk"
    }
  ]
}
```

#### 3. Top-level platform keys

```json
{
  "version": "1.2.0",
  "description": "Small maintenance release.",
  "appimage": {
    "url": "https://downloads.example.com/patronus/patronus-x86_64.AppImage",
    "fileName": "patronus-x86_64.AppImage"
  },
  "windows": {
    "url": "https://downloads.example.com/patronus/patronus.exe",
    "fileName": "patronus.exe"
  },
  "android": {
    "url": "https://downloads.example.com/patronus/patronus_signed.apk",
    "fileName": "patronus_signed.apk"
  }
}
```

## Examples

### Minimal GitHub release layout

Latest GitHub release assets:

1. `manifest.json`
2. `patronus-x86_64.AppImage`
3. `patronus.exe`
4. `patronus_signed.apk`

Example `manifest.json` uploaded as a release asset:

```json
{
  "version": "1.2.0",
  "protocolVersion": "5",
  "notes": [
    "New release channel build.",
    "Updated Linux and Android packages."
  ],
  "artifacts": {
    "linux": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus-x86_64.AppImage",
      "fileName": "patronus-x86_64.AppImage"
    },
    "windows": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus.exe",
      "fileName": "patronus.exe"
    },
    "android": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus_signed.apk",
      "fileName": "patronus_signed.apk"
    }
  }
}
```

### Direct manifest URL layout

If you do not want to depend on GitHub releases, host the manifest yourself and point `updatesRepository` directly to it.

Example:

```text
https://downloads.example.com/patronus/stable/manifest.json
```

In that mode, the file does not need to be named `manifest.json`, but using that name still makes the setup easier to understand.

## Platform Install Behavior

The client downloads the selected update artifact into its application data area under an `updates` directory.

On portable Linux and Windows builds, application data is kept under a portable directory next to the executable or AppImage:

```text
PatronusData/files/updates/
```

Platform-specific installation behavior:

1. Linux: the client expects an AppImage-like replacement flow. It writes a temporary shell script, waits for the old process to exit, copies the downloaded file over the target AppImage, marks it executable, relaunches it, and removes the helper script.
2. Windows: the client writes a temporary `.cmd` helper, waits for the running process to exit, copies the downloaded file over the current `.exe`, relaunches the updated executable, and removes the helper script.
3. Android: the client opens the system package installer for the downloaded APK.
4. macOS opens the downloaded `.pkg` in Installer. The user completes installation and reopens Patronus.

Practical release implications:

1. For Linux, publish an AppImage if you want the built-in install flow to be smooth.
2. For Windows, publish a replacement-ready portable `.exe`, because the built-in flow now replaces the currently running executable instead of launching a separate installer.
3. For Android, publish an installable `.apk`.
4. For macOS, supply a signed and notarized Apple Silicon `.pkg` for public distribution.

On Windows, this also means the application directory must be writable by the current user. If the executable is installed into a protected location such as `Program Files`, in-place replacement may fail without elevated permissions.

## Release Checklist

For a GitHub-based update channel:

1. Build the platform artifacts you want to distribute.
2. Create a new GitHub release.
3. Upload the artifacts.
4. Upload an asset named exactly `manifest.json`.
5. Make sure the manifest points to the correct downloadable URLs.
6. Make sure the manifest version is newer than the version compiled into the currently installed client.
7. If you use `protocolVersion`, keep it aligned with the protocol actually required by the release.

Operational notes:

1. Version comparison is numeric when possible, so `1.10.0` is newer than `1.2.0`.
2. If the parsed numeric versions are equal or unavailable, the updater falls back to string inequality.
3. Redirects are allowed only when they are not less safe than the original request.
4. For production, serve manifests and artifacts over valid HTTPS.
