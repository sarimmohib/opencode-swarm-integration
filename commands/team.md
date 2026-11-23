---
description: Run a parallel subagent team (plan, code, review, test) on a complex task.
agent: orchestrator
---

Work as the orchestrator agent: decompose the following task, fan out to
specialized subagents in parallel, verify with review + tests (max 2
fix-and-re-review rounds), and report the merged result.

Task: $ARGUMENTS

If the task above is empty, ask the user what to work on instead of guessing.
