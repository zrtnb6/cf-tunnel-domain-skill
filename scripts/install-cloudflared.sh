#!/usr/bin/env bash
# Install the cloudflared binary on Linux, verifying the SHA-256 digest
# that GitHub publishes for the release asset.
# Usage: install-cloudflared.sh [--dry-run] [install-dir]
# Env:   CLOUDFLARED_VERSION=2026.12.2  pin a version (default: latest)
set -euo pipefail

DRY_RUN=0
INSTALL_DIR="/usr/local/bin"
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    *) INSTALL_DIR="$arg" ;;
  esac
done

case "$(uname -m)" in
  x86_64|amd64) ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  armv7l|armhf) ARCH="armhf" ;;
  armv6l|arm) ARCH="arm" ;;
  i386|i686) ARCH="386" ;;
  *) echo "ERROR: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

ASSET="cloudflared-linux-$ARCH"
VERSION="${CLOUDFLARED_VERSION:-}"
if [ -n "$VERSION" ]; then
  API="https://api.github.com/repos/cloudflare/cloudflared/releases/tags/$VERSION"
else
  API="https://api.github.com/repos/cloudflare/cloudflared/releases/latest"
fi

echo "==> Resolving $ASSET from $API"
META="$(curl -fsSL "$API")"
# Extract the asset's download URL and sha256 digest without assuming jq.
read -r URL DIGEST <<EOF
$(printf '%s' "$META" | python3 -c '
import json, sys
asset = sys.argv[1]
data = json.load(sys.stdin)
for a in data.get("assets", []):
    if a.get("name") == asset:
        print(a["browser_download_url"], (a.get("digest") or "").removeprefix("sha256:"))
        break
else:
    sys.exit("asset not found: " + asset)
' "$ASSET")
EOF

if [ -z "${URL:-}" ]; then
  echo "ERROR: could not resolve download URL for $ASSET" >&2
  exit 1
fi
echo "    url:    $URL"
echo "    sha256: ${DIGEST:-<not published>}"
echo "    target: $INSTALL_DIR/cloudflared"

if [ "$DRY_RUN" = "1" ]; then
  echo "==> Dry run; nothing downloaded or installed."
  exit 0
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
curl -fsSL -o "$TMP" "$URL"

if [ -n "${DIGEST:-}" ]; then
  echo "$DIGEST  $TMP" | sha256sum -c - >/dev/null
  echo "==> SHA-256 verified"
else
  echo "WARN: no digest published for this asset; skipping verification" >&2
fi

mkdir -p "$INSTALL_DIR"
install -m 0755 "$TMP" "$INSTALL_DIR/cloudflared"
"$INSTALL_DIR/cloudflared" --version
echo "==> Installed to $INSTALL_DIR/cloudflared"
