# Code Factory

A setup that lets coding agents turn tickets into pull requests. Humans steer (specs, review, merge); agents execute (plan, implement, verify, open draft PRs).

It is wired for Claude Code, Codex, Cursor and Gemini CLI, and any agent that reads `AGENTS.md` can follow it. Agents follow [docs/agents/factory.md](docs/agents/factory.md); you follow [docs/operating.md](docs/operating.md).

## How it works

1. Write a ticket with acceptance criteria in `.scratch/<effort>/issues/`.
2. Ask your agent to run the `ship-ticket` skill on it. The agent [reserves a ticket](docs/operating.md#running-several-at-once) with `./factory claim` and works in its own checkout.
3. Two independent plans are converged, attacked by a critic and fixed. Success metrics are written as commands that fail before the code exists.
4. The agent implements until the metrics pass, opens a draft PR and has it reviewed against the ticket.
5. You review and merge. Agents never approve or merge.

## What is in here

| Path | What it is |
| --- | --- |
| `AGENTS.md` | Where every agent starts |
| `.agents/skills/` | The `plan-feature` and `ship-ticket` skills |
| `factory` | Setup, queue, coordination and Replay. Run `./factory help` for commands. |
| `code-factory/roles/` | Planner, critic, fixer and reviewer prompts |
| `code-factory/hooks/` | Guard, stop-time verification and session context, with tests |
| `code-factory/git-hooks/` | Optional git hooks that work with any agent |
| `.claude/`, `.codex/`, `.cursor/`, `.gemini/` | Thin wiring for each agent |
| `.github/` | PR template and CI |
| `docs/agents/` | What agents read: the rules and the issue tracker conventions |
| `docs/` | What you read: [setting up your agent](docs/agent-setup.md) and [operating the factory](docs/operating.md) |
| `scenarios/` | Holdout cases that agents cannot read |

## Agent support

| Agent | Guard | Verify on stop | Session context | Status |
| --- | --- | --- | --- | --- |
| Claude Code | yes | yes | yes | hook wiring tested with simulated calls |
| Codex | yes, once you trust the hooks | yes | yes | tested live with Codex CLI 0.160 |
| Cursor | yes | yes | yes, not in cloud agents | tested with simulated calls in its documented format, not live |
| Gemini CLI | yes | yes | yes, not after compression | tested with simulated calls in its documented format, not live |
| Others | git hooks | run it yourself | read the ticket | instructions only |

See [docs/agent-setup.md](docs/agent-setup.md) for setup and limits.

## Requirements

- A coding agent, `git`, `bash`, `jq` and the GitHub CLI (`gh`).
- The `tdd` and `code-review` skills from [mattpocock/skills](https://github.com/mattpocock/skills), installed for your agent.
- Node 22+ for coordination and npm for the verification gate: it runs `npm run verify` and does nothing until your `package.json` has that script. For another stack, change `code-factory/hooks/verify-on-stop.sh`, `.claude/settings.json` and `.github/workflows/verify.yml`.

## Install

Copy these into your repository, merging with any files you already have: `factory` (keep it executable), `code-factory/`, `.agents/`, `.github/`, `.ignore`, `docs/`, `scenarios/`, `.scratch/`, `AGENTS.md`, `CONTEXT.md`, and the directory of each agent you use (`.claude/` with `CLAUDE.md`, `.codex/`, `.cursor/`, `.gemini/`). Copy `.claude/skills/` with its symbolic links kept (`cp -R` does).

`sync.sh` writes role copies for all four agents. If you use fewer, remove the others from its two `for agent in` lists.

Then:

1. Fill in `CONTEXT.md`.
2. Do what your agent needs, from [docs/agent-setup.md](docs/agent-setup.md).
3. The base branch is `master`. To use another, see "Changing the base branch" in [docs/operating.md](docs/operating.md).
4. Turn on GitHub branch protection for the base branch. The hooks are a seatbelt, not a lock.
5. Run the tests:

```bash
code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && .agents/skills/plan-feature/test/run.sh && node --test code-factory/test/coordination.test.mjs
```

## Check your setup

Run this from the repository root in a project you trust. The check runs `npm run verify` once when configured, even if another check fails. That script runs with your permissions and can change files.

```sh
./factory doctor
```

The command checks required tools and looks for the configured base branch locally or in the local origin-tracking refs. It never fetches, so those refs can be stale. It checks the three shipped hook registrations and executable scripts for each installed agent. Omit directories for unused agents. A present directory needs its configuration file.

Exit 1 means a required check failed. Follow the fixes on the `FAIL` lines, including setting a nonblank `scripts.verify` in the root `package.json`. Exit 0 can include skipped agents and manual reminders. Confirm trust in each installed agent using [agent setup](docs/agent-setup.md). In Codex, trust the project and approve all three hooks in `/hooks` after installation and whenever they change.

## Choosing parallel work

Use `./factory status --live` for refreshed ownership or `./factory status --json` for shared ticket data. Both fetch objects from origin.

Run `./factory status` from the repository root. Each row starts with the local ticket ID and state. A ready ticket needs an unchecked acceptance criterion and resolved dependencies in its effort. Missing and unresolved blockers follow the state. A locally resolved prerequisite that differs from master or cannot be verified blocks dependent tickets pending confirmation. Resolved and waiting-for-human tickets keep their labels even when a branch survives.

Declare scope in the ticket header with `Paths: src/lib, docs/agents`. Use repository-relative paths without trailing slashes or globs. The queue flags equal or nested paths across ready and busy tickets, including reservation paths. Missing or invalid declarations show `scope unknown`. Check those scopes manually before choosing parallel work.

Status reads live origin heads and compares local ticket content with the advertised master. It uses local Git objects only. Missing objects and changed tickets show `master unknown`. An agent branch or stacked slice claims work unless a version 1 factory-sessions record overrides it. Released records clear ownership. Active, paused and handoff records reserve work even when heads disagree or an active heartbeat is at least 30 minutes old. Those cases show `freshness unknown`. An unreadable advertised registry makes ownership unknown.

Linked worktrees show local activity. Status selects the repository from the HTTPS or Git SSH URL of origin, overriding GitHub CLI defaults. Local paths and unsupported remotes leave PR checks unknown. Diagnostics on stderr identify failed probes and affected ticket IDs without printing credentials or raw errors. Open PR checks require matching origin heads and complete check data. A full page of 100 PRs leaves checks unknown. Failed or incomplete probes also show unknown. Status runs read-only Git and GitHub queries, skips lazy fetching and leaves parallel selection to you.

## Comparing workflows on merged tickets

Choose 10–20 merged tickets when available. Sample the kinds of changes and difficulty levels your team actually handles. Recover each original brief from the ticket history and pin the full commit ID from immediately before work began. For a merge commit, check that its first parent actually represents that starting point. Keep independent shell graders outside the repository. Inspect each historical tree and image for later answers, credentials, equivalent grader copies and holdouts before running.

Run from the repository root with a local Docker daemon and a trusted, already cached image containing `/bin/sh` and your tools. This offline example uses a stub that saves the brief. Replace the image and revision with local values and save the JSON as `../sample.json`.

```json
{
  "model": "stub",
  "workflow": "offline",
  "image": "alpine:3.21",
  "argv": ["/bin/sh", "-c", "cat > submission"],
  "timeoutMs": 5000,
  "tickets": [{
    "id": "sample",
    "revision": "0123456789abcdef0123456789abcdef01234567",
    "brief": "hello",
    "grader": "grade.sh",
    "humanEdits": 0,
    "ciRounds": 0,
    "cost": 0
  }]
}
```

```sh
echo 'test "$(cat submission)" = hello' > ../grade.sh
./factory replay ../sample.json
```

Use unique IDs. Grader paths resolve relative to the manifest. Replay exports regular Git blobs with executable bits into a fresh directory per ticket. It skips `.git`, `.scratch`, `scenarios`, symlinks and submodules. Choose projects that build with those omissions. The agent receives the exact brief on stdin in writable `/work`. After agent removal, a separate offline container runs `/bin/sh /grader.sh` with the candidate and script mounted read-only. Exit 0 passes and 1 fails. Other grader exits and agent failures count as errors. Each phase gets its own deadline.

Replay disables image pulls and defaults to offline execution. Use `./factory replay ../sample.json --live` only for intentional networked or paid runs. It enables agent networking and leaves grading offline. Supply a trusted image designed for that workflow. Replay passes no host environment variables to the container. To compare workflows, rerun with identical tickets, graders and deadlines, changing the workflow label and agent configuration together.

Stdout contains ordered JSON `attempts` followed by `summary`. Each attempt reports the ID, revision, model, workflow, outcome, elapsed milliseconds including export and cleanup, and any supplied measurements. Errors and timeouts include a phase and diagnostic. Record optional human edit counts, CI rounds and USD cost from observation, CI history and billing for that workflow. Missing measurements and dependent totals appear as `null`. The summary counts attempts and passes, divides passes by attempts for `acceptanceRate`, and totals edits, CI rounds, time and cost. `costPerPass` includes costs of unsuccessful attempts and is `null` with zero passes or incomplete costs.

Failed grades and timeouts exit 0. Manifest and infrastructure errors exit nonzero. Check stderr for input diagnostics and the JSON for attempt errors. Run the offline tests with `REPLAY_TEST_IMAGE=alpine:3.21 node --test code-factory/test/replay.test.cjs` using a cached shell image.

## Credits

The issue tracker and triage label conventions follow [mattpocock/skills](https://github.com/mattpocock/skills) (MIT).

## License

[MIT](LICENSE)
