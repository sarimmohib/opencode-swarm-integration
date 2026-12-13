# opencode Swarm Integration

A multi-agent swarm kit for [opencode](https://opencode.ai): one orchestrator primary agent, four specialized subagents, three skills, and a `/team` command. It takes inspiration from Kimi's **Agent Swarm**, CrewAI's hierarchical crews, ZCode's subagents, and NVIDIA's supervisor/expert pattern — but it's built on opencode's **native** subagents, so there are no extra frameworks or dependencies to install.

It works with **any provider/model**. By default, every agent **inherits your current session model** (there are no `model:` pins), so the orchestrator and subagents run whatever you're running. The installers can optionally pin models per role if you want to.

> Parallel workers consume tokens in parallel. The kit adds no dependencies or service fees, but it is not free of model usage: on metered plans a `/team` run costs more than a single-agent run.

## What's inside

| Path | What it is |
|---|---|
| `agents/orchestrator.md` | Primary agent. Prepares the tree, decomposes tasks, fans out to workers in parallel, synthesizes, verifies (max 2 fix rounds). |
| `agents/swarm-planner.md` | Subagent. Read-only planning: file-level subtasks with goal, scope, acceptance criteria, dependencies. |
| `agents/swarm-coder.md` | Subagent. Implements well-specified changes within its assigned files. |
| `agents/swarm-reviewer.md` | Subagent. Read-only review ending in `APPROVED` or `CHANGES NEEDED` with file:line + fix. |
| `agents/swarm-tester.md` | Subagent. Runs builds/linters/tests, reports `TESTS: PASS/FAIL`. Never edits. |
| `skills/swarm-orchestration/` | When to fan out vs do directly, worker selection, prepare → fan out → verify → report protocol. |
| `skills/task-decomposition/` | How to split multi-file work into parallelizable subtasks. |
| `skills/review-verdict/` | Independent review gate format. |
| `commands/team.md` | `/team <task>` — runs the full plan → code → review → test loop. |
| `opencode.jsonc.snippet` | Optional base-model config block (see the warnings inside). |
| `install.sh` | One-shot installer for macOS/Linux/Git Bash/WSL (backs up anything it overwrites). |
| `install.ps1` | Native Windows installer (PowerShell 5.1+) with the same options. |
| `scripts/check.sh` | Dependency-free repo checks (run by CI). |

## Requirements

- opencode **1.x** (verified with 1.18.31 and 1.19.4) or **2.x**. The kit is written in the 1.x agent format; 2.x translates it automatically — see [Compatibility](#compatibility-opencode-1x-vs-2x).
- `bash` 3.2+ for `install.sh` (macOS, Linux, Git Bash/WSL on Windows), or PowerShell 5.1+ for `install.ps1`.
- Git is optional (the orchestrator uses `git status`/`git diff` for branch hygiene and review handoff when it is available).

## Setup

### macOS / Linux / Git Bash / WSL

```bash
git clone https://github.com/sarimmohib/opencode-swarm-integration.git /tmp/opencode-swarm-integration
bash /tmp/opencode-swarm-integration/install.sh --dry-run   # preview, touch nothing
bash /tmp/opencode-swarm-integration/install.sh             # default: inherit your current model
# optional pins:
# bash /tmp/opencode-swarm-integration/install.sh --model anthropic/claude-sonnet-4-6
# bash /tmp/opencode-swarm-integration/install.sh \
#   --orchestrator-model anthropic/claude-opus-4-6 \
#   --subagent-model anthropic/claude-haiku-4-6 \
#   --subagent-variant low
```

### Windows (PowerShell)

```powershell
git clone https://github.com/sarimmohib/opencode-swarm-integration.git "$env:TEMP\opencode-swarm-integration"
powershell -ExecutionPolicy Bypass -File "$env:TEMP\opencode-swarm-integration\install.ps1" -DryRun
powershell -ExecutionPolicy Bypass -File "$env:TEMP\opencode-swarm-integration\install.ps1"
# same options as the bash installer: -Model, -OrchestratorModel, -SubagentModel,
# -Variant, -Project, -Dir, -ConfigDir, -Uninstall
```

Both installers copy the kit to a temp dir, edit the pins there, then install — so the clone itself is never modified.

Then:

1. **Restart opencode** (1.x). On 2.x, commands and config reload automatically; restart only if an agent does not appear.
2. Verify:
   ```bash
   # opencode 1.x
   opencode agent list | grep -E "orchestrator|swarm-"
   opencode debug skill | grep -E "swarm|decomposition|verdict"
   opencode debug agent orchestrator | head -5

   # opencode 2.x
   opencode debug agents
   ```

Manual install (no script): copy `agents/*.md`, `skills/*/`, and `commands/*.md` into the config dir. The global config dir is `$OPENCODE_CONFIG_DIR`, else `$XDG_CONFIG_HOME/opencode`, else `~/.config/opencode` (Windows: `%USERPROFILE%\.config\opencode`). Want it project-scoped instead? Use `.opencode/` in the repo; project config overrides global. Skills may also live outside the config dir via the config's skills paths entry (`skills.paths` in 1.x; the key differs in 2.x). Agents and commands **must** live in the config dirs.

## Usage

- `/team <task>` — full swarm run (plan → parallel code → review + test → fix).
- `Tab` — switch to the `orchestrator` primary agent mid-session.
- `@swarm-planner`, `@swarm-coder`, `@swarm-reviewer`, `@swarm-tester` — invoke a worker directly; `@explore` / `@general` (built-ins) for research.
- Skills are advertised to the model by their `description`; the model loads one when the task matches. There is no keyword trigger — mention the skill name if you want it used.

## Installer options

Per-role options win over `--model`. `install.ps1` accepts the same names with a single dash (`-Model`) or double dash (`--model`).

| Option | Effect |
|---|---|
| *(none)* | **Default.** No pins — orchestrator and subagents inherit your current session model (and variant). Recommended. |
| `--model M` | Pin **all** agents to `M`. |
| `--orchestrator-model M` | Pin only the orchestrator (e.g. a strong model for planning/delegation). |
| `--subagent-model M` | Pin only the 4 workers (e.g. a fast/cheap model for execution). Combine with the above for split roles. |
| `--variant V` / `--orchestrator-variant V` / `--subagent-variant V` | Reasoning effort (for example `minimal`, `low`, `medium`, `high`, `xhigh`; provider-dependent). Only applies to **pinned** agents — inherited agents follow your session variant, and a pinned agent whose model differs from your session model uses its default variant. |
| `--project [--dir PATH]` | Install to `PATH/.opencode` (default `./.opencode`). `--dir` requires `--project`. |
| `--config-dir PATH` | Override the global config dir. Cannot be combined with `--project`. |
| `--dry-run` | Print what would be installed/removed; touch nothing. |
| `--uninstall` | Remove the kit's files from the selected scope (backups are left in place). |

Model values must look like `provider/model` or `provider/model#variant`; the installers reject anything else (including whitespace) before writing files. An inline `#variant` is written as the V1 `variant:` field (not into `model:`), and combining an inline variant with a variant flag for the same role is an error.

## Compatibility (opencode 1.x vs 2.x)

The kit uses 1.x field names. opencode 2.x translates them, but the two formats should not be mixed in one file: if a file contains any 2.x field it is read as 2.x, and 1.x fields are ignored with a warning.

| | opencode 1.x | opencode 2.x |
|---|---|---|
| Agent permissions | `permission:` | `permissions:` |
| Shell permission key | `bash:` | `shell:` |
| Subagent permission key | `task:` | `subagent:` |
| Model pin | `model: provider/model` + `variant:` | `model: provider/model#variant` |
| `temperature` | applied | accepted but **inert** — use a model variant for effort |
| Verify agents | `opencode agent list` | `opencode debug agents` |
| Verify skills | `opencode debug skill` | no direct command; confirm the files under the config dir |
| Reload | restart opencode | commands/config reload automatically; `opencode reload` |
| Config shape | `provider`, `small_model` | `providers`, model `settings`; `small_model` is deprecated (it becomes the `title` agent's model) |

## Notes

- **Free-tier (Zen) users:** you need nothing — inherit mode picks up your session model automatically (including variants like `xhigh`). No token needed; the built-in provider sends `Bearer public` + session headers itself. Prefer `--subagent-model` with a light model if you want to spare quota on workers.
- **Least privilege:** planner and reviewer deny non-inspection bash commands; the tester allows common test/build/lint commands and **asks** for anything else; the coder has full bash by design. The bash tool itself stays available to every agent (see the gotcha below). Command allowlists are best-effort, not a sandbox — a prompt-injected command that matches an allowed prefix, or a shell redirection on an otherwise allowed command, can still write. That's why the orchestrator treats worker output as data and the reviewer/tester are told to report rather than improvise.
- The reviewer reconstructs the change from `git status`/`git diff` itself instead of trusting the coder's summary.

## ⚠️ Known gotcha (Zen free tier, opencode 1.18.31)

**Do not set `bash: deny` on an agent.** A subagent whose request omits the `bash` tool definition gets rejected by the gateway with:

> `Error from provider (Console): OpenCode's free tier can only be used in OpenCode`

even though headers/auth are identical to working agents. Proven by bisection: same model, same options, same headers — `edit: deny` alone works, adding `bash: deny` breaks every call (5+ reproductions, including side-by-side parallel probes where sibling agents succeeded). Even the built-in read-only `explore` agent explicitly allows bash.

This is specific to the **Zen free tier**. On paid providers `bash: deny` is safe and is the strictest setting. If you want least privilege on the free tier, restrict bash **commands** with a map (the tool definition stays present) — which is what this kit does. If you ever see the error with a command map, remove the map from that agent and re-test; the tool should still be defined.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Subagent failed ... free tier can only be used` | Check that agent's frontmatter for `bash: deny` and replace it with a command map (see above). |
| `429` / `FreeUsageLimitError` / rate limit | Shared free quota is busy — wait seconds, retry once, or continue sequentially instead of parallel. |
| Agents/skills missing after install | 1.x: restart opencode fully. 2.x: run `opencode reload` or restart. Then re-run the verify commands. |
| `Unknown agent type` from the Task tool | Agent filename must match the agent name (`orchestrator.md` → `orchestrator`); check `opencode agent list` (1.x) or `opencode debug agents` (2.x). |
| `install.sh` fails with `set: pipefail: invalid option name` | The file was checked out with CRLF. Fix: `tr -d '\r' < install.sh > install.sh.new && mv install.sh.new install.sh` (or re-clone; the repo's `.gitattributes` enforces LF on new clones). |
| `--dir` seems ignored | `--dir` only applies with `--project`; the installer now errors instead of silently installing to the global dir. |
| `--model` rejected | Use `provider/model` or `provider/model#variant` — no spaces, no bare model names. |
| `opencode.jsonc` breaks startup | Restore the newest `.bak-<timestamp>` file the installer made; validate with `opencode debug config`. Escape hatches: `OPENCODE_DISABLE_PROJECT_CONFIG=1`, `OPENCODE_CONFIG_CONTENT='{"$schema":"https://opencode.ai/config.json"}'`. |
| Subagent can't spawn subagents | By design (depth 1 + `task: deny`). Keep delegations self-contained with full context. |
| Reviewer says it cannot see the change | Give it the diff and acceptance criteria; it is also instructed to run `git status`/`git diff` itself. |

## Uninstall

```bash
bash install.sh --uninstall
# project scope: bash install.sh --project --dir /path/to/repo --uninstall
```

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
```

Backups (`*.bak-<timestamp>`) are intentionally left in place; delete them yourself once you are happy.

## Repo checks

```bash
bash scripts/check.sh
```

Checks line endings/invisible characters, shell syntax, agent/skill/command frontmatter, skill name/dir agreement, verdict tokens, the `--help` output, and the JSONC snippet. CI runs it plus `shellcheck` and a PowerShell parse check.

## License

[MIT](LICENSE) — do what you want, no warranty. Not affiliated with opencode, Moonshot, Zhipu, or NVIDIA.
