#!/usr/bin/env bash
# Installs the opencode swarm kit (agents + skills + /team command).
# Usage:
#   install.sh [--model provider/model-id] [--project|--global] [--dir PATH]
# Defaults: --global (files go to ~/.config/opencode/). --project installs
# into --dir (default: current directory) under .opencode/.
# Existing files are backed up with a timestamp suffix, never overwritten blindly.
set -euo pipefail

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL=""
SCOPE="global"
DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --model) MODEL="${2:?missing value for --model}"; shift 2 ;;
    --project) SCOPE="project"; shift ;;
    --global) SCOPE="global"; shift ;;
    --dir) DIR="${2:?missing value for --dir}"; shift 2 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1 (try --help)" >&2; exit 1 ;;
  esac
done

if [ "$SCOPE" = "global" ]; then
  BASE="$HOME/.config/opencode"
else
  BASE="${DIR:-$PWD}/.opencode"
fi

command -v opencode >/dev/null 2>&1 || { echo "warning: 'opencode' not found in PATH, continuing anyway" >&2; }

STAMP="$(date +%Y%m%d-%H%M%S)"
install_file() { # src dest
  local src="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ] && ! cmp -s "$src" "$dest"; then
    cp "$dest" "$dest.bak-$STAMP"
    echo "backed up: $dest -> $dest.bak-$STAMP"
  fi
  cp "$src" "$dest"
  echo "installed: $dest"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp -r "$KIT_DIR/agents" "$KIT_DIR/skills" "$KIT_DIR/commands" "$TMP/"

if [ -n "$MODEL" ]; then
  # Re-pin every agent's frontmatter model line to the requested model.
  grep -rl '^model: ' "$TMP/agents" | while read -r f; do
    sed -i "s|^model: .*|model: $MODEL|" "$f"
  done
  echo "re-pinned agent models to: $MODEL"
fi

for f in "$TMP"/agents/*.md; do install_file "$f" "$BASE/agents/$(basename "$f")"; done
for d in "$TMP"/skills/*/; do
  n="$(basename "$d")"
  mkdir -p "$BASE/skills/$n"
  install_file "$d/SKILL.md" "$BASE/skills/$n/SKILL.md"
done
for f in "$TMP"/commands/*.md; do install_file "$f" "$BASE/commands/$(basename "$f")"; done

echo
echo "Done. Next steps:"
echo "  1. (Optional) add the base-model block from opencode.jsonc.snippet to your opencode.jsonc"
echo "  2. Quit and RESTART opencode (config is loaded once at startup)"
echo "  3. Verify: opencode agent list | grep -E 'orchestrator|swarm-'"
