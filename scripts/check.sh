#!/usr/bin/env bash
# Dependency-free sanity checks for the swarm kit.
# Usage: bash scripts/check.sh
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0
err() { printf 'FAIL: %s\n' "$*" >&2; fail=1; }
ok() { printf 'ok: %s\n' "$*"; }

# 1. Line endings and invisible characters.
while IFS= read -r -d '' f; do
  if grep -q $'\r' "$f" 2>/dev/null; then
    err "$f has CRLF line endings"
  fi
  if LC_ALL=C grep -q $'\xe2\x80\x8b' "$f" 2>/dev/null; then
    err "$f contains a zero-width space"
  fi
  if LC_ALL=C grep -q $'\xef\xbb\xbf' "$f" 2>/dev/null; then
    err "$f contains a UTF-8 BOM"
  fi
done < <(find . -path ./.git -prune -o -type f -print0)

# 2. Shell syntax.
for f in install.sh scripts/check.sh; do
  if bash -n "$f" 2>/dev/null; then
    ok "syntax: $f"
  else
    err "syntax: $f"
  fi
done

# 3. Agent, command, and skill frontmatter.
frontmatter() {
  awk 'NR == 1 { if ($0 != "---") exit 1; next } $0 == "---" { exit } { print }' "$1"
}

for f in agents/*.md commands/*.md skills/*/SKILL.md; do
  if [ ! -f "$f" ]; then
    err "missing $f"
    continue
  fi
  fm="$(frontmatter "$f" || true)"
  if [ -z "$fm" ]; then
    err "$f has no frontmatter"
    continue
  fi
  desc="$(printf '%s\n' "$fm" | sed -n 's/^description: //p')"
  if [ -z "$desc" ]; then
    err "$f: missing description"
  fi
  case "$f" in
    agents/*)
      mode="$(printf '%s\n' "$fm" | sed -n 's/^mode: //p')"
      if [ "$f" = "agents/orchestrator.md" ]; then
        [ "$mode" = "primary" ] || err "$f: mode must be primary"
      else
        [ "$mode" = "subagent" ] || err "$f: mode must be subagent"
      fi
      ;;
    commands/*)
      agent="$(printf '%s\n' "$fm" | sed -n 's/^agent: //p')"
      if [ -z "$agent" ]; then
        err "$f: missing agent"
      elif [ ! -f "agents/$agent.md" ]; then
        err "$f: unknown agent '$agent'"
      fi
      ;;
    skills/*)
      dir="$(basename "$(dirname "$f")")"
      name="$(printf '%s\n' "$fm" | sed -n 's/^name: //p')"
      if [ "$name" != "$dir" ]; then
        err "$f: name '$name' must match directory '$dir'"
      fi
      case "$name" in
        ''|*[!a-z0-9-]*|-*|*-) err "$f: invalid skill name '$name'" ;;
        *--*) err "$f: skill name must not contain '--' ('$name')" ;;
      esac
      len=${#desc}
      if [ "$len" -lt 1 ] || [ "$len" -gt 1024 ]; then
        err "$f: description length $len not in 1..1024"
      fi
      ;;
  esac
done

# 4. Verdict tokens stay in sync between agents and skills.
for pair in \
  "agents/swarm-reviewer.md:APPROVED" \
  "agents/swarm-reviewer.md:CHANGES NEEDED" \
  "agents/swarm-tester.md:TESTS: PASS" \
  "agents/swarm-tester.md:TESTS: FAIL" \
  "skills/review-verdict/SKILL.md:APPROVED"; do
  file="${pair%%:*}"
  token="${pair#*:}"
  if ! grep -qF -- "$token" "$file"; then
    err "$file is missing '$token'"
  fi
done

# 5. --help must be help, not a slice of the script.
help_out="$(bash install.sh --help 2>/dev/null || true)"
if printf '%s\n' "$help_out" | grep -q '^MODEL='; then
  err "install.sh --help leaks script code"
fi
if ! printf '%s\n' "$help_out" | grep -q -- '--uninstall'; then
  err "install.sh --help is missing --uninstall"
fi
if ! printf '%s\n' "$help_out" | grep -q -- '--dry-run'; then
  err "install.sh --help is missing --dry-run"
fi

# 6. Never remove the bash tool on the Zen free tier.
if grep -R -n -E '^[[:space:]]+bash:[[:space:]]+deny[[:space:]]*$' agents >/dev/null 2>&1; then
  err "an agent uses 'bash: deny' (breaks the Zen free tier; use a command map)"
fi

# 7. JSONC snippet parses (comments stripped).
if command -v python3 >/dev/null 2>&1; then
  if python3 - <<'PY'
import json
import re

raw = open("opencode.jsonc.snippet", encoding="utf-8").read()
raw = re.sub(r"(?m)^\s*//.*$", "", raw)
json.loads(raw)
PY
  then
    ok "opencode.jsonc.snippet parses"
  else
    err "opencode.jsonc.snippet does not parse as JSON"
  fi
else
  printf 'skip: python3 not found, JSONC check skipped\n'
fi

# 8. LF policy is committed.
if [ ! -f .gitattributes ]; then
  err "missing .gitattributes"
elif ! grep -q 'eol=lf' .gitattributes; then
  err ".gitattributes does not enforce LF"
fi

if [ "$fail" -ne 0 ]; then
  printf '\nchecks failed\n' >&2
  exit 1
fi
printf '\nall checks passed\n'
