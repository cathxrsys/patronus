# Security model

[Patronus](../../README.md) · [Русский](../ru/SECURITY_MODEL.md)

The main idea of this messenger should be understood clearly: it is built around privacy and secrecy of correspondence first. Feature parity with mass-market messengers is not the primary goal. Confidentiality is.

## What the relay sees

Clients encrypt messages, files, call media and profile information such as avatars, names and bios end to end. The relay can observe public keys, IP addresses, communication partners, timing and delivery information. It stores membership records, queued ciphertext, encrypted attachments and registered push tokens.

The server can deliver encrypted messages to an offline recipient when they return. File retention defaults to seven days. The local profile holds the conversation history. Anyone controlling an unlocked endpoint may be able to read it.

The ratchet layer in this project follows the same core principles as PQDH and Double Ratchet in Signal, adapted to this codebase and deployment model.

## Local data protection

The local password is optional. End-to-end encryption works with or without it.

- **With a password**, Patronus uses SQLCipher to encrypt the local database, including chat history, the account's private key and attachment keys. The recovery phrase cannot unlock this database if you forget the password.
- **Without a password**, the database is unencrypted. New attachments are still stored encrypted, but anyone who copies the database can read the keys needed to decrypt them. There is no default password.

The password covers data stored inside Patronus. Original files and exported copies remain outside this protection.

You can lock Patronus manually or set an inactivity timer. **Full lock** closes the database and disconnects the client. **Lock interface only** keeps the database open and keys in memory so the client can receive messages and calls. Unlock the app to answer a call. A password-protected profile always starts fully locked, even if you selected interface-only locking.

[Limitations and security reporting](../../SECURITY.md) · [Protocol](PROTOCOL.md)
