# Code Factory

A setup for [Claude Code](https://claude.com/claude-code) that turns tickets into pull requests. Humans steer (specs, review, merge); agents execute (plan, implement, verify, open draft PRs).

The full rules are in [docs/agents/factory.md](docs/agents/factory.md).

## How it works

1. Write a ticket with acceptance criteria in `.scratch/<effort>/issues/`.
2. Run `/ship-ticket <ticket>`. The agent claims it with an `agent/*` branch.
3. Two independent plans are converged, attacked by a critic and fixed. Success metrics are written as commands that fail before the code exists.
4. The agent implements until the metrics pass, opens a draft PR and has it reviewed against the ticket.
5. You review and merge. Agents never approve or merge.

## What is in here

| Path | What it is |
| --- | --- |
| `.claude/skills/` | `/plan-feature` and `/ship-ticket` |
| `.claude/agents/` | Planner, critic, fixer and reviewer subagents |
| `.claude/hooks/` | Guard, stop-time verification and session context, with tests |
| `.github/` | PR template and CI |
| `docs/agents/` | The factory rules and the issue tracker conventions |
| `scenarios/` | Holdout cases that agents cannot read |

## Requirements

- Claude Code, `git`, `bash`, `jq` and the GitHub CLI (`gh`).
- The `/tdd` and `/code-review` skills from [mattpocock/skills](https://github.com/mattpocock/skills).
- Node and npm for the verification gate: it runs `npm run verify` and does nothing until your `package.json` has that script. For another stack, change `.claude/hooks/verify-on-stop.sh`, `.claude/settings.json` and `.github/workflows/verify.yml`.

## Install

Copy these into your repository, merging with any files you already have: `.claude/`, `.github/`, `.ignore`, `docs/`, `scenarios/`, `.scratch/`, `AGENTS.md`, `CLAUDE.md` and `CONTEXT.md`. Then:

1. Fill in `CONTEXT.md`.
2. The base branch is `master`. To use another, see "Changing the base branch" in the factory rules.
3. Turn on GitHub branch protection for the base branch. The hooks are a seatbelt, not a lock.
4. Run the tests:

```bash
.claude/hooks/test/run.sh
```

```bash
.claude/skills/plan-feature/test/run.sh
```

## Credits

The issue tracker and triage label conventions follow [mattpocock/skills](https://github.com/mattpocock/skills) (MIT).

## License

[MIT](LICENSE)
