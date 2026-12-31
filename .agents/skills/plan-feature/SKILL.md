---
name: plan-feature
description: Plan a feature before implementing it. Two fresh, independent plans, converged into one, attacked by an adversarial critic, fixed by a fresh agent, with executable success metrics. Use before implementing any feature or ticket, or when asked to plan one. /ship-ticket runs it as its planning step.
---

# Plan a feature

Never implement a feature without a final plan from this skill. The argument is a ticket path (`.scratch/<effort>/issues/NN-slug.md`).

Everything goes in `.scratch/<effort>/plans/<NN>/`:

| File | Written by |
| --- | --- |
| `plan-a.md`, `plan-b.md` | two `planner` subagents, in parallel |
| `plan-converged.md` | you |
| `critique.md` | `plan-critic` subagent |
| `plan.md` | `plan-fixer` subagent. **The final plan; implementation follows it.** |
| `success.sh`, `success-baseline.txt` | you, from `plan.md` |
| metric helper scripts, `helpers-validation.txt` | you, from `plan.md`, when a metric needs a helper |

Templates: [plan-template.md](plan-template.md), [success-template.sh](success-template.sh).

**Running a role.** `planner`, `plan-critic` and `plan-fixer` are roles in `code-factory/roles/`. Run each as a subagent with a fresh context. If your agent has no subagents, run each in a separate new session; see `docs/agents/agents.md`. Never play a role yourself in this conversation: the independence is the point.

**Saving a role's output.** The planner, critic and fixer are read-only, so you write their files. Each one's result is its whole document: the plan starts at `# Plan:`, and the critique ends at its `Verdict:` line. That result may arrive as a final message or as a hand-back message; either way, write it to the file unchanged. When a result is a summary or is cut off (no `# Plan:` heading, no `Verdict:` line), ask that same subagent or session for the whole document, and save the reply. If it can no longer be reached, run the role again.

## 1. Two fresh plans (parallel)

Launch two `planner` subagents, in parallel if your agent can, so neither sees the other. Each gets the ticket path, the template path, and its lens:

- **Plan A, lens "minimal":** the simplest design that fully meets every acceptance criterion. Fewest moving parts, smallest surface, no speculative generality.
- **Plan B, lens "robust":** design for failure modes, edge input, and testability first. Clear seams, and fit with the decided tickets and the work that will build on this.

Save their documents as `plan-a.md` and `plan-b.md`.

## 2. Converge

Write `plan-converged.md` in the template. For each section, take the stronger choice from A or B, or combine them, and record why:

```markdown
## Convergence notes
| Decision | From (A / B / both / new) | Why |
```

Success metrics: take the union, drop duplicates, and keep the stronger version of overlapping metrics. Where A and B disagree on something you cannot settle from evidence, list it under **Risks and unknowns** for the critic.

## 3. Adversarial critique

Launch a `plan-critic` subagent with the ticket and `plan-converged.md`. Save its document as `critique.md`.

## 4. Fix (fresh agent)

Launch a **new** `plan-fixer` subagent with the ticket, `plan-converged.md` and `critique.md`. Save its document as `plan.md`.

If `plan.md`'s critique-resolution table rejects a **blocker**, read its reason. If you are not convinced, run one more critic → fixer round on `plan.md`. After that round, hand back to the human: set the ticket to `Status: ready-for-human` and give the reason in `## Progress`.

## 5. Make the metrics executable

1. Write `success.sh` from `plan.md`'s Success metrics table, one `metric` line per row, using the template. Single-quote every command, and add every variable the plan introduces to the template's `export` line: each metric runs in a child `bash -c`, which sees exported variables only.
2. **Validate each metric helper before the freeze.** When a metric calls a helper script the plan adds, the plan commit freezes that helper too, so find its bugs now:
   - Write a throwaway reference implementation in a `mktemp -d` directory outside the repo, just enough to satisfy the metrics. It never enters the repo; the real code is still written test-first in implementation.
   - **Positive run:** run every helper subcommand against the reference. Each must pass.
   - **Negative runs:** swap in broken variants (an empty result, code that never throws, tests with no assertions, whatever each metric guards against). Each metric that guards against a variant must fail on it, with its stated reason.
   - Fix the helper until both runs come out right. Save the runs (commands, exit codes, reasons, and any helper bug found) as `helpers-validation.txt`, then delete the reference.
3. Run `FACTORY_BASELINE=1 success.sh` and save the output as `success-baseline.txt`. It must exit 0: every new-behavior metric **fails** with the reason its `fail:<reason>` expects, and every regression guard and boundary **passes**. A `WRONG` line means the metric or its expectation is off:
   - A new-behavior metric that passes before any code exists measures nothing: strengthen it in `success.sh` and `plan.md`.
   - A metric that fails for another reason than planned is failing on the wrong thing: fix the metric, or correct the expected reason in both files when the actual reason is the genuine missing input.

   Rerun until it exits 0.
4. The plan must have a **Boundaries** section with at least B1 (`tests-not-weakened`) and B2 (`paths-within`) as metrics. Without boundaries, "make the metrics pass" invites deleting or loosening tests.
5. Prefer metrics that check against an outside source of truth (for example git on a fixture repo) over expected values the agent writes itself.

## 6. Commit the plan

Commit the whole `plans/<NN>/` directory as `Plan <effort> #NN`, then push. This commit freezes the metrics and their helpers. Changing `success.sh` or a helper later needs a justification in the PR body, and the scope reviewer checks for it.

## Outside the factory

In a session you are driving, run the same steps. Skip the ticket status changes if there is no ticket; write the plan under `.scratch/<feature-slug>/plans/01/`.
