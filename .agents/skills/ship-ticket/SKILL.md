---
name: ship-ticket
description: Ship one agent-ready ticket from .scratch/ as pull requests ready for human review. Use when asked to ship, implement or pick up a ticket, or to work the frontier of a map.
---

# Ship a ticket

Read `docs/agents/factory.md` first: it defines the limits, ticket states and roles used here.

The argument is a ticket path (`.scratch/<effort>/issues/<NN>-<slug>.md`). With none, take the first agent-ready, unclaimed ticket on the frontier of the active map, in its take-order (`docs/agents/issue-tracker.md`).

Steps 1–3 run once. Steps 4–10 run once per slice. When a budget runs out or you are stuck, go to [Handing back](#handing-back).

## 1. Check

- The ticket is agent-ready. If not, stop and say what is missing.
- The ticket file is on `origin/master`. If not, stop: its effort must be merged first.
- After `git fetch origin`, `git branch -r --list 'origin/agent/<effort>-<NN>'` is empty. If not, it is claimed: stop.

## 2. Claim

1. Work in a git worktree of its own; make one if you are not in one.
2. `git switch --no-track -c agent/<effort>-<NN> origin/master`. Use exactly this name, so a ticket has one possible claim. `--no-track` keeps a bare `git push` away from `master`.
3. Set `Status: claimed`, add an empty `## Progress` section if there is none, and commit as `Claim <effort> #NN`.
4. `git push -u origin <branch>`. If origin rejects it because the branch exists, another session won the claim: stop and leave the ticket alone.
5. Run `npm ci` if there is a `package-lock.json`: a new worktree has no `node_modules`.

## 3. Plan

Run `/plan-feature <ticket>`. Done when the plan commit is pushed. From here `.scratch/<effort>/plans/<NN>/plan.md` is the contract, and its **Slices** table says how many PRs to open.

## 4. Implement the slice

| Slice | Branch | Base |
| --- | --- | --- |
| 1 | `agent/<effort>-<NN>` (the claim) | `origin/master` |
| *k* | `agent/<effort>-<NN>-p<k>`, made with `git switch --no-track -c` | slice *k*−1's branch |

- Use `/tdd` at the plan's **[seam]** markers. They are the seam confirmation `/tdd` asks a user for, so proceed on them.
- After each green step: commit, push, and add a line to `## Progress` (done / next / blockers).
- **Converge on the metrics.** Once the slice's steps are done, run `FACTORY_BASE=<base> .scratch/<effort>/plans/<NN>/success.sh` and record the table in `## Progress`. While a metric fails, improve the code and rerun, for at most **5 rounds**.

Done when every metric passes, except those for a later slice and those on the PR or metrics file, which step 7 settles. Note each exception in `## Progress`.

## 5. Verify

`npm run verify` is green, if `package.json` has it.

## 6. Open the draft PR

```bash
gh pr create --draft --base <master, or the slice below> --title "<ticket title> (slice k/n)" --body-file <filled .github/pull_request_template.md>
```

Fill every section of the template, with the metrics table from the last `success.sh` run. Mark the review verdicts pending. In a stack, every body lists all the PRs in merge order.

## 7. Record

Write `.scratch/code-factory/metrics/<effort>-<NN>.md` in the shape its README gives, with this PR's URL and `Outcome: draft-open`. On a later slice, add a `PR:` line to the same file. Add a `## Progress` line, commit and push.

Done when `success.sh` passes every metric for this slice.

## 8. Review

Run these against the slice's base, each in a fresh context:

| Review | Run | Inputs |
| --- | --- | --- |
| Correctness | `/code-review` | the base |
| Spec | `spec-reviewer` **twice**, with identical prompts | ticket, `plan.md`, base, PR number |
| Scope | `scope-reviewer` | ticket, `plan.md`, slice number, base |
| Silent failures | `silent-failure-hunter`, when the diff touches calls to git, the filesystem, the network or a model | ticket, `plan.md`, base |

Spec review passes only if both runs pass; act on the union of their gaps.

Put this in every prompt:

> Draft PR #<n> is open and the metrics file is written. Two clauses are pending by design: the **PR body refresh** (review verdicts, rejected findings, accepted risks and the final metrics table), so a stale body there is not a gap; and the PR being **marked ready**. Both happen after this review. Judge everything else.

Sort each finding:

- **Fix** it if normal use can reach it. Add the regression test. If the fix touches a common path, test that path too.
- **Accepted risk** if it needs an unusual environment (odd permissions, races, adversarial or obfuscated input, exotic filesystems). Add a one-line comment at the site and a line in the PR body.
- **Frozen file** (`success.sh` or a metric helper): hand back if the finding could make a metric pass falsely. Otherwise it is an accepted risk.
- **Reject** it if it is wrong, with the reason in the PR body.

Commit and push the fixes, then rerun each review that failed (both spec runs if either failed), for at most **2 rounds**.

Every commit that reaches CI has been reviewed. If the last round still fails, go back to the last reviewed commit and list what is left in the PR body. Hand back if normal use can reach any of it.

Done when every review passes, or all that remains is accepted risk.

## 9. Final commit

CI should run once, on the commit that gets marked ready, so this commit carries the slice's final state:

- `## Progress` ends with the review verdicts, the `success.sh` result, and `Next: CI green, then gh pr ready`.
- On the last slice, the metrics file says `Outcome: ready` and the ticket says `Status: resolved`, which takes effect on merge.

Push it. Then refresh the PR body with the verdicts, rejected findings, accepted risks and final metrics table: `gh pr edit <n> --body-file <file>`.

## 10. CI, then ready

Watch `gh pr checks <n>`. If it is red, push a fix that also raises `CI rounds:` in the metrics file and adds a `## Progress` line, for at most **2 rounds**.

Run `gh pr ready <n>` when, on the head commit, CI is green, `success.sh` passes for this slice, and step 8 is done. That is your last action on the slice: leave its branch as it is, and leave approval and merge to the human.

Start the next slice at step 4. After the last one, report:

- PR links in merge order
- each acceptance criterion, met or not met
- the final metrics table
- the design decisions and why, if there was design
- what the reviewer should look at first

## Handing back

1. Set `Status: ready-for-human`.
2. Write what failed and what you tried in `## Progress`.
3. Set `Outcome: handed-back` in the metrics file, writing the file if step 7 has not run.
4. Commit and push. If there is a PR, comment on it and leave it a draft.
5. Give the same report as step 10, starting with why you stopped.

## Pausing or moving

When the user is closing the laptop or moving to the cloud: commit work in progress, write the exact next step in `## Progress` (including the planning stage), and push. The next session resumes from the branch.
