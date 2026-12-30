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

To run two Debug clients side by side, pass `--side-by-side` to both instances and use separate profile directories. The desktop window opens on the left and the phone preview on the right. Both `--mobile-preview` and `--mobile_preview` enable the preview.

```sh
profiles="$HOME/Library/Application Support/PatronusDebug"
mkdir -p "$profiles/1" "$profiles/2"
open -n --env "APPIMAGE=$profiles/1/Patronus" client/build/patronus.app --args --side-by-side
open -n --env "APPIMAGE=$profiles/2/Patronus" client/build/patronus.app --args --side-by-side --mobile-preview
```

## Bundled emoji artwork

The client loads its emoji family from `client/resources/fonts/Emoji.ttf`. To switch artwork, replace that file with a compatible color OpenType font and update `Emoji-LICENSE.md` alongside it. The picker, message layout and composer use the family name embedded in the font. Regenerate the picker catalog with `python3 client/tools/gen_emoji.py /path/to/emoji-test.txt` using the Unicode emoji data version supported by the font.

The bundled Noto Color Emoji font and SIL Open Font License come from the Arch Linux package `noto-fonts-emoji` version `1:20260924-1`.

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

## Syntax highlighting in messages

The client requires CMake 3.19 or newer to read the language aliases during
configuration. Add a JSON file to `client/syntax_highlight/languages/` and
rebuild. The filename stem is the primary fence label. The required `aliases`
array can be empty. All labels are case-insensitive and must be unique.
The client loads a grammar on first use and shares it between code blocks.

For example, a small extension of Python in `example.json` could look like this.

```json
{
  "aliases": ["ex"],
  "extends": "python",
  "keywords": ["export"],
  "builtins": ["inspect"]
}
```

- `extends` copies another language's rules. Entries in `keywords`, `control`,
  `builtins`, `types` and `constants` add to or override inherited words. Other fields
  replace inherited settings. Use `insensitive` for case-insensitive words.
- `lineComments` lists prefixes. `blockComment` is an opening and closing pair.
  Both `strings` and `multilineStrings` accept delimiters or nested pairs of
  delimiters. See Lua for a pair and Python for triple quotes. The longest
  opener wins. The default `escape` is a backslash. An empty string disables it.
- `control` distinguishes control flow from declarations. Enable `variables`
  to color otherwise unclassified identifiers as variables.
- `wordChars` extends identifiers. `keys` colors keys followed by a colon,
  `capitalTypes` colors capitalized identifiers, `directives` handles preprocessor
  directives, and `markup` switches to the HTML/XML tag scanner.
- All themes use the Dark+ Pure Black (OLED) 1.0.1 colors in `palette.h`.
  Code blocks use the active theme's `codeBackground` by default. In Appearance
  → Code, turn off “Use the active theme's background” for a black background
  on highlighted blocks. This leaves token colors unchanged.
  The font size slider in the same panel updates the sample and message code
  blocks, including line numbers. It stores `codeFontSize` in pixels (10–20,
  default 12). Inline monospace text keeps the surrounding message size.
  Unknown and unlabelled fences stay plain. The scanner skips individual lines longer
  than 4,096 UTF-16 units and displayed blocks longer than 65,536 units.
  A collapsed block displays only its first seven lines.
  Long lines wrap automatically without changing the source or line numbers.

Run the optional Qt tests from the repository root with a configured desktop
build and Qt Test installed.

```sh
cmake -S client -B client/build-debug -DPATRONUS_SYNTAX_TESTS=ON
cmake --build client/build-debug --target tst_syntax
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software client/build-debug/syntax_highlight/tst_syntax
```

## Local password and lock tests

Desktop builds use the bundled SQLCipher sources and the Qt SQL private headers
from the selected Qt installation. The Android build links the same codec with
the app's OpenSSL library. The source checksums and driver version are recorded
in [the SQLCipher build notes](client/third_party/sqlcipher/README.md).

Run the profile checks with a configured desktop build. The test creates a
temporary profile and does not use a running client's database.

```sh
cmake -S client -B client/build-debug -DPATRONUS_PRIVACY_TESTS=ON
cmake --build client/build-debug --target tst_profile
ctest --test-dir client/build-debug -R '^profile$' --output-on-failure
```

For manual tests use a disposable profile. On desktop set `APPIMAGE` to a
path inside an empty directory. On Android use a dedicated emulator. Never
open the same profile concurrently with an older client.

1. Save a document, an album and a voice message. Enable the password in
   Settings → Security. Restart. A wrong password should leave history
   inaccessible. Check all three attachments after unlocking.
2. Lock with the padlock or Ctrl+L. Full lock should end calls, stop syncing,
   clear the current conversation and close the database. Repeat during an
   upload and check its pending entry after unlocking.
3. Enable **Lock interface only**. Send a message from another test account.
   Check the unread count, notification privacy and absence of read receipts.
   This mode keeps the open database and keys in the running process.
4. Choose 30 seconds. Test input before expiry, idle expiry, suspension and
   resume. Restart while locked. Both modes must require the password on launch.
5. Change the password, verify rejection of the old one and check media seeking
   and explicit export. Remove the password and check access on the next launch.

### Secret media and Secret vault

Use two disposable profiles with updated clients and **copies of test media**.
The lock in the photo/video caption bar opens a separate send confirmation.
On desktop an acknowledged secret send removes the original if its contents
still match the upload. A gallery item on Android may require OS confirmation.
A document picker can supply a copy without granting deletion of its source.

Each photo or video uses its own encrypted `secret_media` payload. Older
clients do not understand this type. The chat timer does not govern it.
The sender retains an 8 × 8 colour preview after acknowledgement. On the first
decoded frame the receiver atomically consumes the message in the profile.
Closing the viewer removes the bubble and sends the deletion request to the
sender. Pending requests are retried after reconnect. A forced quit counts as
closing the viewer, so it cannot reset a timer.

The vault uses the existing ARCFILE1 reader. Its separate key pair lets the
receiver seal an untimed attachment's metadata and file key while the gallery
is locked. The private key is wrapped with libsodium secretbox using an
Argon2id key derived from the vault password. Removing the vault password
leaves this key inside the profile without independent password protection.
Unopened messages and unsent items still rely on normal profile protection.

1. Enable a short chat timer, send one item in each viewing mode, and read
   the chat without opening the attachments. All three should remain.
2. Check that viewing starts the 3 or 10 second timer. Closing early should
   also consume the item. Neither timed item should appear in the vault.
3. Close the untimed photo offline. Verify sender removal after reconnect.
   Check the square gallery, swipe, zoom, video playback and Delete in the
   viewer menu. Verify that save actions are absent.
4. Set a local password, change the vault password, and remove the local
   password. Relaunch and verify only the new vault password opens the gallery.
   Test leaving the section, minimizing the window and both client lock modes.
5. Check Android and Windows capture protection on real devices. Capture
   protection depends on the platform and cannot constrain a modified client.

### Two-client regression checks

Run an isolated server with two disposable accounts. Exchange contact codes
and send a message in each direction before testing. Use virtual audio devices
and test attachments. Keep the receiver's chat closed after each unlock until
you have inspected the sender's receipts.

| Receiver state | Sender sees | Receiver sees |
| --- | --- | --- |
| Full lock | Sent only | No live connection or open database |
| Interface locked and connected | Delivered, unread | Unread count increases. A live notification contains no sender or message text |
| Unlocked after offline sync | Delivered, unread | Queued messages appear without a notification for each one |
| Conversation opened | Read | Unread count clears |

- Repeat with the contact muted and with notifications disabled. Both suppress
  alerts without changing delivery. Entering an incorrect password must leave
  the receiver in its original locked state.
- Send a document, an album and a voice message while fully locked. Enable
  automatic downloads before locking. After sync, verify that each attachment
  downloads once the server supplies the file API token. Disable automatic
  document downloads and check that manual download still works.
- Compare the encrypted `ARCFILE1` bytes on the server and both clients. Export
  to a separate directory and compare the result with the original. Repeat
  after a password change and after locking during upload.
- Establish a call in both directions. Check decoded audio on both ends.
  Leave the call active past the idle timeout. Check that the client stays
  unlocked. Lock the interface manually. Audio should continue and the
  lock page should show the call status without controls. Unlocking should
  restore the existing call without restarting audio. Full lock should end it.
- Repeat the idle check while recording a voice message, uploading a file,
  downloading a file and doing both transfers at once. The full idle interval
  starts when the last operation completes, fails or is cancelled. Queued
  offline transfers and ordinary message traffic must not prevent locking.
- Hold or right-click the lock next to Patronus and the Lock now button.
  Choose each mode with the opposite default selected, then unlock and check
  that a short click and the idle timer still use the saved default.
- Delay acceptance until after the caller has fully locked or cancelled.
  No microphone, call window or accepted-call entry should appear. A call
  cancelled while fully offline should not ring when replayed.
- Call an interface-locked client. Check for one ringtone and a call message
  bubble without controls, caller name or avatar. Try an incorrect password
  and the Android notification's answer action. Neither should start audio.
  Unlock and check the call is still ringing until explicitly answered.
  Remote cancellation should remove the bubble. Only a second concurrent
  call should return busy.
- Quit while interface-locked with that mode saved. Start a new process
  with the same profile. Check the database is closed until a correct password
  is entered, then verify the saved mode applies to the next manual lock.
- Repeat with full lock. The desktop client should stay offline and silent.
  Android can still show FCM notifications in either mode.

The local password is optional. Without it, attachment keys are readable in
the database. With it, keep the password safe. The mnemonic cannot recover the
local history. Conversion needs space for a second database and encrypted
copies of referenced legacy attachments. A successful export replaces the
database before the client removes verified old copies. If a copy changed or
removal failed, the client retains it and retries on a later open.

A backup of an encrypted profile needs both the database and its files
directory. User originals, exports, previous backups and copies made by
external viewers have their own storage lifecycle. Deleting a file cannot
guarantee physical erasure on flash storage or snapshotting filesystems.

## Voice and video calls over separate TCP connections

Protocol 5 requires a coordinated client and server update. If a reverse
proxy terminates TLS, forward WebSocket upgrades for the chat route,
`/media/audio` and `/media/video` to the same server process. Preserve the
`Authorization`, `X-Protocol-Version` and `X-Call-Video` headers. The relay
keeps tickets and active media connections in memory. Keep credentials out of proxy logs.

Chat carries invitations, acceptance, key exchange, hang-up and ticket
requests. After acceptance, each side sends request 13 with its peer's
32-byte identity and the 8-byte big-endian call ID. Response 23 carries the
request ID and a 32-byte random ticket. The client presents the hex ticket
as a bearer credential on the audio upgrade. It expires in 10 seconds and
can be used once. A new request replaces any unused ticket on that chat
session. Closing chat invalidates outstanding tickets. An established audio
connection can continue, but reconnecting it requires a fresh ticket.

The relay pairs two sockets only when the identities are reciprocal and the
call IDs match. Each voice packet carries one encrypted Opus frame with
an 8-byte little-endian counter and 16-byte authentication tag. The relay
also sends one-byte status updates every second (0 waiting, 1 paired).
The client retries a stalled socket after 5 seconds and ends the call after
15 seconds without a paired status. Reconnecting preserves the call keys
and counters. The relay drops old frames beyond six packets or 120 ms of
queueing. TCP retransmissions and OS buffers can still introduce delay.

Video is an optional extension to protocol 5. Both clients send
`X-Call-Video: h264-v1` on the audio upgrade. A supporting relay reports
status 2 when both peers opted in. Otherwise the original 0/1 heartbeat
and voice-only behavior remain in effect. The header does not start a
camera. Each user independently enables local capture.

Video ticket request 14 and response 24 use the same wire layout as audio
with an independent registry. The video socket opens only while at least one
camera is active. Each encrypted message carries one Annex B H.264 access
unit. The plaintext prefix contains camera generation, sequence, capture
time in milliseconds (three big-endian uint32s) and width and height (two
big-endian uint16s). A gap triggers an IDR request. Limit each message to
256 KiB including encryption overhead. The relay queues at most three
pictures for up to 200 ms and limits each sender to 4 Mbit/s sustained.

The client derives two subkeys per direction from the existing call keys
using libsodium crypto_kdf with context `PTVideo1`, ID 1 for pictures and
ID 2 for reports. Counters persist across reconnects and camera restarts.
The reserved all-ones 8-byte prefix on the audio connection identifies
encrypted control messages. Bit 0x10 in the flags advertises BT.709 support.
Both ends wait for the first authenticated peer report before encoding.
They keep the negotiated color matrix across resolution changes and video
reconnects. Updated peers use BT.709 and fall back to BT.601 with a legacy
peer. Both modes send limited-range 8-bit 4:2:0. Reports carry camera and congestion flags,
generation, monotonic time, received bytes and an echoed timestamp adjusted
for processing delay. An explicit camera-off report removes the image
immediately. On video transport loss, the receiver keeps the last frame
for up to 30 seconds while it waits for a new keyframe.

The receiver queues up to six compressed pictures spanning at most 180 ms
to absorb TCP bursts. It measures arrival jitter against capture intervals
and targets 50–160 ms of playout buffering, accounting for the voice buffer
and capping any extra wait at 200 ms. Audio never waits for video. A single
second of congestion does not reduce resolution. An audio underrun takes
priority immediately. The highest profile is 720p30 at 2.8 Mbit/s.

On Android, the client uses MediaCodec. Desktop builds require OpenH264.
Native builds also probe hardware encoders when pkg-config finds libavcodec
and libavutil. The AppImage and portable Windows builds use OpenH264 to
avoid a dependency on system FFmpeg libraries.

Run the transport integration tests from the project root after configuring
the desktop build. The Go harness supplies a local TLS server and simulated
authenticated chat sessions. Two Qt endpoints send encrypted Opus tones.
The test drops one audio connection, closes the other endpoint's chat and
then checks peer timeout. The video test uses a Debug build and synthetic
cameras to check bidirectional streaming, socket recovery and camera toggles.
Neither test needs a camera, microphone or database.

```sh
cmake --build client/build-debug --target tst_mediatransport tst_callvideo
QT_QPA_PLATFORM=offscreen client/build-debug/tst_callvideo --expiry
(cd server && PATRONUS_MEDIA_TEST_CLIENT="$PWD/../client/build-debug/tst_mediatransport" \
  PATRONUS_VIDEO_TEST_CLIENT="$PWD/../client/build-debug/tst_callvideo" go test -race -count=1 ./...)
QT_QPA_PLATFORM=offscreen qmltestrunner -input client/tests/tst_callvideo.qml
```

For device testing, place a call in both directions, transfer a large
message while speaking and check the audio on both ends. Interrupt the
chat socket alone, then the audio socket alone. Check recovery, hang-up,
full lock, and that no audio connection remains after the call ends.
