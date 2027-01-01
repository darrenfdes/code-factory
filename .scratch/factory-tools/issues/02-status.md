Status: claimed
Type: task
Blocked by: 01

# Show the read-only factory status queue

Help operators choose parallel work from one view. Reconcile with any coordination CLI already installed.

## Acceptance criteria
- [ ] ./factory status lists ready, blocked, claimed, waiting for human and resolved tickets with dependency reasons.
- [ ] Reconcile remote branch claims, local worktrees and PR checks. Report stale or unavailable sources as unknown.
- [ ] Flag overlapping declared paths and unknown scope before suggesting parallel work.
- [ ] Offline Git fixtures and stubbed PR checks demonstrate these states and prove no ticket, ref, worktree or PR mutations.
- [ ] Document usage and run existing factory suites.

## Progress
- Claimed on maintenance/factory-status. User approved stacking on Doctor PR #2 with local verification.
