# Agent instructions

Work a ticket with the `ship-ticket` skill. Implement a feature only from a final plan, made with the `plan-feature` skill.

When tasks or tickets run in parallel, give each its own git worktree. If the factory's claim command made one, use that.

Delete a ticket's worktree once the ticket is done, meaning all its PRs are merged (or, with no PR, its work has landed). The merge usually happens after your session ends, so also check `git worktree list` when you start a ticket and remove any whose PRs have merged. Run `git worktree remove <path>` from another checkout, never with `--force`. If it refuses, or a session is still using the worktree, leave it and tell the user. Keep the branch.

When you design something people look at (a screen, layout, component, document or visual), explain each design decision: what you chose, why, and what you rejected.

Read these when they apply:

- `docs/agents/factory.md`: before any ticket, branch or pull request work, and when a factory hook blocks you.
- `docs/agents/domain.md`: before exploring the code, or naming anything in a ticket, test or review.
- `docs/agents/issue-tracker.md`: before creating, finding or changing a ticket, spec or map.
- `docs/agents/triage-labels.md`: before setting a ticket's triage `Status:`.
