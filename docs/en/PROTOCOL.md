# Protocol 5

[Patronus](../../README.md) · [Русский](../ru/PROTOCOL.md)

## Connections

The chat WebSocket connects over TLS at `/`. The server compares `X-Protocol-Version` before authentication. In invitation mode, a new identity starts with a provisional session until a member enrolls it. Only full members with session tokens can upload via `POST /files`, use `GET` or `HEAD /files/{fileID}` and fetch `GET /fcm/client-config`.

[Request types](../../server/internal/protocol/protocol.go) · [Routes](../../server/internal/server/routes.go) · [Configuration](SERVER_CONFIG.md)

## Login and profile recovery

After signature validation the first connection reserves the identity in this relay process. A second connection receives response 26 and closes before it can synchronize the mailbox, reconcile prekeys or use a token. Disconnecting during sync releases the reservation.

Update both endpoints and forward `X-Prekey-Inventory: 1` through the proxy to enable reconciliation. Without this extension version 5 retains the count-only exchange.

1. Before mailbox sync the relay sends byte 25 followed by the authenticated account's outstanding 32-byte prekey IDs. It skips this step for an empty inventory.
2. The client replies with byte 15 and one byte per ID in the same order. A value of 1 indicates that the local record contains keys of the expected lengths. A value of 0 marks a missing record. This handshake frame has no request ID.
3. The server validates the entire response before deleting only the missing IDs of this account in a single statement. An invalid reply or timeout leaves the inventory intact.
4. After `AUTH_SUCCESS` the client replenishes the configured target. Prekey lookups return 503 while the recipient is synchronizing or connected with an empty inventory. Each lookup consumes a single bundle atomically.

Mnemonic recovery restores the account identity. Previous invitations and ratchet state live in the profile. Share the new invitation after recovery. Reconciliation cannot recover history or recall previously dispensed bundles.

## Chat sessions

Both endpoints show a contact after the first authenticated decryption. Retrying the same invitation while awaiting a response keeps the original pending session. A different signed request for an established chat raises a warning and leaves that chat intact.

The session fingerprint changes with the first message of each new DH chain. The sender updates the code after encryption and the recipient after successful authenticated decryption. Codes can differ in transit. Further messages in the same chain and delayed messages from older chains leave the code unchanged.

Both clients derive a display value at the point where their root keys match. On receipt, this is the intermediate DH result before generating the next sending chain. The client stores only the display value derived with `HKDF-Expand` using the label `PatronusDisplayCheckpoint|v1` and the session UID. The version 3 fingerprint binds that value to the UID and the two Ed25519 public keys in initiator and responder order.

Update both clients before comparing codes. Older profiles lack the display value. Exchange messages in both directions and wait for delivery. Matching codes alone do not mark a contact as trusted.

Acknowledging `FORWARD_LIVE` deletes the queued item. The client acknowledges processed frames and leaves undecryptable messages in the mailbox. It retains digests of the last 128 accepted encrypted frames per contact to acknowledge identical retries after a lost ACK. Deleting a contact removes those digests.

### Local verification

Each session starts unverified. Compare all 20 digits in person or over another trusted channel. Choose **Verify** to enter the other person's code. **Skip** immediately grants the same trust and is intended for users who already compared the digits manually. A typing error leaves the chat intact. If the code changes while you type, compare the new code.

The profile records the verified session UID against the server and contact identity key. Normal chain changes and restarts preserve trust. A new session starts over. Key revocation clears trust and prevents verification. The status stays local to the profile, including any full copy of it.

**Codes do not match** asks for confirmation before removing the local contact, history, session and queued attachments. Exports and separate copies in Saved Messages and the Secret vault remain intact. This action leaves the other device alone. The other person must also remove the old chat before reconnecting.

## Voice and video calls over separate TCP connections

Protocol 5 requires a coordinated client and server update. If a reverse
proxy terminates TLS, forward WebSocket upgrades for the chat route,
`/media/audio` and `/media/video` to the same server process. Preserve the
`Authorization`, `X-Protocol-Version`, `X-Prekey-Inventory` and `X-Call-Video` headers. The relay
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
