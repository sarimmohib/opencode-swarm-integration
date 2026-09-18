---
name: swarm-orchestration
description: Orchestrate parallel subagent teams in opencode (Agent Swarm pattern). Use when a task has 2+ independent parts, or when the user says swarm, orchestrate, parallel agents, delegate, fan out, or team.
---

# Swarm Orchestration

Run complex work as an orchestrator-to-workers swarm: decompose, fan out in
parallel via the Task tool, then synthesize. This mirrors Kimi's Agent Swarm
(dynamic task decomposition + parallel domain-specialized subagents) and
CrewAI's hierarchical crews, implemented with opencode's native subagents.

## When to fan out vs do it directly

Fan out when: 2+ independent parts, research + implement can overlap,
multi-file changes in disjoint areas, or review/test should be independent.
Do it directly when: single-file change, trivial question, or parts are
strictly sequential with shared state.

## Protocol

1. DECOMPOSE — Split into independent subtasks with goal, scope (exact
   files), acceptance criteria, and dependencies. Independent = different
   files, no shared state.
2. FAN OUT — One Task tool call per independent subtask, all in a SINGLE
   block so they run in parallel. Assign disjoint file scopes; two writers
   must never share a file in one round.
3. Worker selection:
   - `swarm-planner` — ambiguous scope, needs a plan first.
   - `swarm-coder` — well-specified implementation.
   - `swarm-reviewer` — independent quality gate (APPROVED / CHANGES NEEDED).
   - `swarm-tester` — run tests/linters, report failures.
   - `explore` / `general` (built-in) — read-only research or self-contained
     mixed tasks.
4. SYNTHESIZE — Merge results; reviewer/tester findings win on quality.
5. VERIFY — coder output goes to reviewer then tester. Max 2
   fix-and-re-review rounds, then report honestly with leftovers.

## Limits

- Subagent depth is 1: workers cannot spawn subagents, so every delegation
  must be self-contained with full context.
- On free-tier rate limits (429 / FreeUsageLimitError): wait, retry once,
  or fall back to sequential delegation.
