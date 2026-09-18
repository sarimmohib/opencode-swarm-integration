# opencode Swarm Integration

Multi-agent swarm kit for [opencode](https://opencode.ai): one orchestrator primary agent, four specialized subagents, three skills, and a `/team` command. Inspired by Kimi's **Agent Swarm**, CrewAI's hierarchical crews, ZCode's subagents, and NVIDIA's supervisor/expert pattern — implemented with opencode's **native** subagents (no extra frameworks, no extra dependencies, no extra cost).

Works with **any provider/model**. Default: every agent **inherits your current session model** (no `model:` pins), so orchestrator and subagents run whatever you're running. `install.sh` can optionally pin models per role.

## What's inside

| Path | What it is |
|---|---|
| `agents/orchestrator.md` | Primary agent. Decomposes tasks, fans out to workers in parallel via the Task tool, synthesizes, verifies (max 2 review rounds). |
| `agents/swarm-planner.md` | Subagent. Read-only planning: file-level subtasks with goal, scope, acceptance criteria, dependencies. |
| `agents/swarm-coder.md` | Subagent. Implements well-specified changes within its assigned files. |
| `agents/swarm-reviewer.md` | Subagent. Read-only review ending in `APPROVED` or `CHANGES NEEDED` with file:line + fix. |
| `agents/swarm-tester.md` | Subagent. Runs builds/linters/tests, reports `TESTS: PASS/FAIL`. Never edits. |
| `skills/swarm-orchestration/` | When to fan out vs do directly, worker selection, parallel-call protocol. |
| `skills/task-decomposition/` | How to split multi-file work into parallelizable subtasks. |
| `skills/review-verdict/` | Independent review gate format. |
| `commands/team.md` | `/team <task>` — runs the full plan → code → review → test loop. |
| `opencode.jsonc.snippet` | Base-model config block (optional). |
| `install.sh` | One-shot installer (backs up anything it overwrites). |

## Setup for AI agents (opencode, fresh machine)

> Paste this to your agent, or follow it yourself. Assumes `opencode` is installed.

```bash
git clone https://github.com/sarimmohib/opencode-swarm-integration.git /tmp/opencode-swarm-integration
bash /tmp/opencode-swarm-integration/install.sh   # default: inherit your current model
# optional pins:
# bash /tmp/opencode-swarm-integration/install.sh --model anthropic/claude-sonnet-4-6
# bash /tmp/opencode-swarm-integration/install.sh \
#   --orchestrator-model anthropic/claude-opus-4-6 \
#   --subagent-model anthropic/claude-haiku-4-6 \
#   --subagent-variant low
```

Then:

1. If you edited `opencode.jsonc` (optional base-model block from `opencode.jsonc.snippet`), keep `$schema` and existing fields.
2. **Quit and restart opencode** (config loads once at startup, no hot-reload).
3. Verify:
   ```bash
   opencode agent list | grep -E "orchestrator|swarm-"
   opencode debug skill | grep -E "swarm|decomposition|verdict"   # names appear in output
   opencode debug agent orchestrator | head -5
   ```

Manual install (no script): copy `agents/*.md` → `~/.config/opencode/agents/`, `skills/*/` → `~/.config/opencode/skills/`, `commands/*.md` → `~/.config/opencode/commands/`. Project-scoped instead of global? Use `.opencode/agents/`, `.opencode/skills/`, `.opencode/commands/` in your repo (project overrides global). Tip: skills can also stay in the clone and be referenced via `skills.paths` in config; agents and commands **must** live in the config dirs.

## Usage

- `/team <task>` — full swarm run (plan → parallel code → review → test).
- `Tab` — switch to the `orchestrator` primary agent mid-session.
- `@swarm-planner`, `@swarm-coder`, `@swarm-reviewer`, `@swarm-tester` — invoke a worker directly; `@explore` / `@general` (built-ins) for research.
- Skills trigger automatically on keywords (`swarm`, `decompose`, `review`, …).

## Adapting to your provider/model

`install.sh` flags (per-role flags win over `--model`):

| Flag | Effect |
|---|---|
| *(none)* | **Default.** No pins — orchestrator and subagents inherit your current session model (and variant). Recommended. |
| `--model M` | Pin **all** agents to `M` (e.g. `opencode/muse-spark-1.3-contributor-free`). |
| `--orchestrator-model M` | Pin only the orchestrator (e.g. a strong model for planning/delegation). |
| `--subagent-model M` | Pin only the 4 workers (e.g. a fast/cheap model for execution). Combine with the above for split roles. |
| `--variant V` / `--orchestrator-variant V` / `--subagent-variant V` | Reasoning effort (`minimal\|low\|medium\|high\|xhigh`, provider-dependent). Only applies to **pinned** agents — inherited agents always follow your session variant, and a pinned agent whose model differs from your session model uses its default variant. |

Notes:

- **Free-tier (Zen) users:** you need nothing — inherit mode picks up your session model automatically (including variants like `xhigh`). No token needed; the built-in provider sends `Bearer public` + session headers itself. Prefer `--subagent-model` with a light model if you want to spare quota on workers.
- **Keep the `bash` tool available to every agent** (see warning below). `edit: deny` is fine and encouraged for reviewer/tester/planner.

## ⚠️ Known gotcha (verified live, opencode 1.18.31, Zen free tier)

**Never set `bash: deny` on an agent.** A subagent whose request omits the `bash` tool definition gets rejected by the gateway with:

> `Error from provider (Console): OpenCode's free tier can only be used in OpenCode`

even though headers/auth are identical to working agents. Proven by bisection: same model, same options, same headers — `edit: deny` alone works, adding `bash: deny` breaks every call (5+ reproductions, including side-by-side parallel probes where sibling agents succeeded). Even the built-in read-only `explore` agent explicitly allows bash. If you want least privilege, restrict bash *commands* — but do **not** remove the tool itself until this is fixed upstream. (Also verified neutral: model `variant`, `temperature`, prompt text, network, quota.)

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Subagent failed ... free tier can only be used` | Check that agent's frontmatter for `bash: deny` and remove it (see above). |
| `429` / `FreeUsageLimitError` / rate limit | Shared free quota is busy — wait seconds, retry once, or continue sequentially instead of parallel. |
| Agents/skills missing after install | You didn't restart opencode. Quit fully and start again, then re-run the verify commands. |
| `Unknown agent type` from Task tool | Agent filename must match (`orchestrator.md` → `orchestrator`); check `opencode agent list`. |
| `opencode.jsonc` breaks startup | Restore the `.bak` file `install.sh` made; validate with `opencode debug config`. Escape hatches: `OPENCODE_DISABLE_PROJECT_CONFIG=1`, `OPENCODE_CONFIG_CONTENT='{"$schema":"https://opencode.ai/config.json"}'`. |
| Subagent can't spawn subagents | By design (`subagent_depth` default 1). Keep delegations self-contained with full context. |

## Uninstall

```bash
rm ~/.config/opencode/agents/orchestrator.md ~/.config/opencode/agents/swarm-{planner,coder,reviewer,tester}.md
rm -rf ~/.config/opencode/skills/{swarm-orchestration,task-decomposition,review-verdict}
rm ~/.config/opencode/commands/team.md
# then restart opencode
```

## License

MIT — do what you want, no warranty. Not affiliated with opencode, Moonshot, Zhipu, or NVIDIA.
