#!/usr/bin/env bash
# cf-tunnel-domain skill installer.
#
# Usage:
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/zrtnb6/cf-tunnel-domain-skill/main/install.sh)"
#   ./install.sh [--target claude|codex|agents|all|<dir>]
#
# Default target is "all" known agent skill directories that already exist,
# or ~/.agents/skills when none do. Existing files are backed up to *.bak.
set -euo pipefail

SKILL_NAME="cf-tunnel-domain"
REPO_RAW="https://raw.githubusercontent.com/zrtnb6/cf-tunnel-domain-skill/main"
FILES="SKILL.md scripts/preflight.sh scripts/verify.sh scripts/install-cloudflared.sh"
TARGET="all"
[ "${1:-}" = "--target" ] && TARGET="${2:-all}"

# When run from a local clone, install from disk; otherwise download.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
LOCAL=0
[ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/SKILL.md" ] && LOCAL=1

fetch() { # fetch <relative-path> <dest>
  if [ "$LOCAL" = "1" ]; then
    cp "$SCRIPT_DIR/$1" "$2"
  elif command -v curl >/dev/null 2>&1; then
    curl -fsSL "$REPO_RAW/$1" -o "$2"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$2" "$REPO_RAW/$1"
  else
    echo "ERROR: curl or wget is required" >&2
    exit 1
  fi
}

install_to() { # install_to <skills-root>
  local dest="$1/$SKILL_NAME"
  mkdir -p "$dest/scripts"
  for f in $FILES; do
    [ -f "$dest/$f" ] && cp "$dest/$f" "$dest/$f.bak"
    fetch "$f" "$dest/$f"
  done
  chmod +x "$dest/scripts/"*.sh
  [ -s "$dest/SKILL.md" ] || { echo "ERROR: install to $dest failed" >&2; exit 1; }
  echo "==> Installed to $dest"
}

case "$TARGET" in
  claude)    install_to "$HOME/.claude/skills" ;;
  codex)     install_to "$HOME/.codex/skills" ;;
  agents)    install_to "$HOME/.agents/skills" ;;
  all)
    installed=0
    for root in "$HOME/.claude/skills" \
                "$HOME/.codex/skills" "$HOME/.agents/skills"; do
      if [ -d "$(dirname "$root")" ]; then
        install_to "$root"
        installed=1
      fi
    done
    [ "$installed" = "1" ] || install_to "$HOME/.agents/skills"
    ;;
  *) install_to "$TARGET" ;;  # treat as a custom skills root directory
esac

echo "==> Restart your agent (or reload skills) to pick up '$SKILL_NAME'."
echo "==> Re-run this installer any time to update; previous files are kept as *.bak."
