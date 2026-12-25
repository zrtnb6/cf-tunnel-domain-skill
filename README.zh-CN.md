# cf-tunnel-domain

> 一个 agent skill：用 Cloudflare Tunnel 给自托管服务绑定公网 HTTPS 域名。
> MCP/API 优先，本地 `cloudflared` 兜底。不用管证书、不用开裸端口。

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](./LICENSE)
[English](./README.md)

## 为什么做这个

Cloudflare 官方 MCP/API 本身就能建隧道、加域名，只教 agent 背
`cloudflared` 命令的 skill 价值不大。这个 skill 是它外面的编排层：

- **选对路径**：有 MCP/API 就走远程托管隧道；没有就走本地
  `cloudflared login`，把 OAuth 授权链接提取出来给你点。
- **复用已有隧道**：一台机器一条隧道挂多个域名，而不是每个服务新建
  一条隧道加一个 systemd 单元。
- **绝不删凭证**：已有 `cert.pem` 说明已授权，直接跳过登录，而不是
  删掉重来。
- **幂等**：每一步可安全重跑；隧道 ID 从 `--output json` 解析，
  不靠 awk 切表格列。
- **暴露前先问**：管理面板、后台这类服务，先问要不要加
  Cloudflare Access，而不是默默裸奔到公网。
- **公网侧验证**：而且知道后端返回 302/401/404 可能完全健康，
  只有隧道/边缘错误才算失败。

还内置了几个真实踩过的坑：远程托管隧道会忽略本地 `config.yml` 的
ingress、没装 Docker 的机器写 `Requires=docker.service` 起不来、
`--config` 放到 `run` 后面直接报错、distroless 容器进不去 shell。

## 安装

适用于任何从目录加载 skill 的 agent（Claude Code、Codex 等兼容
Agent Skills 的工具）：

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/zrtnb6/cf-tunnel-domain-skill/main/install.sh)"
```

安装脚本会自动探测已有的 agent skill 目录，装好 `SKILL.md` 和辅助
脚本，旧版本备份为 `*.bak`。也可以用
`--target claude|codex|agents` 只装一个，或传自定义目录。
在 clone 下来仓库里运行 `./install.sh` 则从本地文件安装。装完重启
agent 即可。

## 使用

直接对 agent 说就行，句式不限：

- 「给服务器上的 ledger 设置域名为 ledger.example.com」
- 「把我的后端用 CF 隧道绑到 api.example.com」
- 「让外网能访问我服务器上的 photo 服务，走 Cloudflare」

agent 会先跑只读预检、确认后端能响应、敏感服务先问要不要加 Access，
然后要么往你已有隧道加一个 public hostname（MCP/API 路径），要么走
本地登录流程、把一条 OAuth 链接发给你点（兜底路径）。

## 辅助脚本

| 脚本 | 作用 |
| --- | --- |
| `scripts/preflight.sh <domain> [backend-url]` | 只读预检：NS 托管、后端可达性、cloudflared 是否存在、是否已授权 |
| `scripts/verify.sh <domain> [path]` | 公网侧验证（带重试）；只有隧道/边缘错误才判失败 |
| `scripts/install-cloudflared.sh [--dry-run]` | 按架构安装 cloudflared，并校验 GitHub 公布的 SHA-256 |

## 前置条件

1. 目标域名的 DNS 托管在 Cloudflare。
2. 服务器 SSH 可达（优先密钥登录），需要系统服务时能 `sudo`。
3. 仅兜底路径需要：你能在浏览器登录 Cloudflare 点授权链接。

## 安全

- agent 不索取、不经手你的 Cloudflare 密码/API Token。
- 隧道 token 和 `cert.pem` 只留在服务器上，不下载、不打印、不提交。
- 服务器上的 `.env` 等密钥只在本机读、本机用。

## License

[MITNC-1.0](./LICENSE) © zrtnb6
