#!/usr/bin/env bash
# Read-only preflight for cf-tunnel-domain. Changes nothing.
# Usage: preflight.sh <domain> [backend-url]
# Exit 0 = ready, 1 = a precondition failed, 2 = usage error.
set -u

DOMAIN="${1:-}"
BACKEND="${2:-}"
if [ -z "$DOMAIN" ]; then
  echo "usage: $0 <domain> [backend-url]" >&2
  exit 2
fi

fail=0

# 1) NS chain: walk up the labels until NS records appear.
echo "== DNS hosting for $DOMAIN =="
host="$DOMAIN"
ns=""
while [ -n "$host" ]; do
  if command -v dig >/dev/null 2>&1; then
    ns="$(dig +short NS "$host" 2>/dev/null | head -5)"
  elif command -v nslookup >/dev/null 2>&1; then
    ns="$(nslookup -type=NS "$host" 2>/dev/null | awk '/nameserver =/ {print $NF}' | head -5)"
  else
    echo "WARN: neither dig nor nslookup found; cannot check NS records"
    break
  fi
  [ -n "$ns" ] && break
  case "$host" in
    *.*) host="${host#*.}" ;;
    *) host="" ;;
  esac
done
if [ -n "$ns" ]; then
  echo "NS at $host:"
  echo "$ns" | sed 's/^/  /'
  if echo "$ns" | grep -qi 'ns\.cloudflare\.com'; then
    echo "OK: zone is hosted on Cloudflare"
  else
    echo "FAIL: zone is not hosted on Cloudflare; public hostnames cannot be created"
    fail=1
  fi
elif command -v dig >/dev/null 2>&1 || command -v nslookup >/dev/null 2>&1; then
  echo "FAIL: no NS records found for $DOMAIN or its parents"
  fail=1
fi

# 2) Backend reachability (any HTTP status counts as "listening").
if [ -n "$BACKEND" ]; then
  echo "== Backend $BACKEND =="
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$BACKEND" 2>/dev/null || true)"
  [ -n "$code" ] || code="000"
  if [ "$code" = "000" ]; then
    echo "FAIL: backend did not answer (connection refused/timeout). Fix the service first."
    fail=1
  else
    echo "OK: backend answered HTTP $code (302/401/404 are fine; something is listening)"
  fi
fi

# 3) cloudflared presence (host binary or distroless container).
echo "== cloudflared =="
if command -v cloudflared >/dev/null 2>&1; then
  echo "OK: $(command -v cloudflared) ($(cloudflared --version 2>/dev/null | head -1))"
elif command -v docker >/dev/null 2>&1 && docker ps --filter name=cloudflared --format '{{.Names}}' 2>/dev/null | grep -q .; then
  echo "INFO: no host binary, but a cloudflared container is running."
  echo "      If it is distroless, copy the binary out:"
  echo "      docker cp <container>:/usr/local/bin/cloudflared /usr/local/bin/cloudflared"
else
  echo "INFO: cloudflared not found; run scripts/install-cloudflared.sh (supports --dry-run)"
fi

# 4) Existing login certificate: reuse it, never delete it.
echo "== Existing authorization =="
found=""
for p in "$HOME/.cloudflared/cert.pem" /root/.cloudflared/cert.pem; do
  if [ -f "$p" ]; then found="$p"; break; fi
done
if [ -n "$found" ]; then
  echo "OK: $found exists; host is already authorized, skip 'cloudflared login'."
  echo "    Do NOT delete it to start fresh."
else
  echo "INFO: no cert.pem found; the local-login path will need the OAuth link flow,"
  echo "      or use the MCP/API path which needs no local certificate."
fi

exit "$fail"
