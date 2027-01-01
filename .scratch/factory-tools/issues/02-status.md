Status: resolved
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
- Implemented and tested the queue through ./factory status. All local checks passed. Next open the stacked PR and review.

```
PASS  M1  Fixtures
PASS  M2  Usage
PASS  M3  Regression
PASS  M4  Independent offline queue
PASS  B1  Weaken tests
PASS  B2  Expand scope
PASS  B3  Alter Doctor or coordination CLI
```
- Opened draft PR #3 on Doctor #2 and recorded metrics. Next run independent reviews.
- Review round 1 added registry-only conflicts, prerequisite freshness, stricter worktree and check parsing, portable read-only stubs and probe diagnostics. Five CLI tests passed. Next repeat the independent reviews.
- Review round 2 included remote-only branch claims, rejected malformed PR heads and differentiated probe errors. Seven CLI tests passed. Next confirm the final reviews.
- Continued at user direction beyond the two review rounds. Bound GitHub checks to origin and labeled probe failures by source and ticket. Eight tests and the smoke fixture passed.
- Correctness, both spec reviews, scope and silent failure reviews passed. All four metrics and three boundaries passed. The approved maintenance stack uses local verification.
- Next: confirm final checks, then gh pr ready
