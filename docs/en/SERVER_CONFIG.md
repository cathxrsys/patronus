# Server configuration

[Patronus](../../README.md) · [Русский](../ru/SERVER_CONFIG.md) · [Installation](SELF_HOSTING.md) · [Example JSON](../../server/config.example.json)

The installer writes `/etc/patronus/config.json`. The standalone binary reads `./config.json` or the file specified by `--config`. Fields present in JSON override matching CLI flags. With an unreadable or malformed file the standalone server falls back to CLI values and built-in defaults. Check logs before accepting traffic. The installed service checks JSON before startup.

## Membership

**Open** is the default. Every authenticated identity is a full member. For invitation-based access use a nonempty `members` array containing your 64-character public key from **Settings → Profile**. Share your contact code or QR privately. A new contact has a provisional session until enrolled by a member.

The server seeds PostgreSQL on startup. Removing a key from the JSON does not revoke a stored membership. Clearing all entries turns off the membership requirement. For open deployments, choose storage limits appropriate to the disk.

## TLS and routing

Set `domain` and omit both PEM fields to use Let’s Encrypt. Otherwise provide both files. Keep them readable by the service outside home and temporary directories. The installer disables HTTP for file and test modes. It can also disable HTTP when port 80 is busy and 443 handles validation.

The relay handles WebSocket upgrades, authenticated file transfers and FCM. Unauthenticated API requests may be forwarded to the configured fallback. Only point it at a trusted service. With no fallback or redirect a normal visit to `/` returns 403.

## Fields

These are [binary defaults](../../server/internal/config/config.go). The installer sets schema `patronus_{id}`, storage `/var/lib/patronus/files/{id}` and its own database credentials. A dash means unset.

| JSON field | Default | Meaning |
| --- | --- | --- |
| `id` | `default` | Instance name. Use letters, digits, underscores or hyphens. |
| `ip` | `0.0.0.0` | Local bind address. |
| `port` | `443` | TLS port for chat, calls and file transfers. |
| `domain` | — | Public DNS name for automatic TLS. |
| `http_enable` | `true` | Redirect HTTP on port 80 to HTTPS and handle HTTP validation. |
| `ssl_cert_file` | `./server.crt` | PEM certificate chain in manual mode. |
| `ssl_key_file` | `./server.key` | Matching private key in manual mode. |
| `proxy_target` | — | HTTP(S) fallback origin. The upstream receives the original Authorization header. |
| `redirect_target` | — | HTTP(S) destination for a 302 from an ordinary request to exactly /. Takes precedence over proxy_target. |
| `db_connection_string` | `DSN¹` | PostgreSQL connection string for a dedicated database. |
| `db_schema` | `coreserver_{id}` | PostgreSQL schema. A hyphen in the substituted ID becomes an underscore. |
| `db_connection_pool_size` | `16` | Database pool size. |
| `file_storage_path` | `/srv/coreserver/files/` | Writable directory. The server replaces {id} or appends the ID. |
| `file_ttl_seconds` | `604800` | Attachment retention in seconds. Seven days by default. Values ≤ 0 disable expiry. |
| `max_file_size` | `0` | Per-upload limit in bytes. Zero means unlimited. |
| `max_storage_size` | `0` | Total attachment storage limit in bytes. Zero means unlimited. |
| `members` | `[]` | Initial member public keys in hex. Empty enables open access. |
| `tree_max_members` | `-1` | Cap on enrollment. Negative values disable it. |
| `tree_max_depth` | `-1` | Reserved. No depth check. |
| `tree_max_fanout` | `-1` | Reserved. No fan-out check. |
| `prekey_rate_per_minute` | `30` | Prekeys per target identity per minute. Values ≤ 0 disable this limit. |
| `provisional_deposit_budget` | `8` | Stored events per provisional session. Negative values disable the limit. |
| `fcm_client_config_file` | — | Path to public Android google-services.json. |
| `fcm_service_account_file` | — | Path to private Firebase service-account JSON. |
| `fcm_project_id` | — | Firebase project ID, derived if omitted. |
| `fcm_api_key` | — | Client API key, derived if omitted. |
| `fcm_app_id` | — | Android app ID, derived if omitted. |
| `fcm_request_timeout_seconds` | `10` | Outbound FCM timeout in seconds. |
| `debug` | `false` | Verbose logs. Treat them as private. |

¹ `host=127.0.0.1 port=5432 dbname=coreserver user=coreuser password=corepass`

Replace this development DSN. The local installer generates a fresh password.

## Optional Android push

Register the Android app in Firebase. Download the public client config and create a service account with permission to send FCM messages. Set both paths and restart. Authenticated members fetch the client config from `GET /fcm/client-config`. The private service account stays on the server. With both paths empty push is off and the endpoint returns 204 to a member.

```json
{
  "fcm_client_config_file": "/etc/patronus/google-services.json",
  "fcm_service_account_file": "/etc/patronus/firebase-service-account.json"
}
```
