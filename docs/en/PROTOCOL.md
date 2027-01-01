# Protocol 5

[Patronus](../../README.md) · [Русский](../ru/PROTOCOL.md)

## Connections

The chat WebSocket connects over TLS at `/`. The server compares `X-Protocol-Version` before authentication. In invitation mode, a new identity starts with a provisional session until a member enrolls it. Only full members with session tokens can upload via `POST /files`, use `GET` or `HEAD /files/{fileID}` and fetch `GET /fcm/client-config`.

[Request types](../../server/internal/protocol/protocol.go) · [Routes](../../server/internal/server/routes.go) · [Configuration](SERVER_CONFIG.md)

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
