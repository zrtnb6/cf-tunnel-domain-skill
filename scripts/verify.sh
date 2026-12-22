#!/usr/bin/env bash
# Verify a tunnel hostname from the public side.
# Usage: verify.sh <domain> [path] [retries]
# Success is NOT "HTTP 200": 302/401/404 from the backend are healthy.
# Failure means DNS does not resolve, or the edge returns a tunnel error
# (1033/530) or a gateway error (502/503/504) after retries.
set -u

DOMAIN="${1:-}"
PATH_PART="${2:-/}"
RETRIES="${3:-6}"
if [ -z "$DOMAIN" ]; then
  echo "usage: $0 <domain> [path] [retries]" >&2
  exit 2
fi
case "$PATH_PART" in /*) ;; *) PATH_PART="/$PATH_PART" ;; esac
URL="https://$DOMAIN$PATH_PART"

attempt=1
while [ "$attempt" -le "$RETRIES" ]; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$URL" 2>/dev/null || true)"
  [ -n "$code" ] || code="000"
  case "$code" in
    000)
      echo "attempt $attempt: no response (DNS or connection); retrying..."
      ;;
    502|503|504|530|1033)
      echo "attempt $attempt: HTTP $code (tunnel/edge error); retrying..."
      ;;
    *)
      echo "OK: $URL answered HTTP $code"
      echo "    (302/401/404 can be the backend's normal answer; compare with the local response)"
      exit 0
      ;;
  esac
  attempt=$((attempt + 1))
  [ "$attempt" -le "$RETRIES" ] && sleep 10
done

echo "FAIL: $URL did not answer healthily after $RETRIES attempts."
echo "Check: tunnel connector running? public hostname points at the right"
echo "local port? backend answering locally? For remotely managed tunnels,"
echo "remember local config.yml ingress is ignored."
exit 1
