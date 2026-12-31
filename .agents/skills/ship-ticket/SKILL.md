---
name: ship-ticket
description: Take one agent-ready ticket from .scratch/ to ready-for-review PRs against master, following the factory blueprint (plan, converge, critique, implement against success metrics, review against the ticket). Use when asked to ship, implement, or pick up a ticket, or to work the frontier of a map.
---

# Ship a ticket

Follow `docs/agents/factory.md`. The argument is a ticket path (`.scratch/<effort>/issues/NN-slug.md`). With no argument, take the first agent-ready, unclaimed ticket on the frontier of the active map, respecting its take-order.

## 1. Check (deterministic)

- `Status: ready-for-agent`, every `Blocked by:` ticket is `resolved`, and there is an `## Acceptance criteria` section. If not, stop and say what is missing.
- Not claimed: `git fetch origin`, then `git branch -r --list 'origin/agent/<effort>-<NN>'` is empty. If it is claimed, stop.

## 2. Claim (deterministic)

- If not already in a worktree, enter one. Create the branch with `git switch --no-track -c agent/<effort>-<NN> origin/master`: exactly that name (no slug, so the claim is unique). `--no-track` keeps `origin/master` from becoming its upstream, so a bare `git push` never targets `master`. Being on an `agent/*` branch is what makes this an agent session: the factory hooks apply from here on.
- If the ticket file is not on `origin/master`, stop: the effort must be merged to `master` before agents can ship its tickets.
- Set the ticket's `Status: claimed`, add an empty `## Progress` section if missing, commit (`Claim <effort> #NN`), and `git push -u origin <branch>`.
- **The push is the claim.** If it is rejected because the branch already exists on origin, another session claimed the ticket first: stop and leave the ticket alone.

## 3. Plan (subagents)

Run `/plan-feature <ticket>`:
1. two fresh plans (minimal and robust)
2. you converge them
3. an adversarial critic attacks the converged plan
4. a fresh fixer writes the final `plan.md`
5. metric helpers validated, then `success.sh` checked against its expected failing baseline

The plan commit is pushed. From here on, `.scratch/<effort>/plans/<NN>/plan.md` is the contract, and its **Slices** table says how many PRs to open.

## 4. Implement the slice (agent)

Steps 4–10 run once per slice, in the plan's order. Slice 1 is on the claim branch. Slice *k* > 1 is on `agent/<effort>-<NN>-p<k>`, created with `git switch --no-track -c` from slice *k*−1 and pushed with `git push -u origin <branch>`.

- Use `/tdd` at the plan's **[seam]** markers. `/tdd` asks to confirm seams with the user; in an agent session the plan's **[seam]** markers are that confirmation, so proceed on them. Typecheck and run single test files as you go.
- After each green step: commit, push, and add one line to the ticket's `## Progress` (done / next / blockers).
- **Converge on the metrics.** Run `FACTORY_BASE=<this slice's base> .scratch/<effort>/plans/<NN>/success.sh` after the slice's steps are done, and record the PASS/FAIL table in `## Progress`. While anything fails, improve the code (not the metric) and rerun. Allow at most **5 improvement rounds** per slice. If it is still failing after that, hand back. Two kinds of failing metric are expected here; note each as such: a metric for a later slice, and a metric on the PR or the metrics file, which pass from step 7.

## 5. Verify (deterministic)

`npm run verify` must be green (once it exists). The Stop hook enforces this.

## 6. Open the draft PR (deterministic)

```bash
gh pr create --draft --base <master, or the slice below> --title "<ticket title> (slice k/n)" --body-file <filled .github/pull_request_template.md>
```

Fill every section of the template you can now: the plan link, the stack, what changed, and the metrics table from the last `success.sh` run. Mark the review verdicts pending; step 9 fills them in. For a stack, list every PR in the stack in each body, with the merge order.

## 7. Record (deterministic)

Write `.scratch/code-factory/metrics/<effort>-<NN>.md` in the shape its README gives, with this PR's URL and `Outcome: draft-open`. On a later slice, add its `PR:` line to the same file. Rerun `success.sh`: everything for this slice passes now, including any metric on the PR or the metrics file. Add a `## Progress` line, commit, and push. Do not edit the map's `map.md`; the human adds Decisions-so-far after merge.

## 8. Review against the ticket (subagents)

Launch these against the slice's base, in parallel if your agent can, each in a fresh context (how, for your agent: `docs/agents/agents.md`) (`origin/master`, or the slice below):
- `/code-review`: correctness.
- **Two** `spec-reviewer` subagents, A and B, with identical prompts: the ticket, `plan.md`, the base, and the PR number. Neither sees the other. Spec review passes only if **both** pass; take the union of their gaps. An issue only one of them caught is still real.
- A `scope-reviewer` subagent with the ticket, `plan.md`, the slice number, and the base. It looks for creep, missing work, and weakening.
- A `silent-failure-hunter` subagent, when the diff adds or changes code that calls git, the filesystem, the network, or a model.

Put this in every reviewer's prompt, so none of them judges an open clause as unmet:

> Draft PR #<n> is open and the metrics file is written. Two clauses are pending by design: the **PR body refresh** (review verdicts, rejected findings, accepted risks and the final metrics table), which happens after this review in step 9, so a stale body there is not a gap; and the PR being **marked ready**, which happens after this review and CI. Judge everything else.

Fix the real findings, then commit and push. Rerun whichever reviewer failed (both spec reviewers if either failed), at most 2 rounds. Findings you reject go in the PR body with the reason. A bug found here gets a regression test that fails without the fix.

**Accepted risks.** A finding that needs an unusual environment (odd permissions, races, adversarial or obfuscated input, exotic filesystems) is an accepted risk, not a fix: a one-line comment at the site and a line in the PR body's accepted risks. Only findings reachable in normal use block. Do not trade a common workflow for a rare one: a fix that touches a normal path needs a test of that normal path too.

**No unreviewed last fix.** Every commit that reaches CI must have been reviewed. If the last allowed round fails and its fixes would be the final commit, prefer reverting to the last reviewed state and documenting the remaining findings as accepted risks or open items in the PR body; hand back only if a remaining finding is reachable in normal use.

**Findings on frozen files** (`success.sh` and the metric helpers the plan commit froze) cannot be fixed without breaking the freeze. If the finding could make a metric pass falsely, hand back. Otherwise list it in the PR body as an accepted risk.

## 9. Final commit and PR body (deterministic)

The last commit before CI carries the slice's final state, so CI runs once on it and nothing follows it:
- `## Progress` gets its final line: the review verdicts, the `success.sh` result, and `Next: CI green, then gh pr ready`.
- On the last slice, the metrics file says `Outcome: ready`.

Commit these with the last review fix, or on their own if no review needed a fix, then push. Then refresh the PR body with the review verdicts, rejected findings, accepted risks and the final metrics table: `gh pr edit <n> --body-file <file>`. Editing the body starts no CI run.

## 10. CI, then ready for review (agent, capped)

`gh pr checks <n>`. If red, fix it in a commit that also raises `CI rounds:` in the metrics file and adds a `## Progress` line, then push (round 1). Still red, the same again (round 2). Still red: hand back.

When CI is green on the head commit, `success.sh` passes for this slice (metrics and boundaries), and every review in step 8 passes, mark it ready: `gh pr ready <n>`. The guard only allows this when every check on the PR has passed. Push nothing to this slice after that. **Never approve or merge.** The human merges bottom-up, deleting each merged branch, so GitHub retargets the next PR to `master`.

## Handing back

Before handing back on a spent review budget, sort what is left: if every remaining finding is an accepted risk (unusual environment, documented in a code comment and the PR body), the reviews pass; continue to step 9 on the last reviewed commit. Hand back only for a finding reachable in normal use.

When a retry budget is spent, a plan blocker is unresolved, or you are stuck: set `Status: ready-for-human`, write what failed and what you tried in `## Progress`, set `Outcome: handed-back` in the metrics file (write it now if step 7 has not run), commit and push, comment on the PR if there is one, leave it as a draft, and stop.

Report: PR links in merge order, acceptance criteria met or not met, the final metrics table, the design decisions taken and why (if the ticket involved design), and anything the reviewer should look at first.

## Moving to the cloud

If the user says they are closing the laptop: commit WIP, push, update `## Progress` with exact next steps (including the planning stage reached), then move this session to the cloud if your agent can, or start a cloud session on the pushed branch. The same rules apply there.
