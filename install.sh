#!/usr/bin/env bash
# Installs the opencode swarm kit (agents + skills + /team command).
#
# Model strategy (default: inherit your current model everywhere):
#   (no flags)                     orchestrator + subagents use your current session model
#   --model M                      pin ALL agents to M (provider/model, optional #variant)
#   --orchestrator-model M         pin only the orchestrator to M
#   --subagent-model M             pin only the 4 swarm-* workers to M
#                                  (combine the last two for different orchestrator/subagent models)
# Variant (reasoning effort, e.g. minimal|low|medium|high|xhigh; only meaningful
# with a pinned model - inherited agents follow your session variant). Use either
# --variant V or an inline provider/model#V, not both for the same role:
#   --variant V                    set variant for every pinned agent
#   --orchestrator-variant V       variant for the orchestrator only
#   --subagent-variant V           variant for the swarm-* workers only
# An inline #variant is written as the V1 variant: field, not into model:.
#
# Scope:
#   --global (default)             install to the opencode config dir:
#                                  $OPENCODE_CONFIG_DIR, else $XDG_CONFIG_HOME/opencode,
#                                  else ~/.config/opencode
#   --project [--dir PATH]         install to [PATH|.]/.opencode/ (project overrides global)
#   --config-dir PATH              override the global config dir (implies --global)
#
# Other:
#   --dry-run                      print what would change, touch nothing
#   --uninstall                    remove the kit's files from the selected scope
#   -h, --help                     show this help
#
# Existing files are backed up as FILE.bak-YYYYmmdd-HHMMSS before being replaced.
# Requires bash 3.2+ (macOS, Linux, Git Bash/WSL on Windows).

# Re-exec under bash when invoked as "sh install.sh".
if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi

set -euo pipefail

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
STAMP="$(date +%Y%m%d-%H%M%S)"

MODEL="" ORCH_MODEL="" SUB_MODEL=""
VARIANT="" ORCH_VARIANT="" SUB_VARIANT=""
SCOPE="global" DIR="" CONFIG_DIR=""
DRY_RUN=0 UNINSTALL=0

usage() {
  sed -n '2,/^$/p' "$0" | sed -e 's/^# //' -e 's/^#$//'
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
note() { printf 'note: %s\n' "$*" >&2; }

need_value() { # flag remaining-arg-count
  if [ "$2" -lt 2 ]; then
    die "$1 requires a value (try --help)"
  fi
}

validate_model() { # value flag
  local v="$1" flag="$2" prov model
  prov="${v%%/*}"
  model="${v#*/}"
  if [ "$prov" = "$v" ] || [ -z "$prov" ] || [ -z "$model" ]; then
    die "$flag must look like provider/model (optionally provider/model#variant): '$v'"
  fi
  case "$v" in
    *[[:space:]]*) die "$flag must not contain whitespace: '$v'" ;;
    *#*#*)         die "$flag has more than one '#' (expected provider/model#variant): '$v'" ;;
    *#)            die "$flag has an empty variant after '#': '$v'" ;;
  esac
  case "$prov" in
    *'#'*) die "$flag has an invalid provider (contains '#'): '$v'" ;;
  esac
  case "$model" in
    '#'*) die "$flag has an empty model before '#variant': '$v'" ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$1" in
    --model)                need_value "$1" "$#"; MODEL="$2"; shift 2 ;;
    --orchestrator-model)   need_value "$1" "$#"; ORCH_MODEL="$2"; shift 2 ;;
    --subagent-model)       need_value "$1" "$#"; SUB_MODEL="$2"; shift 2 ;;
    --variant)              need_value "$1" "$#"; VARIANT="$2"; shift 2 ;;
    --orchestrator-variant) need_value "$1" "$#"; ORCH_VARIANT="$2"; shift 2 ;;
    --subagent-variant)     need_value "$1" "$#"; SUB_VARIANT="$2"; shift 2 ;;
    --dir)                  need_value "$1" "$#"; DIR="$2"; shift 2 ;;
    --config-dir)           need_value "$1" "$#"; CONFIG_DIR="$2"; shift 2 ;;
    --project)              SCOPE="project"; shift ;;
    --global)               SCOPE="global"; shift ;;
    --dry-run)              DRY_RUN=1; shift ;;
    --uninstall)            UNINSTALL=1; shift ;;
    -h|--help)              usage; exit 0 ;;
    *)                      die "unknown arg: $1 (try --help)" ;;
  esac
done

if [ -n "$DIR" ] && [ "$SCOPE" != "project" ]; then
  die "--dir only applies with --project (try: --project --dir '$DIR')"
fi
if [ -n "$CONFIG_DIR" ] && [ "$SCOPE" = "project" ]; then
  die "--config-dir and --project are mutually exclusive"
fi

if [ -n "$CONFIG_DIR" ]; then
  BASE="$CONFIG_DIR"
elif [ "$SCOPE" = "project" ]; then
  BASE="${DIR:-$PWD}/.opencode"
elif [ -n "${OPENCODE_CONFIG_DIR:-}" ]; then
  BASE="$OPENCODE_CONFIG_DIR"
elif [ -n "${XDG_CONFIG_HOME:-}" ]; then
  BASE="$XDG_CONFIG_HOME/opencode"
else
  [ -n "${HOME:-}" ] || die "HOME is not set; pass --config-dir"
  BASE="$HOME/.config/opencode"
fi

do_uninstall() {
  local f d removed=0
  for f in "$BASE/agents/orchestrator.md" "$BASE"/agents/swarm-*.md "$BASE/commands/team.md"; do
    [ -e "$f" ] || continue
    if [ "$DRY_RUN" = 1 ]; then
      printf 'would remove: %s\n' "$f"
    else
      rm -f "$f"
      printf 'removed: %s\n' "$f"
    fi
    removed=$((removed + 1))
  done
  for d in "$BASE/skills/swarm-orchestration" "$BASE/skills/task-decomposition" "$BASE/skills/review-verdict"; do
    [ -d "$d" ] || continue
    if [ "$DRY_RUN" = 1 ]; then
      printf 'would remove: %s/\n' "$d"
    else
      rm -rf "$d"
      printf 'removed: %s/\n' "$d"
    fi
    removed=$((removed + 1))
  done
  if [ "$removed" -eq 0 ]; then
    printf 'nothing to remove in %s\n' "$BASE"
  elif [ "$DRY_RUN" = 0 ]; then
    rmdir "$BASE/agents" "$BASE/skills" "$BASE/commands" 2>/dev/null || true
    printf '\nBackups (*.bak-*) were left in place.\n'
  fi
}

if [ "$UNINSTALL" = 1 ]; then
  do_uninstall
  exit 0
fi

if [ -n "$MODEL" ]; then validate_model "$MODEL" --model; fi
if [ -n "$ORCH_MODEL" ]; then validate_model "$ORCH_MODEL" --orchestrator-model; fi
if [ -n "$SUB_MODEL" ]; then validate_model "$SUB_MODEL" --subagent-model; fi

for d in agents skills commands; do
  [ -d "$KIT_DIR/$d" ] || die "missing $KIT_DIR/$d (run install.sh from the cloned repo)"
done

if [ "$DRY_RUN" = 0 ] && ! command -v opencode >/dev/null 2>&1; then
  note "'opencode' not found in PATH; installing files anyway"
fi

cp -r "$KIT_DIR/agents" "$KIT_DIR/skills" "$KIT_DIR/commands" "$TMP/"

ORCH="$TMP/agents/orchestrator.md"
WORKERS=()
for f in "$TMP"/agents/swarm-*.md; do
  [ -e "$f" ] || continue
  WORKERS+=("$f")
done

fm_end() { awk '/^---$/{c++; if (c==2) {print NR; exit}}' "$1"; }

set_fm() { # file key value
  local f="$1" k="$2" v="$3" n tmp
  n=$(fm_end "$f")
  [ -n "$n" ] || die "no frontmatter found in $f"
  tmp="$(mktemp "$TMP/fm.XXXXXX")"
  FM_KEY="$k" FM_VAL="$v" FM_END="$n" awk '
    BEGIN { key = ENVIRON["FM_KEY"]; val = ENVIRON["FM_VAL"]; end = ENVIRON["FM_END"] + 0 }
    NR < end && !done && index($0, key ": ") == 1 { print key ": " val; done = 1; next }
    NR < end && done && index($0, key ": ") == 1 { next }
    NR == end { if (!done) print key ": " val; print; next }
    { print }
  ' "$f" > "$tmp"
  mv "$tmp" "$f"
}

ORCH_PIN="${ORCH_MODEL:-$MODEL}"
SUB_PIN="${SUB_MODEL:-$MODEL}"

split_model() { # value -> MODEL_PART / MODEL_VARIANT
  MODEL_PART="${1%%#*}"
  case "$1" in
    *'#'*) MODEL_VARIANT="${1#*#}" ;;
    *)     MODEL_VARIANT="" ;;
  esac
}

split_model "$ORCH_PIN"
ORCH_MODEL_PART="$MODEL_PART"
ORCH_INLINE_VAR="$MODEL_VARIANT"
split_model "$SUB_PIN"
SUB_MODEL_PART="$MODEL_PART"
SUB_INLINE_VAR="$MODEL_VARIANT"

if [ -n "$ORCH_INLINE_VAR" ] && { [ -n "$ORCH_VARIANT" ] || [ -n "$VARIANT" ]; }; then
  die "conflicting orchestrator variant: inline '#$ORCH_INLINE_VAR' and a variant flag"
fi
if [ -n "$SUB_INLINE_VAR" ] && { [ -n "$SUB_VARIANT" ] || [ -n "$VARIANT" ]; }; then
  die "conflicting subagent variant: inline '#$SUB_INLINE_VAR' and a variant flag"
fi

ORCH_VAR="${ORCH_INLINE_VAR:-${ORCH_VARIANT:-$VARIANT}}"
SUB_VAR="${SUB_INLINE_VAR:-${SUB_VARIANT:-$VARIANT}}"

if [ -n "$ORCH_MODEL_PART" ]; then set_fm "$ORCH" model "$ORCH_MODEL_PART"; fi
if [ -n "$SUB_MODEL_PART" ]; then
  for f in "${WORKERS[@]}"; do set_fm "$f" model "$SUB_MODEL_PART"; done
fi

if [ -n "$ORCH_VAR" ]; then
  if [ -n "$ORCH_MODEL_PART" ]; then
    set_fm "$ORCH" variant "$ORCH_VAR"
  else
    note "no orchestrator model pinned - variant ignored (inherited agents follow your session variant)"
  fi
fi
if [ -n "$SUB_VAR" ]; then
  if [ -n "$SUB_MODEL_PART" ]; then
    for f in "${WORKERS[@]}"; do set_fm "$f" variant "$SUB_VAR"; done
  else
    note "no subagent model pinned - variant ignored (inherited agents follow your session variant)"
  fi
fi

if [ -z "$ORCH_MODEL_PART$SUB_MODEL_PART" ]; then
  printf 'models: inherit current session model (orchestrator + subagents)\n'
else
  ORCH_DESC="inherit (session)"
  if [ -n "$ORCH_MODEL_PART" ]; then
    ORCH_DESC="$ORCH_MODEL_PART"
    if [ -n "$ORCH_VAR" ]; then ORCH_DESC="$ORCH_DESC (variant: $ORCH_VAR)"; fi
  fi
  SUB_DESC="inherit (session)"
  if [ -n "$SUB_MODEL_PART" ]; then
    SUB_DESC="$SUB_MODEL_PART"
    if [ -n "$SUB_VAR" ]; then SUB_DESC="$SUB_DESC (variant: $SUB_VAR)"; fi
  fi
  printf 'models: orchestrator -> %s\n' "$ORCH_DESC"
  printf 'models: subagents    -> %s\n' "$SUB_DESC"
fi

install_file() { # src dest
  local src="$1" dest="$2" bak i
  if [ "$DRY_RUN" = 1 ]; then
    printf 'would install: %s\n' "$dest"
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ] && ! cmp -s "$src" "$dest"; then
    bak="$dest.bak-$STAMP"
    i=1
    while [ -e "$bak" ]; do
      bak="$dest.bak-$STAMP-$i"
      i=$((i + 1))
    done
    cp "$dest" "$bak"
    printf 'backed up: %s -> %s\n' "$dest" "$bak"
  fi
  cp "$src" "$dest"
  printf 'installed: %s\n' "$dest"
}

install_tree() { # src_dir dest_dir
  local src="${1%/}" dest="${2%/}" f rel
  [ -d "$src" ] || die "missing kit directory: $src"
  while IFS= read -r -d '' f; do
    rel="${f#"$src"/}"
    install_file "$f" "$dest/$rel"
  done < <(find "$src" -type f ! -name '.DS_Store' -print0)
}

install_tree "$TMP/agents" "$BASE/agents"
for d in "$TMP"/skills/*/; do
  [ -d "$d" ] || continue
  install_tree "$d" "$BASE/skills/$(basename "$d")"
done
install_tree "$TMP/commands" "$BASE/commands"

if [ -n "$CONFIG_DIR" ]; then
  UNDO="--config-dir '$CONFIG_DIR'"
elif [ "$SCOPE" = "project" ]; then
  UNDO="--project"
  if [ -n "$DIR" ]; then UNDO="$UNDO --dir '$DIR'"; fi
else
  UNDO=""
fi

printf '\nInstalled to: %s\n' "$BASE"
printf 'Remove later with: bash install.sh %s--uninstall\n' "${UNDO:+$UNDO }"
cat <<'EOF'

Next steps:
  1. Restart opencode (1.x). On 2.x, commands/config reload automatically.
  2. Verify:
       1.x: opencode agent list | grep -E 'orchestrator|swarm-'
       2.x: opencode debug agents
  3. Optional: pin a global default model - see opencode.jsonc.snippet.
EOF
