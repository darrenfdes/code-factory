# Code factory

How coding agents turn tickets into pull requests in this repo, whichever agent you use. What differs per agent is in [agents.md](agents.md). Humans steer (specs, scenarios, review, merge); agents execute (plan, implement, verify, open PRs).

## Policy

| Decision | Rule |
| --- | --- |
| Base branch | `master`. Every PR lands on it, directly or through a stack. See [Changing the base branch](#changing-the-base-branch). |
| Planning | **No implementation without a final plan** from `/plan-feature`: two fresh plans → converged → adversarial critique → fixed by a fresh agent, with executable success metrics. See [Planning](#planning). |
| Where agents run | Local git worktrees, one ticket per worktree. Move to the cloud when the laptop will close (see [Cloud handoff](#cloud-handoff)). |
| PRs | As many as the plan's slices: **stacked** when more than one (slice 1 → `master`, slice *k* → slice *k*−1). Agents open them as drafts. |
| Ready for review | The agent marks a PR ready **only** when CI, `success.sh`, and both ticket reviews pass. The guard checks CI before allowing `gh pr ready`. |
| Merge | **Human approval on every PR.** Agents never approve or merge. The repo owner merges, bottom-up for a stack. |
| Retry budget | At most **5 metric-improvement rounds** per slice, **2 review rounds**, and **2 CI fix rounds** per PR, then hand back to a human. |
| Holdout | `scenarios/cases/` is not readable or editable by agent sessions. |
| The factory itself | Agent sessions cannot modify `code-factory/`, `.github/`, `.ignore`, an agent's config directory (`.agents/`, `.claude/`, `.codex/`, `.cursor/`, `.gemini/`), existing lint/format/test configs, or a committed `success.sh`. Changes to the factory come from your own sessions. |

### Agent sessions vs your sessions

The rules bind **agent sessions** only: a session whose checkout is on an `agent/*` branch, or one started with `FACTORY_AGENT=1`. Detecting by branch means a session moved to the cloud stays an agent. Sessions you drive on any other branch are not restricted, so you can tell your agent to merge a PR you have approved.

### Enforcement

`code-factory/hooks/guard.sh` runs before each tool call and blocks agent sessions from:
- merging or approving, through `gh pr` or `gh api` (REST or GraphQL, including an `--input` request body), and `gh` aliases, which hide what they run;
- marking a PR ready while any of its checks is failing or pending;
- opening a non-draft PR, or a PR (or `gh pr edit --base`) to any base but `master` or an `agent/*` slice;
- pushing to `master`/`main`. This includes `refs/heads/...`, `git -C` into a checkout on it, and `--all`, `--mirror`, `--prune` or wildcard refspecs;
- switching to `master`/`main`, including with options or `--track origin/master` (`git checkout master -- <path>` only restores files and is allowed);
- force pushes;
- skipped hooks (`--no-verify`, `commit -n`, `core.hooksPath` set through `git -c`, `git config` or `GIT_CONFIG_*`, or writes to `.git/config` and `.git/hooks/`, the main checkout's in a worktree), and `!` shell aliases;
- reaching `scenarios/` through the shell or file tools;
- **modifying the factory or weakening its gates**.

That last rule covers file tools, and shell writes whose target is `code-factory/`, `.github/`, `.ignore`, an agent's config directory, an existing lint/format/test config, or a committed `success.sh`. Shell writes are redirect targets, and the files named by `sed -i`, `cp` (its destination), `mv`, `rm`, `tee`, `git checkout --` and similar. Creating a new config is allowed. `AGENTS.md` and this file are not blocked: they only affect later sessions, every edit reaches you in a PR, and the scope reviewer flags them. The guard fails closed for agents if `jq` is missing or the tool call cannot be read, and a tool it does not know counts as one that writes.

`code-factory/hooks/verify-on-stop.sh`, run when the agent stops, is the `verify` gate and does not need `jq`. `code-factory/hooks/session-context.sh`, run at session start (and after compaction, where the agent reports it), hands an agent session its ticket, `## Progress`, slice and plan, so new, cloud and compacted sessions resume where the last stopped. All three share `code-factory/hooks/factory-lib.sh`. Tests: `code-factory/hooks/test/run.sh` and `code-factory/hooks/test/agents.sh`.

How each agent runs these hooks, and what covers an agent that has none, is in [agents.md](agents.md).

The guard lexes each command (`shell_lex` in `factory-lib.sh`) and judges each simple command by its own words.
- **Data is not a command.** Text in a quoted argument (a commit message, a PR title or body) doesn't count, and nor does a heredoc that is only data (notes, a file's contents).
- **Code that runs still counts:** `$(...)`, backticks, `bash -c '…'`, `eval`, `ssh`/`watch` command strings, a heredoc or pipe fed to a shell, and a heredoc written to a file the same command then runs.
- **Interpreter code is matched as plain text,** including its strings: `python3 -c`, `node -e`, `perl -pe`, a heredoc fed to `python3`, and a script run with a `#!` line for one. A script's own arguments are data.

It is still a seatbelt, not a lock: it reads commands, not what they do. GitHub branch protection on `master` is the lock: turn it on.

Agents branch from `origin/master`, so an effort's map and tickets must be merged to `master` before agents can ship them.

## Ticket lifecycle

A ticket is a Markdown file in `.scratch/<effort>/issues/` (see `issue-tracker.md`). The factory adds:

1. **Agent-ready** — `Status: ready-for-agent`, every `Blocked by:` ticket resolved, and an `## Acceptance criteria` section of checkable bullets. No acceptance criteria → not agent-ready.
2. **Claimed** — a branch named exactly `agent/<effort>-<NN>` exists on origin. No slug, so one ticket has one possible claim branch and a second push is rejected. Branch existence *is* the claim, so parallel worktrees see it without sharing a working tree. Also set `Status: claimed` in the ticket on that branch. Then run `npm ci` once `package-lock.json` exists: a new worktree has no `node_modules`, and the Stop hook needs them.
3. **Planned** — `.scratch/<effort>/plans/<NN>/plan.md` and `success.sh` committed (`Plan <effort> #NN`).
4. **In PR** — one PR per slice, opened as a draft before the reviews, so the reviewers judge the real PR and the metrics file. The agent marks it ready once every gate passes; that and the PR body refresh (step 9) are the clauses still pending during review.
5. **Resolved** — the human merges every PR in the stack. The ticket's `Status: resolved` rides in the PR. Agent PRs do not edit `map.md`, because parallel PRs would conflict on Decisions-so-far; add those lines after merge.
6. **Handed back** — retry budget spent, an unresolved plan blocker, or the agent is stuck: `Status: ready-for-human`, reason in `## Progress`, PR stays draft.

### Ticket shape

```markdown
Status: ready-for-agent
Type: task
Blocked by: 03, 04

# <imperative title using CONTEXT.md terms>

<what and why, two to five sentences>

## Acceptance criteria
- [ ] <observable, checkable outcome>
- [ ] `npm run verify` is green

## Progress
<!-- the agent appends here: done, next, blockers. The next session (local or cloud) resumes from this. -->
```

## Skills, roles and subagents

- `/name` in these docs means the skill called `name`. How you invoke it depends on your agent.
- A **role** is a prompt in `code-factory/roles/`. "A `planner` subagent" means that role, run in a fresh context that has not seen this conversation. [agents.md](agents.md#running-a-role) says how, including for an agent with no subagents.

## The blueprint

The `/ship-ticket` skill (`.agents/skills/ship-ticket/SKILL.md`) runs this. **D** = deterministic step (a command, same every time). **A** = agent step (judgment).

| # | Step | Kind |
| --- | --- | --- |
| 1 | Check the ticket is agent-ready and unclaimed | D |
| 2 | Worktree + branch `agent/<effort>-<NN>` from `origin/master` with `--no-track`, push it (claim) | D |
| 3 | `/plan-feature`: plans A and B → converge → critique → fix → helpers validated → `success.sh` with its expected failing baseline → commit | A (subagents) |
| 4 | Per slice: `/tdd` at the plan's seams; run `success.sh` and improve until green (≤ 5 rounds) | A, capped |
| 5 | `npm run verify` green; commit and push after each green step | D |
| 6 | `gh pr create --draft` (stacked), template filled except the review verdicts | D |
| 7 | Write `.scratch/code-factory/metrics/<effort>-<NN>.md` with the PR URL; `success.sh` all green | D |
| 8 | `/code-review` + `spec-reviewer` ×2 + `scope-reviewer` (+ `silent-failure-hunter`) against the ticket and plan, with the PR body refresh and "marked ready" named as pending; fix (≤ 2 rounds), unusual-environment findings as accepted risks | A (subagents) |
| 9 | Final commit (last `## Progress` line; `Outcome: ready` on the last slice), push; refresh the PR body with `gh pr edit --body-file` | D |
| 10 | CI red → fix (≤ 2 rounds); all gates green on the head commit → `gh pr ready` | A, capped |

Steps 4–10 run once per slice. Agents stop at step 10, or at a hand-back. Merge is the human's.

**One CI run gates ready.** The final `## Progress` line (and, on the last slice, `Outcome: ready`) rides in the last commit before CI (step 9), so CI runs once on the commit that gets marked ready, and nothing is pushed after `gh pr ready`. A CI fix commit carries its own `## Progress` line and the raised `CI rounds:`.

## Planning

`/plan-feature` (`.agents/skills/plan-feature/SKILL.md`) runs before any implementation, inside or outside the factory. Its files go in `.scratch/<effort>/plans/<NN>/`:

1. **Two fresh plans.** Two `planner` subagents run in parallel, each with a clean context and a different lens: *minimal* (simplest design that meets every criterion) and *robust* (failure modes, seams, fit with later work).
2. **Converge.** The shipping agent merges them into `plan-converged.md`, recording which choice came from which plan and why.
3. **Adversarial critique.** A `plan-critic` subagent attacks the converged plan, looking for spec gaps, gameable metrics, false assumptions, bad slicing, scope, and seams. Every issue needs evidence.
4. **Fix.** A *new* `plan-fixer` subagent resolves every issue, fixing or rejecting each with a reason, and writes the final `plan.md`. A blocker it rejects unconvincingly gets one more critique round, then goes back to the human.
5. **Success metrics and boundaries.** `plan.md` defines metrics as shell commands that pass or fail, mapped to every acceptance criterion, plus **boundaries**: what the implementation must not do to get green. At minimum no deleted, skipped or thinned tests, and no changes outside the planned paths, checked with `.agents/skills/plan-feature/boundaries.sh`. Metrics prefer an outside source of truth (for example git itself on a fixture repo) over expected values the agent writes. They become `success.sh`. `FACTORY_BASELINE=1 success.sh` checks each metric against its expected baseline: new behavior **fails** with the reason the plan names, and guards and boundaries pass. A metric that passes before any code exists measures nothing. A helper script a metric calls is first validated against a throwaway reference implementation outside the repo, with broken variants it must catch. The plan commit freezes metrics and helpers; a later change needs a justification the scope reviewer checks, and a review finding on a frozen file is an accepted risk in the PR body, or a hand-back if it could make a metric pass falsely.

During implementation the agent converges on `success.sh`: implement, measure, improve the code (never the metric), and repeat, up to 5 rounds per slice.

## Design decisions

Any design of UI or something like it (screens, layouts, components, documents or visuals people look at) comes with an explanation of the decisions taken: what was chosen, why, and what was rejected. This applies in every session, inside or outside the factory. It is written down in three places:

- **Plan:** the `## Design decisions` section of `plan.md`.
- **PR:** the `## Design decisions` section of the PR body, updated to match what was built.
- **Report:** the agent's closing message to the human.

Work with no design says "None" in the plan and PR.

## Review against the ticket

Step 8 runs these reviews in parallel, against the slice's base, after the draft PR and the metrics file exist. Every reviewer prompt names the two clauses still pending, the PR body refresh (step 9) and "marked ready", so no reviewer judges them unmet:

| Review | Asks | By |
| --- | --- | --- |
| Correctness | Is the code right? | `/code-review` |
| Spec-based | Is every acceptance criterion and success metric *really* met? Evidence per item; a metric that passes while its criterion is not met counts as a failure. | **two** independent `spec-reviewer` subagents; both must pass |
| Scope-based | Does every change trace to a plan step for *this* slice? It lists creep, missing work, and weakening (edited `success.sh`, loosened tests, `map.md`, `AGENTS.md`, `scenarios/`). | `scope-reviewer` subagent |
| Silent failures | Can git, filesystem, network or model failures vanish into empty or stale output? | `silent-failure-hunter` subagent, when the diff touches those calls |

**Reviews converge.** Only findings reachable in normal use block. A finding that needs an unusual environment (odd permissions, races, adversarial or obfuscated input, exotic filesystems) is an accepted risk: a code comment at the site and a line in the PR body. Chasing ever-rarer cases spends the review budget and invites regressions in common workflows. Nothing reaches CI unreviewed: if the last allowed round's fixes would be the final commit, revert to the last reviewed state and document what is left instead.

## Stacked PRs

When `plan.md` has several slices, each gets its own branch and PR:

| Slice | Branch | PR base |
| --- | --- | --- |
| 1 | `agent/<effort>-<NN>` (the claim branch) | `master` |
| *k* | `agent/<effort>-<NN>-p<k>` | slice *k*−1's branch |

Each PR body lists the whole stack and its merge order. **Merge bottom-up, and delete each branch as you merge it** (`gh pr merge <n> --delete-branch`, or turn on "Automatically delete head branches" in the repo settings). GitHub then retargets the next PR to `master`. If you merge a PR without deleting its branch, the next PR still targets that branch, and merging it would land in the old branch, not `master`.

## Parallelism

Run up to 3–5 worktree sessions at once, only on tickets the map marks as independent (no shared `Blocked by:` chain, no overlapping files). Coupled tickets go one at a time.

## Cloud handoff

Local worktrees are the default. Before closing the laptop (a closed lid sleeps the machine; keep-awake only stops idle sleep):

1. The agent commits WIP and pushes its `agent/*` branch. Agents push after every green step, so origin is rarely far behind.
2. The agent updates the ticket's `## Progress`.
3. Move the session to your agent's cloud, or start a cloud session on the pushed branch. It resumes from the pushed branch, runs `npm ci`, and the same rules apply (draft PR, no merge).

This is a manual trigger: nothing detects the lid closing.

## Verification

- **`success.sh`** — the plan's success metrics for one ticket; run by the agent while implementing and by the spec reviewer.
- **`npm run verify`** — typecheck, lint, unit tests; target under 10 seconds. Created when the application is scaffolded. The Stop hook runs it before any agent may finish; CI runs it on every PR.
- **Regression tests** — every bug found in review or after merge gets a test that fails without the fix.
- **Scenarios** — end-to-end workflows, graded separately. See `scenarios/README.md`.

## Metrics

One file per PR in `.scratch/code-factory/metrics/` (format in its README), rolled up weekly. Review the rollup: merge-without-edits rate and CI rounds tell you where the harness needs work. A repeated failure gets a rule in `AGENTS.md` or a check in `verify`, not just a fix.

## Changing the base branch

`master` is defined in `code-factory/hooks/factory-lib.sh` (`BASE_BRANCH`) for the hooks. It is also written out in the CI triggers, the skills, the reviewer roles, this file and the hook tests. Find them all, change them together, then run `code-factory/sync.sh`:

```bash
grep -rn master code-factory .agents .github docs/agents
```
