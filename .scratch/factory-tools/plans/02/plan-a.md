# Plan: Show the read-only factory status queue

Ticket: `.scratch/factory-tools/issues/02-status.md`  
Lens: minimal

## Goal

Help operators identify available parallel work and understand blockers without changing repository state.

## Approach

Dispatch `status` before Doctor in `factory`. In `code-factory/status.cjs`, read local ticket headers and acceptance checkboxes. Match effort-qualified dependencies, live `git ls-remote` claims including slices, `git worktree list --porcelain`, and `gh pr list` checks by branch and head SHA. Bound subprocesses. Label unavailable, mismatched or stale evidence unknown. Preserve resolved and human states. Require resolved dependencies for readiness.

Follow coordination CLI comma-separated `Paths` conventions without invoking its fetching snapshot. Compare equal and ancestor paths across ready and active tickets. Withhold recommendations on conflicts, missing scope or uncertain ownership.

## Design decisions

Use sorted plain-text rows with reasons and warnings before recommendations. Avoid color-only distinctions and wide tables for terminal readability.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|`maintenance/factory-status`|`origin/maintenance/factory-tools`|Queue and documentation|M1–M4|

## Steps

### Slice 1

1. **[seam]** Drive `./factory status` from `code-factory/test/status.test.cjs` using temporary Git origins, worktrees and argument-checking gh stubs. Assert states, missing dependencies, stale checks, nested versus sibling paths and unchanged ticket bytes, refs, worktrees and PRs.
2. Implement dispatch and queue. Document limitations in README.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
|M1|Fixtures|`node --test code-factory/test/status.test.cjs`|exit 0|`fail:status.test.cjs`|Misclassification and writes|
|M2|Offline|`d=$(mktemp -d) && cp -R factory code-factory "$d" && cd "$d" && git init -q && ./factory status >out && grep -i unknown out`|exit 0|`fail:Usage`|False certainty|
|M3|Usage|`grep -F './factory status' README.md || echo missing >&2 && grep -F './factory status' README.md`|exit 0|`fail:missing`|Undocumented command|
|M4|Suites|`bash code-factory/test/doctor.sh && code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && .agents/skills/plan-feature/test/run.sh`|exit 0|`pass`|Regressions|

## Boundaries (must not)

| ID | Must not | Command |
|---|---|---|
|B1|Weaken tests|`.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"`|
|B2|Expand scope|`.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" factory code-factory/status.cjs code-factory/test/status.test.cjs README.md '.scratch/factory-tools/*'`|
|B3|Alter Doctor or coordination|`.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/doctor.cjs code-factory/factory`|

## Acceptance criteria → metrics

| Acceptance criterion | Metrics |
|---|---|
|Queue and dependencies|M1|
|Source reconciliation|M1,M2|
|Parallel warnings|M1|
|Offline immutability|M1|
|Documentation and suites|M3,M4|

## Risks and unknowns

Local tickets may lag origin. Disclose divergence.

## Out of scope

Fetching, claiming, modifying coordination or replay.
