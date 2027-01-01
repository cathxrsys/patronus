# Your first conversation

[Patronus](../../README.md) · [Русский](../ru/GETTING_STARTED.md)

## 1. Install a client

Choose your device in [Downloads](../../README.md#downloads).

| Device | First launch |
| --- | --- |
| Windows | Save `patronus.exe` in a writable folder and run it. Keep the adjacent `PatronusData` folder with your profile. |
| Linux | In the download directory run `chmod +x patronus-x86_64.AppImage`, then `./patronus-x86_64.AppImage`. The profile lives beside the file. |
| macOS | On Apple Silicon open the PKG and launch Patronus from Applications. If macOS blocks an unverified package, verify its origin before proceeding. |
| Android | On ARM64 open the downloaded APK and review the system installer prompt. |

## 2. Create and protect your account

Create a profile and write down your recovery phrase in order. Keep it private, including from the relay operator. Confirm that you saved it. Names are optional.

**The phrase restores your identity.** Your conversations and attachments are local. Before replacing a device, keep a separate copy of the complete profile where possible. Retain the local password separately. Neither the relay nor a recovery phrase can unlock a protected profile.

Set a password under **Settings → Security**. Full lock disconnects and closes the database. Interface-only lock keeps the database open to receive calls and messages. [Details](SECURITY_MODEL.md)

## 3. Connect

**A friend invited you.** Open **Scan QR** or paste the entire contact code into **Add contact**. Verify who sent it, then choose **Start session**. A new profile replaces `localhost:443` with that relay. An existing home server stays selected.

**You run the server.** [Install the relay](SELF_HOSTING.md). For private access copy **Settings → Profile → Public key** into the installer. In **Settings → General → Server Address**, save the address, for example `chat.example.org:443`. Wait until connected, open **My QR** and send your invitation privately. **Rotate invite** replaces the invitation for future contacts.

## 4. Send a message

Open the conversation and send a short message. Ask your contact to reply. In **Diagnostics** check DNS, port, authentication and synchronization if the connection stalls. Both peers and the relay need compatible protocol versions.

<a href="../assets/screenshots/mobile-chats.png"><img src="../assets/screenshots/mobile-chats.png" alt="Conversation list" width="190"></a>
<a href="../assets/screenshots/mobile-chat.png"><img src="../assets/screenshots/mobile-chat.png" alt="Chat with a voice message and an attachment" width="190"></a>
