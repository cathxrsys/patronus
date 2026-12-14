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

## Bundled emoji artwork

The client loads its emoji family from `client/resources/fonts/Emoji.ttf`. To switch artwork, replace that file with a compatible color OpenType font and update `Emoji-LICENSE.md` alongside it. The picker, message layout and composer use the family name embedded in the font. Regenerate the picker catalog with `python3 client/tools/gen_emoji.py /path/to/emoji-test.txt` using the Unicode emoji data version supported by the font.

To reproduce the Twemoji metrics, install Python fontTools and run `python3 client/tools/prepare_twemoji.py upstream/TwemojiMozilla.ttf client/resources/fonts/Emoji.ttf` using the upstream release linked in the license. Its 512-unit artwork uses a 400-unit em with 32 units of additional space per side. The artwork and line metrics are lowered by 48 units to align emoji with surrounding text.

## Offline custom emotes

`client/resources/emotes/catalog.json` pins 300 entries from 7TV's Top All Time ranking, together with the original emote IDs, uploader IDs, image dimensions and frame counts. The matching 4× WebP files are compiled into the client. The icon is the catalog entry for peepoDJ. The app reads these assets from Qt resources.

Keep the mapping between each shortcode and ID stable when changing the pack. New aliases must be unique after case folding. Text messages carry readable shortcodes and optional `custom_emotes` annotations inside their encrypted payload. Each annotation contains a 7TV ID and a UTF-16 offset and length in the original text. Clipboard text, notifications and older clients can use the readable spelling.

## Text formatting

The composer applies styles directly to Qt text selections. Text messages keep
their plain `text` and optionally carry `formats` inside the encrypted payload.
Each range is an array of three integers containing its UTF-16 offset, length
and combined style flags (bold 1, italic 2, underline 4, strikethrough 8,
inline Mono 16). Ranges are sorted, non-overlapping and aligned to grapheme boundaries.
Offsets refer to the outgoing text after expanding custom emotes. Text rows
store the same array as compact JSON in the existing `content` column.

Code blocks are plain text delimited by matching fences of three or more
backticks on separate lines. The opening fence can include a language name.
Inside a block, links, shortcodes and inline styles are ignored. Both code
styles use [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) Regular.
Keep its SIL Open Font License and copyright notice in
`client/resources/fonts/JetBrainsMono-OFL.txt` alongside the bundled font.
