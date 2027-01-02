# Operating the factory

For the person running it: what is left to you, and how the enforcement works. Agents read [the factory rules](agents/factory.md) instead.

## Before agents start

- Turn on GitHub branch protection for `master`. The hooks are a seatbelt; this is the lock.
- Merge an effort's map and tickets to `master` before asking an agent to ship them: agents branch from `origin/master`.
- Change the factory from your own sessions, on a branch that is not `agent/*`.

## Running several at once

Use Node 22+, Git with atomic push support and one shared origin with a `master` branch. Install the same version of the factory in every participating checkout. The CLI runs from the repository root and uses only Node built-ins and Git. It needs permission to write the Git directory, create sibling worktrees and push agent branches and `factory-sessions`. Set `FACTORY_WORKTREE_ROOT` to an existing writable directory to place worktrees elsewhere.

### Start a session

In a persistent shell for each IDE, generate a private UUID **once**. Give each agent its own environment. Keep the UUID available for resume, including across terminal restarts. Never put it in a ticket, commit or chat. A different IDE sharing your worktree needs its own UUID.

```sh
export FACTORY_AGENT_NAME=Codex
export FACTORY_SESSION="$(node -p 'require("node:crypto").randomUUID()')"
./factory doctor
./factory doctor --coordination
./factory status
./factory claim --next demo
```

Replace `demo` with the directory name under `.scratch`. Omit the effort to scan all efforts alphabetically, then by number. For a map with custom ordering, read its Notes and use an exact claim such as `./factory claim demo-02`. A session can hold one active or paused ticket. Move into the printed worktree before editing. Each agent should run its own dependency install there.

Use `./factory status` for the local queue, dependencies, path overlaps, resource conflicts, worktrees and PR checks. Missing local objects leave ownership or master comparisons unknown. Run `./factory status --live` to fetch remote objects and read the owner, state and heartbeat age. Use `./factory status --json` for shared rows with heartbeat timestamps in milliseconds since the Unix epoch. A conflict names the reserving ticket. Compare its Paths and Resources with the affected ticket.

`./factory doctor` checks setup. `./factory doctor --coordination` checks origin, Git identity, registry, worktrees, stack drift and atomic push support with a dry run. Server permission for a real write can still differ. Add a trailing `--json` to coordination diagnostics or session commands for structured results. `./factory doctor --json` also runs coordination diagnostics. Errors go to stderr with a nonzero exit.

### Declare conflicts before merging tickets to master

Put `Status:` and the optional fields together, either above the ticket title or directly below it. A ticket with a bad field shows as `invalid` with the reason, and the others carry on. Use literal repo-relative paths (no wildcards, spaces or trailing slashes) and shared logical resource names.

```markdown
Status: ready-for-agent
Type: task
Blocked by: 01
Paths: src/booking, src/api/slots.ts
Resources: schema, contract:slots
```

A path reserves itself and its descendants. Resource names match exactly. Use consistent case and declare shared files even across efforts. Undeclared overlaps cannot be detected. Missing, cyclic or unresolved dependencies stay blocked. Keep reservations stable until merge. Existing unmanaged branches stay busy until reviewed and cleaned up by a human.

### Work and recover

| Command | Effect |
| --- | --- |
| `./factory heartbeat --watch` | Run in a second terminal with the same session environment in this worktree. Refresh every five minutes until interrupted. A failed refresh is retried after a minute, and lost ownership or a pause ends it. A single `heartbeat` refreshes once. |
| `./factory run -- npm test` | Run from the worktree root with its assigned `PORT`, `FACTORY_TEST_DB` and a private temp directory, deleted when the command ends. The child receives no session credential. |
| `./factory checkpoint "Tests green. Next add error cases."` | Publish committed changes and the note together. Commit ticket progress first. |
| `./factory pause "Next run review"` / `./factory resume` | Publish and keep the reservation indefinitely, then reactivate with the same credential. |
| `./factory handoff "Next fix the empty state"` | Publish and allow another session to take over while retaining the reservation. |
| `./factory takeover demo-02` | From a fresh clone with a new credential, continue at the latest published slice after a handoff or 30 minutes without a heartbeat on active work. |
| `./factory takeover demo-02 --abandoned` | Recover a paused ticket whose credential is lost. Needs 30 minutes without a heartbeat. Confirm first that nobody will resume it. |
| `./factory release "Work postponed"` | Publish and return a ticket to selection. Its next claimant continues the saved branch history. Avoid release with an open PR. |

The application or test harness must use the supplied port and provision its own isolated database with the supplied name. The CLI never creates or deletes databases. Port probes are advisory. If the OS denies probing, a warning indicates that only the registry reservation was checked.

For stacked PRs, checkpoint the first slice, then use `git switch -c agent/demo-02-p2` in that worktree. Checkpoint each successive slice before starting the next. To fix a lower slice in review, switch to its branch and checkpoint there, then return to the newest slice before `pause`, `handoff` or `release`. A slice that was merged (also squashed or rebased) may be deleted. Recovery uses the last published slice. If a head drifts, preserve local commits, compare the stack against origin and reconcile with a human before retrying.

Stop the watcher before changing sessions. A stale heartbeat never frees a ticket automatically. Check clock skew and contact the previous owner before takeover. The old credential cannot publish through the CLI after transfer. Paused sessions require the original credential to resume and hand off, unless you recover them with `--abandoned`. `claim --next` skips a released ticket it cannot start here. If the target branch already exists locally, preserve it and use a fresh clone. Commit and checkpoint before changing machines. Unpublished edits stay local.

### How the registry works

Each mutation compares the advertised registry tip with an explicit Git lease. A single atomic push publishes the new registry commit and any changed slice ref. Contention triggers bounded retries, including reselection for `--next`. A ticket marked `resolved` or `wontfix` on master frees its reservations. Pre-push hooks run when a slice is published (allowed up to 30 minutes), not on registry-only updates such as heartbeats or during diagnostics. Keep the registry branch separate from application history. Never merge, delete or rewrite it. The registry history contains owner labels, hostnames, session digests, notes and reservations. Keep sensitive data out of these fields.

Coordination is cooperative. Raw Git can bypass it. Limit remote write access to trusted users and protect master. A network failure after a push can leave the outcome uncertain. Check status and inspect the preserved worktree before retrying. Reconcile unexpected remote changes manually. The CLI refuses divergent history. While offline, stop coordinated work until origin can confirm ownership.

Run `node --test code-factory/test/coordination.test.mjs` to exercise the protocol using temporary local Git remotes.

## Reviewing and merging

Every PR needs your approval; you are the only one who merges.

Merge a stack **bottom-up, and delete each branch as you merge it** (`gh pr merge <n> --delete-branch`, or turn on "Automatically delete head branches" in the repo settings). GitHub then retargets the next PR to `master`. If the branch stays, the next PR still targets it, and merging that PR lands in the old branch instead of `master`.

After merging, add the ticket's lines to Decisions-so-far in `map.md`, and add `Merged without edits: yes | no` to its metrics file.

## Closing the laptop

Commit and publish a pause or handoff before closing the laptop. A sleeping watcher stops refreshing the reservation.

## Checks

- **`success.sh`:** one ticket's success metrics, run while implementing and by the spec reviewers.
- **`npm run verify`:** typecheck, lint and unit tests, on every PR and before an agent may finish. Keep it under 10 seconds. You create it when you scaffold the application.
- **Scenarios:** end-to-end workflows you grade separately. See `scenarios/README.md`.

## Metrics

Each ticket leaves a file in `.scratch/code-factory/metrics/`. Roll them up weekly: the merge-without-edits rate and CI rounds show where the factory needs work. A repeated failure gets a rule in `AGENTS.md` or a check in `verify`, not just a fix.

## How enforcement works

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

That last rule covers file tools, and shell writes whose target is `code-factory/`, `.github/`, `.ignore`, an agent's config directory, an existing lint/format/test config, or a committed `success.sh`. Shell writes are redirect targets, and the files named by `sed -i`, `cp` (its destination), `mv`, `rm`, `tee`, `git checkout --` and similar. Creating a new config is allowed. `AGENTS.md` and `docs/agents/` are not blocked: they only affect later sessions, every edit reaches you in a PR, and the scope reviewer flags them. The guard fails closed for agents if `jq` is missing or the tool call cannot be read, and a tool it does not know counts as one that writes.

`code-factory/hooks/verify-on-stop.sh`, run when the agent stops, is the `verify` gate and does not need `jq`. `code-factory/hooks/session-context.sh`, run at session start (and after compaction, where the agent reports it), hands an agent session its ticket, `## Progress`, slice and plan, so new, cloud and compacted sessions resume where the last stopped. All three share `code-factory/hooks/factory-lib.sh`. Tests: `code-factory/hooks/test/run.sh` and `code-factory/hooks/test/agents.sh`.

How each agent runs these hooks, and what covers an agent that has none, is in [agent-setup.md](agent-setup.md).

The guard lexes each command (`shell_lex` in `factory-lib.sh`) and judges each simple command by its own words.
- **Data is not a command.** Text in a quoted argument (a commit message, a PR title or body) doesn't count, and nor does a heredoc that is only data (notes, a file's contents).
- **Code that runs still counts:** `$(...)`, backticks, `bash -c '…'`, `eval`, `ssh`/`watch` command strings, a heredoc or pipe fed to a shell, and a heredoc written to a file the same command then runs.
- **Interpreter code is matched as plain text,** including its strings: `python3 -c`, `node -e`, `perl -pe`, a heredoc fed to `python3`, and a script run with a `#!` line for one. A script's own arguments are data.

It is still a seatbelt, not a lock: it reads commands, not what they do. GitHub branch protection on `master` is the lock: turn it on.

## Changing the base branch

`master` is defined in `code-factory/hooks/factory-lib.sh` (`BASE_BRANCH`) for the hooks. It is also written out in the CI triggers, the skills, the reviewer roles, the docs and the hook tests. Find them all, change them together, then run `code-factory/sync.sh`:

```bash
grep -rn master code-factory .agents .github docs
```
