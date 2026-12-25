# cf-tunnel-domain

> An agent skill that gives a self-hosted service a public HTTPS domain
> through Cloudflare Tunnel — MCP/API-first, with a local `cloudflared`
> fallback. No certificates to renew, no inbound ports to open.

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](./LICENSE)
[中文说明](./README.zh-CN.md)

## Why this exists

Cloudflare's own MCP/API can already create tunnels and hostnames, so a
skill that merely teaches an agent the `cloudflared` commands adds little.
This skill is the orchestration layer around that capability:

- **Picks the right path** — remotely managed tunnel via MCP/API when
  available; local `cloudflared login` with an extracted OAuth link when not.
- **Reuses what exists** — one tunnel per host, many hostnames on it,
  instead of a new tunnel (and systemd unit) per service.
- **Never destroys credentials** — an existing `cert.pem` means "already
  authorized, skip login", not "delete and start fresh".
- **Idempotent** — every step is safe to re-run; tunnel IDs are parsed from
  `--output json`, not scraped from table columns.
- **Asks before exposing** — offers Cloudflare Access in front of admin
  panels and dashboards instead of silently publishing them.
- **Verifies from the public side** — and knows that 302/401/404 from the
  backend can be perfectly healthy; only tunnel/edge errors fail.

It also encodes the traps that bite in practice: local `config.yml` ingress
being ignored on remotely managed tunnels, `Requires=docker.service` on
hosts without Docker, `--config` placed after `run`, and distroless
`cloudflared` containers with no shell to exec into.

## Install

Works with any agent that loads skills from a directory (Claude Code,
Codex, and other Agent Skills-compatible tools):

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/zrtnb6/cf-tunnel-domain-skill/main/install.sh)"
```

The installer detects existing agent skill directories, installs
`SKILL.md` plus the helper scripts, and backs up previous versions to
`*.bak`. Pick a single target with `--target claude|codex|agents`,
or pass a custom skills-root directory. From a clone, `./install.sh`
installs from disk. Restart your agent afterwards.

## Use

Just ask your agent, in whatever wording:

- "Give the service on my server the domain `svc.example.com`"
- "把服务器上的 ledger 用 CF 隧道绑到 ledger.example.com"
- "Expose my NAS panel through Cloudflare Tunnel"

The agent will run the read-only preflight, confirm the backend answers,
ask about Cloudflare Access if the service looks sensitive, then either
add a public hostname to your existing tunnel (MCP/API path) or walk the
local login flow and hand you one OAuth link to click (fallback path).

## Helper scripts

| Script | What it does |
| --- | --- |
| `scripts/preflight.sh <domain> [backend-url]` | Read-only checks: NS hosting, backend reachability, `cloudflared` presence, existing authorization |
| `scripts/verify.sh <domain> [path]` | Public-side verification with retries; fails only on tunnel/edge errors |
| `scripts/install-cloudflared.sh [--dry-run]` | Installs `cloudflared` for your arch, verifying the SHA-256 digest GitHub publishes |

## Prerequisites

1. The domain's DNS is hosted on Cloudflare.
2. SSH access to the server (key-based preferred), `sudo` if a system
   service is needed.
3. For the fallback path only: you can sign in to Cloudflare in a browser
   to click the authorization link.

## Security

- The agent never asks for or handles your Cloudflare password/API token.
- Tunnel tokens and `cert.pem` stay on the server; nothing is downloaded,
  printed, or committed.
- Server secrets (`.env` etc.) are used on the server only.

## License

[MITNC-1.0](./LICENSE) © zrtnb6
