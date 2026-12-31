# Using the factory with your agent

The factory is one neutral core. Each agent gets thin wiring that points at it.

| Part | Source of truth | Claude Code | Codex | Cursor | Gemini CLI |
| --- | --- | --- | --- | --- | --- |
| Instructions | `AGENTS.md` | `CLAUDE.md` imports it | read directly | read directly | `.gemini/settings.json` names it |
| Skills | `.agents/skills/` | links in `.claude/skills/` | read directly | read directly | read directly |
| Roles | `code-factory/roles/` | `.claude/agents/` | `.codex/agents/` | `.cursor/agents/` | `.gemini/agents/` |
| Hooks | `code-factory/hooks/` | `.claude/settings.json` | `.codex/hooks.json` | `.cursor/hooks.json` | `.gemini/settings.json` |

Role copies are generated. Edit `code-factory/roles/`, then run `code-factory/sync.sh`. CI fails if a copy is stale.

## What each agent needs from you

- **Claude Code:** accept the folder trust prompt.
- **Codex:** trust the project, then open `/hooks` and trust the three factory hooks. **Codex skips them until you do,** and again after they change. Its hooks do not cover every tool path.
- **Cursor:** trust the workspace. Its cloud agents do not run the session-start hook, so tell them to read the ticket's `## Progress` first.
- **Gemini CLI:** trust the folder. It does not run the session-start hook after compressing its context, so re-read the plan and `## Progress` then.

## Any other agent

An agent that reads `AGENTS.md` can follow the factory. Point it at `.agents/skills/<name>/SKILL.md` if it does not find skills by itself.

If it has before-tool hooks, connect them to `code-factory/hooks/guard.sh`. The contract: the tool call as JSON on stdin (`tool_name`, `tool_input`, `cwd`), exit 0 to allow, exit 2 to block with the reason on stderr. `verify-on-stop.sh` uses the same contract, and `session-context.sh` prints text to add to the session. For an agent that expects a JSON answer, add it to `code-factory/hooks/adapt.sh`.

If it has no hooks, use the git hooks below, and run `npm run verify` before finishing.

## Git hooks: cover for every agent

Git runs these whichever agent, or none, made the commit:

```bash
git config core.hooksPath code-factory/git-hooks
```

On an `agent/*` branch they refuse a commit that changes the factory or its gates, and a push to the base branch. This setting replaces the hooks in `.git/hooks`, and tools such as Husky set it too, so if you already use git hooks, call these two from yours.

They see only commits and pushes. They cannot stop a merge or an approval made with `gh`, or a read of `scenarios/`, and `--no-verify` skips them. GitHub branch protection is the only lock that holds for every agent.

## Running a role

A role needs a fresh context: it must not see this conversation or another role's output, except what its prompt gives it.

1. **Your agent has subagents:** start the one with the role's name. If it does not offer named ones, start a general one with the text of `code-factory/roles/<role>.md` as its prompt, plus the inputs that file asks for.
2. **It has none:** open a new session on the same checkout for each role, and give it the same prompt. From a shell, use your agent's non-interactive mode.

You can run roles on a different agent or model than the one implementing. For the reviewers and the critic that makes the second opinion more independent.
