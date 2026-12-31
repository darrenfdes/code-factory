# Operating the factory

For the person running it: what is left to you, and how the enforcement works. Agents read [the factory rules](agents/factory.md) instead.

## Before agents start

- Turn on GitHub branch protection for `master`. The hooks are a seatbelt; this is the lock.
- Merge an effort's map and tickets to `master` before asking an agent to ship them: agents branch from `origin/master`.
- Change the factory from your own sessions, on a branch that is not `agent/*`.

## Running several at once

Run up to 3–5 worktree sessions, only on tickets the map marks as independent (no shared `Blocked by:` chain, no overlapping files). Coupled tickets go one at a time.

## Reviewing and merging

Every PR needs your approval; you are the only one who merges.

Merge a stack **bottom-up, and delete each branch as you merge it** (`gh pr merge <n> --delete-branch`, or turn on "Automatically delete head branches" in the repo settings). GitHub then retargets the next PR to `master`. If the branch stays, the next PR still targets it, and merging that PR lands in the old branch instead of `master`.

After merging, add the ticket's lines to Decisions-so-far in `map.md`, and add `Merged without edits: yes | no` to its metrics file.

## Closing the laptop

A closed lid stops local sessions, and nothing detects it for you. Tell the agent first: it commits, records its next step and pushes. Then move the session to your agent's cloud, or start a cloud session on the pushed branch.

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
