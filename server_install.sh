#!/usr/bin/env bash
# A standalone installer. The installed copy manages the systemd service.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
service=patronus-server.service
unit=/etc/systemd/system/$service
manager=/usr/local/sbin/patronus-server
binary=/usr/local/lib/patronus/server
config=/etc/patronus/config.json
state=/var/lib/patronus
repo=cathxrsys/patronus

fail() { echo "Patronus: $*" >&2; exit 1; }

download_server() {
    local arch asset url digest
    arch=$(dpkg --print-architecture)
    case "$arch" in amd64|arm64) ;; *) fail "Unsupported architecture: $arch" ;; esac
    asset=patronus-server-linux-$arch
    echo "Downloading $asset from GitHub Releases..."
    local -a fetch=(curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 --max-time 180)
    "${fetch[@]}" "https://api.github.com/repos/$repo/releases/latest" -o "$work/release"
    url=$(jq -er --arg name "$asset" '.assets[] | select(.name == $name) | .browser_download_url' "$work/release") ||
        fail "$asset missing from the latest release"
    digest=$(jq -er --arg name "$asset" '.assets[] | select(.name == $name) | .digest' "$work/release") ||
        fail "GitHub did not provide a checksum"
    [[ $url == "https://github.com/$repo/releases/download/"*"/$asset" && $digest =~ ^sha256:[a-f0-9]{64}$ ]] ||
        fail "Unexpected asset URL or SHA-256 digest"
    "${fetch[@]}" "$url" -o "$work/server"
    echo "${digest#sha256:}  $work/server" | sha256sum --check --status || fail "SHA-256 mismatch"
    echo "Verified $(jq -r .tag_name "$work/release") ($arch)."
}

# A running systemd unit alone does not mean PostgreSQL and the listener are ready.
ready() {
    local pid port
    port=$(jq -er '.port // 443' "$config") || return 1
    for _ in {1..30}; do
        pid=$(systemctl show -p MainPID --value "$service")
        if [[ $pid =~ ^[1-9][0-9]*$ ]] && ss -Hltnp "sport = :$port" | grep -F "pid=$pid," >/dev/null; then
            return 0
        fi
        sleep 1
    done
    echo "Check sudo patronus-server logs" >&2
    return 1
}

ask_settings() {
    local default_tls label
    read -rp "Public DNS name or IPv4 (no https:// or port): " host
    host=${host,,}
    if [[ $host =~ ^[0-9.]+$ ]]; then
        [[ $host =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || fail "Invalid IPv4"
        for label in ${host//./ }; do
            [[ $label == 0 || $label != 0* ]] || fail "Invalid IPv4"
            (( 10#$label < 256 )) || fail "Invalid IPv4"
        done
        san=IP:$host
        default_tls=files
    else
        [[ $host == *.* && $host != .* && $host != *. && $host != *..* && ${#host} -le 253 ]] ||
            fail "Enter a fully qualified domain name"
        IFS=. read -ra labels <<< "$host"
        for label in "${labels[@]}"; do
            [[ $label =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || fail "Invalid DNS name"
        done
        san=DNS:$host
        default_tls=auto
    fi
    read -rp "HTTPS port [443]: " port
    port=${port:-443}
    [[ $port =~ ^[1-9][0-9]{0,4}$ && $port -le 65535 ]] || fail "Invalid port"
    echo "TLS: auto = Let's Encrypt (DNS required), files = existing PEM files, test = self-signed."
    read -rp "TLS mode [$default_tls]: " tls
    tls=${tls:-$default_tls}
    http=false
    domain=
    cert=
    key=
    case "$tls" in
        auto)
            [[ $san == DNS:* ]] || fail "Automatic TLS requires a domain"
            domain=$host
            [[ $port != 80 ]] || fail "Automatic TLS uses port 80 for HTTP"
            http=true
            echo "Point DNS to this server and allow inbound TCP 80 or 443 for Let's Encrypt."
            ;;
        files)
            read -rp "Absolute certificate chain path: " cert
            read -rp "Absolute private key path: " key
            [[ $cert == /* && $key == /* && -f $cert && -f $key ]] || fail "Expected existing PEM files"
            ;;
        test)
            echo "Test only. This certificate is self-signed."
            cert=/etc/patronus/server.crt
            key=/etc/patronus/server.key
            ;;
        *) fail "Unknown TLS mode" ;;
    esac
    echo "Open access grants full membership to any authenticated Patronus user."
    read -rp "Access [open/private, default open]: " access
    access=${access:-open}
    member=
    case "$access" in
        open) ;;
        private)
            read -rp "Your public key (Settings > Profile, 64 hex digits): " member
            [[ $member =~ ^[a-fA-F0-9]{64}$ ]] || fail "Invalid public key"
            ;;
        *) fail "Unknown access mode" ;;
    esac
    read -rp "PostgreSQL [local/existing, default local]: " db
    db=${db:-local}
    case "$db" in
        local) ;;
        existing)
            read -rsp "Connection string for a dedicated database (hidden): " dsn
            echo
            [[ -n $dsn ]] || fail "Missing database connection string"
            ;;
        *) fail "Unknown database option" ;;
    esac
}

setup_database() {
    systemctl enable --now postgresql
    local password
    password=$(openssl rand -hex 32)
    # Never reset the password of an existing role or reuse an unrelated database.
    runuser -u postgres -- psql -X -v ON_ERROR_STOP=1 -d postgres <<SQL
DO \$\$ BEGIN
    IF EXISTS (SELECT FROM pg_database WHERE datname = 'patronus') THEN
        RAISE EXCEPTION 'Database patronus exists. Select existing instead.';
    END IF;
END \$\$;
CREATE ROLE patronus LOGIN PASSWORD '$password';
CREATE DATABASE patronus OWNER patronus;
SQL
    dsn="host=127.0.0.1 port=5432 dbname=patronus user=patronus password=$password sslmode=disable"
}

write_unit() {
    cat > "$unit" <<'UNIT'
[Unit]
Description=Patronus relay
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
User=patronus
Group=patronus
StateDirectory=patronus
StateDirectoryMode=0750
WorkingDirectory=/var/lib/patronus
ExecStartPre=/usr/bin/jq -e "type == \"object\" and (.db_connection_string | type == \"string\")" /etc/patronus/config.json
ExecStart=/usr/local/lib/patronus/server --config /etc/patronus/config.json
Restart=on-failure
RestartSec=5
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
UMask=0077

[Install]
WantedBy=multi-user.target
UNIT
    chmod 644 "$unit"
    systemctl daemon-reload
    systemctl enable --now "$service"
    ready
}

install_server() {
    local self file occupied
    self=$(realpath "$0")
    cd /
    # shellcheck disable=SC1091
    source /etc/os-release
    [[ $ID == debian || $ID == ubuntu ]] || fail "Use Debian or Ubuntu with systemd"
    for file in "$unit" "$manager" "$binary" "$config" /etc/patronus/server.{crt,key}; do
        [[ ! -e $file && ! -L $file ]] || fail "$file exists. Installation stopped without overwriting it."
    done
    if getent passwd patronus >/dev/null || getent group patronus >/dev/null; then
        fail "OS user or group patronus already exists"
    fi
    ask_settings
    export DEBIAN_FRONTEND=noninteractive
    export DEBIAN_PRIORITY=critical
    apt-get -o Acquire::Retries=3 update -qq
    apt-get install -y --no-install-recommends curl ca-certificates jq openssl iproute2
    occupied=$(ss -Hltn "sport = :$port")
    [[ -z $occupied ]] || fail "TCP $port is already in use"
    if [[ $http == true && -n $(ss -Hltn 'sport = :80') ]]; then
        [[ $port == 443 ]] || fail "TCP 80 is busy. Use 443 for automatic TLS or supply certificates."
        echo "TCP 80 is busy. Using TLS-ALPN on 443."
        http=false
    fi
    download_server
    if [[ $db == local ]]; then
        apt-get install -y --no-install-recommends postgresql
        setup_database
    fi
    useradd --system --user-group --home-dir "$state" --no-create-home --shell /usr/sbin/nologin patronus
    install -d -m 750 -o root -g patronus /etc/patronus
    if [[ $tls == test ]]; then
        openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 30 \
            -subj "/CN=$host" -addext "subjectAltName=$san" -out "$cert" -keyout "$key"
        chown root:patronus "$cert" "$key"
        chmod 640 "$cert" "$key"
    fi
    printf '%s' "$dsn" | jq -Rs --arg domain "$domain" --argjson port "$port" --argjson http "$http" \
        --arg cert "$cert" --arg key "$key" --arg member "${member,,}" '{
        id:"default", ip:"0.0.0.0", port:$port, http_enable:$http,
        db_connection_string:., db_schema:"patronus_{id}",
        file_storage_path:"/var/lib/patronus/files/{id}",
        members:(if $member == "" then [] else [$member] end)
    } + (if $domain != "" then {domain:$domain} else {ssl_cert_file:$cert, ssl_key_file:$key} end)' > "$work/config"
    install -m 640 -g patronus "$work/config" "$config"
    install -D -m 755 "$work/server" "$binary"
    install -D -m 755 "$self" "$manager"
    touch /etc/patronus/installed
    if [[ $db == local ]]; then touch /etc/patronus/local-db; fi
    write_unit
    echo "Patronus is listening on $host:$port ($access). Config: $config"
    if [[ $tls == auto ]]; then
        echo "Certificate issuance runs in the background. Check sudo patronus-server logs if TLS is unavailable."
    fi
    echo "Settings > General > Server Address: $host:$port"
    echo "Manage with sudo patronus-server help"
}

replace_server() {
    local source=$1
    if cmp -s "$source" "$binary"; then
        echo "This build is already installed."
        return
    fi
    install -m 755 "$source" "$binary.new"
    cp -p "$binary" "$binary.previous"
    mv -f "$binary.new" "$binary"
    if systemctl restart "$service" && ready; then
        echo "Server replaced. Configuration and data retained."
    else
        mv -f "$binary.previous" "$binary"
        systemctl restart "$service"
        fail "New server failed to start. Restored the previous binary."
    fi
}

backup() {
    local archive
    [[ -f /etc/patronus/local-db ]] || fail "Back up external PostgreSQL with your database provider."
    archive=/var/backups/patronus-$(date -u +%Y%m%dT%H%M%SZ).tar.gz
    [[ ! -e $archive ]] || fail "Archive already exists"
    echo "Temporarily stopping the relay for a consistent local snapshot."
    if systemctl is-active --quiet "$service"; then
        resume=true
        systemctl stop "$service"
    fi
    (cd / && runuser -u postgres -- pg_dump -Fc patronus) > "$work/database.dump"
    tar -czf "$work/backup" -C "$work" database.dump -C / etc/patronus var/lib/patronus
    install -D -m 600 "$work/backup" "$archive"
    echo "Backup includes secrets. Store securely: $archive"
}

uninstall() {
    local answer
    read -rp "Remove the service and programs, keeping configuration, data, PostgreSQL and user? Type REMOVE: " answer
    [[ $answer == REMOVE ]] || fail "Cancelled"
    systemctl disable --now "$service"
    rm -f "$unit" "$binary" "$binary.previous" "$manager"
    systemctl daemon-reload
    echo "Retained $config, $state, database and OS user. Run the installer again to restore the service."
}

cleanup() {
    rm -rf -- "$work"
    if [[ $resume == true ]]; then systemctl start "$service"; fi
}

action=${1:-help}
if [[ $# == 0 && ${0##*/} != patronus-server ]]; then action=install; fi
case "$action" in
    help|-h|--help)
        echo "sudo ./server_install.sh"
        echo "sudo patronus-server {status|start|stop|restart|logs|update|rollback|backup|uninstall}"
        exit 0 ;;
    status) exec systemctl --no-pager status "$service" ;;
    logs) exec journalctl -u "$service" -n 100 --no-pager ;;
esac
[[ $EUID == 0 ]] || fail "Run with sudo."
[[ -d /run/systemd/system ]] || fail "systemd must be running."
exec 9>/run/patronus-server.lock
flock -n 9 || fail "Another management operation is in progress"
work=$(mktemp -d)
resume=false
trap cleanup EXIT
case "$action" in
    install)
        if [[ -f /etc/patronus/installed && -f $config && ! -e $unit && ! -e $binary && ! -e $manager ]]; then
            download_server
            install -D -m 755 "$work/server" "$binary"
            install -D -m 755 "$0" "$manager"
            write_unit
        else
            install_server
        fi ;;
    start|restart) systemctl "$action" "$service"; ready ;;
    stop) systemctl stop "$service" ;;
    update) download_server; replace_server "$work/server" ;;
    rollback) [[ -f $binary.previous ]] || fail "No previous binary"; replace_server "$binary.previous" ;;
    backup) backup ;;
    uninstall) uninstall ;;
    *) fail "Unknown command. Run patronus-server help." ;;
esac
