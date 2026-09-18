#!/usr/bin/env bash
# Installs the opencode swarm kit (agents + skills + /team command).
#
# Model strategy (default: inherit your current model everywhere):
#   (no flags)                     orchestrator + subagents use your current session model
#   --model M                      pin ALL agents to M
#   --orchestrator-model M         pin only the orchestrator to M
#   --subagent-model M             pin only the 4 swarm-* workers to M
#                                  (combine the last two for different orchestrator/subagent models)
# Variant (reasoning effort, e.g. minimal|low|medium|high|xhigh — only meaningful
# together with a pinned model; inherited agents follow your session variant):
#   --variant V                    set variant for every pinned agent
#   --orchestrator-variant V       variant for the orchestrator only
#   --subagent-variant V           variant for the swarm-* workers only
#
# Scope:
#   --global (default)             install to ~/.config/opencode/
#   --project [--dir PATH]         install to [DIR|.]/​.opencode/ (project overrides global)
#
# Existing files are backed up with a timestamp suffix, never overwritten blindly.
set -euo pipefail

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL=""
ORCH_MODEL=""
SUB_MODEL=""
VARIANT=""
ORCH_VARIANT=""
SUB_VARIANT=""
SCOPE="global"
DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --model) MODEL="${2:?missing value for --model}"; shift 2 ;;
    --orchestrator-model) ORCH_MODEL="${2:?missing value for --orchestrator-model}"; shift 2 ;;
    --subagent-model) SUB_MODEL="${2:?missing value for --subagent-model}"; shift 2 ;;
    --variant) VARIANT="${2:?missing value for --variant}"; shift 2 ;;
    --orchestrator-variant) ORCH_VARIANT="${2:?missing value for --orchestrator-variant}"; shift 2 ;;
    --subagent-variant) SUB_VARIANT="${2:?missing value for --subagent-variant}"; shift 2 ;;
    --project) SCOPE="project"; shift ;;
    --global) SCOPE="global"; shift ;;
    --dir) DIR="${2:?missing value for --dir}"; shift 2 ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1 (try --help)" >&2; exit 1 ;;
  esac
done

if [ "$SCOPE" = "global" ]; then
  BASE="$HOME/.config/opencode"
else
  BASE="${DIR:-$PWD}/.opencode"
fi

command -v opencode >/dev/null 2>&1 || { echo "warning: 'opencode' not found in PATH, continuing anyway" >&2; }

# --- frontmatter helpers (scoped to lines between the first two '---' lines) ---
fm_end() { awk '/^---$/{c++; if (c==2) {print NR; exit}}' "$1"; }
set_fm() { # file key value — replace key or insert before closing '---'
  local f="$1" k="$2" v="$3" n
  n=$(fm_end "$f")
  if sed -n "1,${n}p" "$f" | grep -q "^${k}: "; then
    sed -i "1,${n}s|^${k}: .*|${k}: ${v}|" "$f"
  else
    sed -i "${n}i ${k}: ${v}" "$f"
  fi
}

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

ORCH="$TMP/agents/orchestrator.md"
WORKERS="$TMP"/agents/swarm-*.md
# shellcheck disable=SC2086
ALL_AGENTS="$ORCH $WORKERS"

# --- resolve model pins (explicit per-role flags win over --model) ---
ORCH_PIN="${ORCH_MODEL:-$MODEL}"
SUB_PIN="${SUB_MODEL:-$MODEL}"
# shellcheck disable=SC2086
[ -n "$ORCH_PIN" ] && set_fm "$ORCH" model "$ORCH_PIN"
if [ -n "$SUB_PIN" ]; then
  # shellcheck disable=SC2086
  for f in $WORKERS; do set_fm "$f" model "$SUB_PIN"; done
fi

# --- resolve variants (only meaningful on pinned agents) ---
ORCH_VAR="${ORCH_VARIANT:-$VARIANT}"
SUB_VAR="${SUB_VARIANT:-$VARIANT}"
if [ -n "$ORCH_VAR" ]; then
  if grep -q "^model: " "$ORCH"; then set_fm "$ORCH" variant "$ORCH_VAR"; else
    echo "note: --orchestrator-variant ignored (orchestrator inherits model; variant follows your session)" >&2
  fi
fi
if [ -n "$SUB_VAR" ]; then
  # shellcheck disable=SC2086
  for f in $WORKERS; do
    if grep -q "^model: " "$f"; then set_fm "$f" variant "$SUB_VAR"; else
      echo "note: --subagent-variant ignored for $(basename "$f") (inherits model; variant follows your session)" >&2
    fi
  done
fi

if [ -z "$ORCH_PIN$SUB_PIN" ]; then
  echo "models: inherit current session model (orchestrator + subagents)"
else
  [ -n "$ORCH_PIN" ] && echo "models: orchestrator -> $ORCH_PIN"
  [ -n "$SUB_PIN" ] && echo "models: subagents    -> $SUB_PIN"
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
echo "  1. (Optional) set a global default model via the opencode.jsonc.snippet block"
echo "  2. Quit and RESTART opencode (config is loaded once at startup)"
echo "  3. Verify: opencode agent list | grep -E 'orchestrator|swarm-'"
