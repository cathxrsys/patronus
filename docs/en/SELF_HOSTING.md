# Host a Patronus relay

[Patronus](../../README.md) · [Русский](../ru/SELF_HOSTING.md) · [All settings](SERVER_CONFIG.md)

Each communication channel is deployed independently. Clients then work with their own chosen server. Because of that, the system is not centered around a single universal server endpoint, and large-scale blocking is fundamentally harder than with centralized messengers.

If you use the messenger seriously, deploy your own server.

## Install

Use a Debian or Ubuntu host with systemd, AMD64 or ARM64, and sudo. For the simplest setup point a DNS name to this machine, make TCP 80 and 443 reachable and install `curl` and `ca-certificates` if missing.

```bash
curl -fsSL https://raw.githubusercontent.com/cathxrsys/patronus/main/server_install.sh -o server_install.sh &&
chmod +x server_install.sh &&
sudo ./server_install.sh
```

[Review the script](../../server_install.sh) before running it with privileges. It downloads the latest matching binary, checks the SHA-256 digest from GitHub and starts a systemd service as `patronus`. Go and a full clone are unnecessary.

1. Enter a DNS name or IPv4, then the HTTPS port. The default is 443.
2. Choose `auto` for Let’s Encrypt with a domain. The server accepts the CA terms and persists renewals in `/var/lib/patronus/acme-cache`. Validation needs public port 80 or direct TLS on 443. Choose `files` for existing PEM paths readable by the service, including on an IP address. Use `test` only for a temporary self-signed certificate.
3. **Open is the default.** Choose `private` for invitations and paste the public key from **Settings → Profile**. Never enter your recovery phrase. [Membership rules](SERVER_CONFIG.md#membership)
4. Use `local` for a new PostgreSQL database and role named `patronus` with a generated password. For an existing dedicated database choose `existing` and enter its connection string. Its user needs permission to create the schema. Keep the config private.

## Check the connection

```sh
sudo patronus-server status
sudo patronus-server logs
```

Certificate issuance can finish after startup. Set **Settings → General → Server Address** to the printed address, for example `chat.example.org:443`. Check **Diagnostics** and send a [test message](GETTING_STARTED.md). A regular browser can receive **403** on `/` when no fallback page is configured. This is expected.

## Manage

- Edit `/etc/patronus/config.json`, then use `sudo patronus-server restart`. Other commands include `start` and `stop`.
- `sudo patronus-server update` replaces the binary from GitHub and restarts it when changed. `rollback` restores the previous binary after an update. Database changes persist. Update clients and server together when the protocol changes.
- Optional `sudo patronus-server backup` pauses the local relay and archives the installer-managed database, `/etc/patronus` and `/var/lib/patronus` in `/var/backups`. Protect the archive like a password. External databases and paths require separate backups.
- `sudo patronus-server uninstall` asks for confirmation and removes the service and programs. It preserves configuration, account, database and stored files. Running the installer again restores the service.

A fresh relay can replace an old one. Share the new address and invitations if needed. Undelivered messages, pending attachments and membership stay on the old relay. Delivered chat history lives on the clients.

## Manual start

For a standalone binary, prepare a PostgreSQL role and database, then adapt [config.example.json](../../server/config.example.json). Set your domain, database password and writable storage path. Keep the working directory writable for automatic certificates. Use ports the service account can bind.

```sh
sudo -u postgres createuser --pwprompt patronus
sudo -u postgres createdb --owner=patronus patronus
```

From the repository root, with Go 1.22.2 or newer and the edited config in `server/config.json`, run the server in the foreground.

```sh
cd server
go build -o patronus-server .
./patronus-server --config ./config.json
```

If using a reverse proxy, send WebSocket upgrades for `/`, `/media/audio` and `/media/video` to the same TLS backend. Forward `/files`, `/files/*` and `/fcm/client-config` there too. Preserve [required headers](PROTOCOL.md) and omit credentials from logs.
