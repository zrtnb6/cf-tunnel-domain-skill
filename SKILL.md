---
name: cf-tunnel-domain
description: Expose a self-hosted service running on a server through a public HTTPS domain via Cloudflare Tunnel. Use when the user wants a public domain for a service on their VPS/NAS/home server through Cloudflare (e.g. "给服务器上的 xxx 设置域名", "把 xxx 用 CF 隧道绑到 zzz", "give my service a public HTTPS domain via Cloudflare"). MCP/API-first with a local cloudflared fallback; idempotent, never deletes existing credentials, and verifies from the public side.
---

# Cloudflare Tunnel domain for a self-hosted service

Give a service that already runs on a server (Docker container, systemd unit,
or bare process) a public HTTPS hostname through Cloudflare Tunnel — no
certificates to manage, no inbound ports to open.

## Positioning: do not compete with Cloudflare's own MCP

If the agent already has Cloudflare MCP or API access, that tooling can
create tunnels, public hostnames, and DNS records by itself. This skill's
job is the orchestration around it:

1. Decide which path applies (MCP/API vs local `cloudflared`).
2. Handle the server-local half (install/register `cloudflared`, systemd).
3. Reuse what already exists instead of creating a new tunnel per service.
4. Never destroy existing credentials, and make every step safe to re-run.
5. Ask about Cloudflare Access before exposing anything sensitive.
6. Verify from the public side, not from the server itself.

## Preconditions (check first; stop and tell the user if unmet)

1. The domain's DNS is hosted on Cloudflare (NS records point to
   `*.ns.cloudflare.com`). Otherwise `route dns` / public hostnames cannot
   work; tell the user to move the zone to Cloudflare or pick another way
   to expose the service (Tailscale, reverse proxy + own certificate).
2. SSH access to the server, with `sudo` if a system service is needed.
3. The user can sign in to the Cloudflare account (only needed for the
   local-login path; the user clicks the auth link themselves).

Run the read-only preflight before changing anything:

```bash
scripts/preflight.sh <domain> [backend-url]   # e.g. svc.example.com http://localhost:8081
```

It checks the NS chain, whether the backend answers locally, whether
`cloudflared` is present, and whether a login certificate already exists.
It changes nothing.

## Step 0 — Locate the server and the backend

- Server connection: use whatever the user/workspace already provides
  (SSH config, a servers file, or ask for host/user/port/key). Never ask
  the user to paste a password into chat; prefer key-based SSH.
- Backend address (what ingress will point at):
  - If the user gave one (e.g. `http://localhost:8081`), use it.
  - Otherwise infer on the server:
    ```bash
    docker ps --filter "name=<service>" --format '{{.Names}} | {{.Ports}}'
    ss -tlnp   # for non-Docker processes
    ```
  - Ingress should point at the **host-side** address
    (`http://localhost:<host-port>`), because the tunnel connector runs on
    the host, not inside the container network.
- Confirm the backend actually answers before wiring DNS to it:
  `curl -sI http://localhost:<port>/` — any HTTP status (200, 302, 401,
  404) proves something is listening; connection refused means stop and
  fix the service first.

## Step 1 — Ask about exposure before going public

A tunnel hostname is reachable by anyone who knows it. If the service is
an admin panel, dashboard, or anything with a login the user cares about,
ask whether to put **Cloudflare Access** in front of it (Zero Trust →
Access → Applications; email/one-time-PIN or IdP login). Offer it, do not
silently expose, and do not silently add Access either — it changes how
the user and their clients connect.

## Step 2 — Choose the path

### Path A (preferred): Cloudflare MCP / API available

Use a **remotely managed** tunnel:

1. List existing tunnels first. If a healthy tunnel already runs on this
   server, **reuse it** and just add a public hostname
   (`<domain>` → `http://localhost:<port>`). One tunnel can serve many
   hostnames; do not create a tunnel per service.
2. Only create a new tunnel when none exists for this host. Then install
   the connector on the server with the tunnel token and register it as a
   service (the dashboard/MCP provides the exact command). The token is a
   secret: pass it on the server only, never echo it back into chat logs
   or commit it anywhere.
3. Add the public hostname. This creates the DNS record automatically.
4. Note: for remotely managed tunnels, a local `config.yml` ingress section
   is **ignored** — hostnames are managed in Cloudflare, not in the file.
   Editing local ingress and wondering why nothing changed is the classic
   trap here.

### Path B (fallback): local `cloudflared` login

Use when there is no MCP/API access.

1. Ensure `cloudflared` exists on the host:
   - Already installed → use it.
   - Only a distroless Docker container (no shell inside) → copy the
     binary out: `docker cp <container>:/usr/local/bin/cloudflared /usr/local/bin/cloudflared`
   - Neither → `scripts/install-cloudflared.sh` (detects arch, verifies
     the SHA-256 digest published by GitHub, supports `--dry-run`).
2. **Never delete an existing `cert.pem`.** If
   `~/.cloudflared/cert.pem` (or `/root/.cloudflared/cert.pem`) already
   exists, the host is already authorized — skip login entirely. Deleting
   it to "start fresh" destroys the account-level credential and strands
   the user if they abandon the auth flow halfway.
3. Only if no certificate exists, run login in the background and extract
   the OAuth URL for the user to click:
   ```bash
   setsid cloudflared login > /tmp/cf_login.log 2>&1 < /dev/null &
   sleep 8 && grep -o 'https://dash.cloudflare.com/argotunnel[^ ]*' /tmp/cf_login.log
   ```
   Tell the user: open the link, sign in, authorize the account that owns
   the domain, then say "done". The link contains no password or token;
   nothing needs to be sent back. Never ask for a Cloudflare API token or
   password in chat.
4. After authorization, create or reuse the tunnel **idempotently**:
   ```bash
   cloudflared tunnel list --output json   # check by name first
   cloudflared tunnel create <name>        # only if it does not exist
   cloudflared tunnel route dns <name> <domain>
   ```
   Parse `--output json` for the tunnel ID. Do **not** scrape the table
   with awk: the columns are `ID NAME CREATED CONNECTIONS`, and matching
   the name against the first column silently yields nothing.
   If `route dns` reports the record already exists, check where it points
   before overwriting anything; it may belong to another tunnel/service.
5. Write the ingress config and a systemd unit. Generate the unit
   conditionally: only add `After=docker.service` / `Requires=docker.service`
   when the backend really is a Docker container **and** Docker is
   installed — otherwise the unit fails to start on hosts without Docker.
   ```ini
   [Unit]
   Description=Cloudflare Tunnel - <name>
   After=network.target
   # add docker.service here only when applicable

   [Service]
   Type=simple
   ExecStart=/usr/local/bin/cloudflared tunnel --config /root/.cloudflared/config-<name>.yml run
   Restart=on-failure
   RestartSec=5

   [Install]
   WantedBy=multi-user.target
   ```
   ⚠️ `--config` must sit between `tunnel` and `run`:
   `cloudflared tunnel --config <file> run`. After `run` it is rejected
   (`flag -config not defined`) and the service never starts.

## Step 3 — Verify from the public side

Verify from the agent's own machine or another external vantage point, not
from the server (local resolvers often cannot see the new record):

```bash
scripts/verify.sh <domain> [path]
```

Success is **not** "HTTP 200". Many services answer 302 (login redirect),
401, or 404 at `/` and are perfectly healthy. Success means: DNS resolves
to Cloudflare edge addresses, the response is not a tunnel error
(1033 / 530 / 502 from the edge), and the status/body match what the
backend returns locally. Give DNS/edge propagation up to a minute and
retry before declaring failure.

## Removing or changing a hostname

- Remotely managed: delete the public hostname (and its DNS record) via
  MCP/dashboard; the tunnel and other hostnames keep running.
- Locally managed: remove the ingress rule, restart the unit, delete the
  CNAME. Only delete the tunnel itself when no hostname uses it anymore.
- Changing a backend port is an ingress edit + restart (Path B) or a
  hostname edit (Path A) — never a reason to rebuild the tunnel.

## Pitfalls checklist

- Deleting `cert.pem` to re-login → breaks existing authorization. Reuse it.
- Scraping `tunnel list` table columns → parse `--output json` instead.
- Editing local ingress on a remotely managed tunnel → silently ignored.
- `Requires=docker.service` on a host without Docker → unit won't start.
- `--config` after `run` → service prints help and exits.
- Expecting HTTP 200 at `/` → 302/401/404 can be healthy; compare with the
  backend's local response.
- New tunnel per service → reuse one tunnel, add hostnames.
- Domain not on Cloudflare DNS → public hostnames cannot be created; check
  NS first with `scripts/preflight.sh`.
- Exposing an admin panel with no Access in front → ask first (Step 1).

## Security rules

- Never ask for or handle the user's Cloudflare password or API token in
  chat. The OAuth link flow (Path B) and MCP authorization (Path A) exist
  so the agent never touches them.
- Tunnel tokens and `cert.pem` stay on the server, with restrictive file
  permissions. Do not download them, print them, or commit them.
- Server `.env` files and other secrets are read and used on the server
  only; never copy their contents into chat or other machines.

