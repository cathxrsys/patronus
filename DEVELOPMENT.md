# Development

## Mobile UI preview on macOS

Use `--mobile_preview` with a Debug build of the desktop client to exercise the mobile QML layout. The preview opens a frameless 360 × 780 window, using the Galaxy A26 portrait display at a simulated density of 3×. In this mode, `Platform.isMobile` is true, while `Platform.isDesktop` and `Platform.isAndroid` are false. Use an Android device or emulator to test the system keyboard, system bars and native permissions.

From the repository root, launch the built app with a fresh temporary profile:

```sh
profile_dir=$(mktemp -d)
open -n --env "APPIMAGE=$profile_dir/preview" client/build/patronus.app --args --mobile_preview
```

The desktop client uses the directory containing the `APPIMAGE` path as its portable data location. This command stores the preview account in `$profile_dir/PatronusData`. Reuse the same directory to continue with that account, or run both commands again to revisit onboarding.

Quit the preview with **⌘Q**. Launch the app normally to return to the desktop layout. Release builds ignore the preview flag.
