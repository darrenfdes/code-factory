# Code Factory rules

Humans steer: they write specs, review and merge. Agents execute: they plan, implement, verify and open draft PRs. The `ship-ticket` skill holds the steps; this file holds the rules that apply around them.

## Coordinated ticket work

For coordinated projects this procedure supersedes ship-ticket steps 1–2 and direct pushes in ship-ticket and plan-feature. Only the CLI may update the shared `factory-sessions` branch. [Set up a session](../operating.md#running-several-at-once) with a private `FACTORY_SESSION` UUID and a public `FACTORY_AGENT_NAME`.

1. Run `./factory status --live`. Use `./factory claim effort-02` for a requested ticket or explicit map order. Otherwise run `./factory claim --next effort`. Stop if ownership is uncertain or origin is unavailable.
2. Enter the returned worktree. Read the ticket, Progress, checkpoint note and existing plan. Install dependencies per ship-ticket and continue from the recorded step. Start `./factory heartbeat --watch` in another terminal with the same session credential. Stop work on ownership errors.
3. Commit, then run `./factory checkpoint "done / next / blockers"` for each required push. Publish each slice before starting the next. Use explicit `--head <agent-branch>` for draft PRs. Each checkpoint must fast-forward. To fix a lower slice in review, switch to its branch and checkpoint there, then return to the newest slice before `pause`, `handoff` or `release`.
4. Stop the watcher before pausing for review or handing off. Keep the reservation through merge. Use takeover after handoff or after confirming that a stale owner stopped. Add `--abandoned` for a paused ticket only when the human tells you its session is lost.

## Agent sessions

You are in an **agent session** when the checkout is on an `agent/*` branch, or `FACTORY_AGENT=1` is set. The limits below bind agent sessions only. In any other session a human is driving, and may ask you to do these things.

At the start of an agent session, and after your context is compacted, read the ticket, its `## Progress`, and its `plan.md` if there is one. Resume from there.

## Limits

| Area | In an agent session |
| --- | --- |
| Branches | Commit and push only to your own `agent/*` branches. For uncoordinated rewrites use `--force-with-lease`. Publish coordinated work through the CLI. Only the CLI may create the initial claim commit on a detached HEAD before attaching the ticket branch. |
| Pull requests | Open drafts, based on `master` or on the `agent/*` slice below. Mark one ready only when `ship-ticket` step 10 says so. |
| Approval and merge | The human does both. |
| `scenarios/` | A holdout that grades your work: only its README is readable. |
| The factory | Read-only: `code-factory/`, `.github/`, `.ignore`, and the agent directories (`.agents/`, `.claude/`, `.codex/`, `.cursor/`, `.gemini/`). |
| Gates | Existing lint, format and test configs, git hooks, and a committed `success.sh` stay as they are. Fix the code until they pass. |
| `map.md` | The human updates it after merge, so parallel PRs do not conflict. |

Hooks enforce most of these. **When one blocks you,** follow the reason it gives. If the limit itself is what stops the ticket, hand back (see `ship-ticket`).

Before you finish, `npm run verify` must be green, once `package.json` has that script. Run it yourself: not every agent has the hook that checks.

Every bug found in review or after merge gets a regression test that fails without the fix.

## Ticket states

A ticket is `.scratch/<effort>/issues/<NN>-<slug>.md`.

| State | Means |
| --- | --- |
| Agent-ready | `Status: ready-for-agent`, every `Blocked by:` ticket is `resolved`, and `## Acceptance criteria` has checkable bullets |
| Claimed | The registry reserves the ticket. The first claim creates `agent/<effort>-<NN>` with `Status: claimed`. An unmanaged branch also reserves work. |
| Planned | `.scratch/<effort>/plans/<NN>/` has a committed `plan.md` and `success.sh` |
| Handed back | `Status: ready-for-human`, with the reason in `## Progress` |
| Resolved | `Status: resolved` on `master`. The last slice's PR carries the change, so it takes effect when the human merges |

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
<!-- the agent appends: done, next, blockers -->
```

## Skills and roles

`/name` means the skill called `name`, invoked your agent's way.

A **role** is a prompt in `code-factory/roles/`. Each run of a role needs a **fresh context**: it sees its own prompt and inputs, and nothing of this conversation or of another role's output.

- **With subagents:** start the one named after the role. If you can only start general ones, give one the text of `code-factory/roles/<role>.md` plus the inputs it lists.
- **Without:** open a new session on the same checkout for each run, with that same prompt. Your agent's non-interactive mode does this from a shell.

Run independent roles in parallel where your agent can.
