#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
arch="${GOARCH:-amd64}"
case "$arch" in
    amd64|arm64) ;;
    *) echo "Use GOARCH=amd64 or GOARCH=arm64" >&2; exit 2 ;;
esac

out="${ARTIFACTS_DIR:-$PWD/artifacts/linux/release}"
mkdir -p "$out"
binary="$out/patronus-server-linux-$arch"
CGO_ENABLED=0 GOOS=linux GOARCH="$arch" go build -trimpath -ldflags="-s -w" -o "$binary" .
echo "Linux server: $binary"
