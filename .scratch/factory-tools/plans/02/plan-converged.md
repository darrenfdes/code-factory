# Plan: Show the read-only factory status queue

Ticket: `.scratch/factory-tools/issues/02-status.md`

## Goal

Show operators which tickets can proceed together and where evidence is incomplete.

## Approach

Dispatch `status` from `factory` into `code-factory/status.cjs`. Separate bounded read-only probes from classification. Parse local issue headers and checkable criteria by effort. Preserve resolved and human states, identify origin claims including stacked branches, explain missing or unresolved dependencies, and distinguish local worktrees from ownership.

Use `git ls-remote`, porcelain worktrees and `gh pr list` with head OIDs and check rollups. Mark mismatches, incomplete results and failed probes unknown. Read advertised coordination claims locally when available. Check local tickets against advertised master via local objects. Show unknown freshness on divergence. Never fetch or invoke the mutating coordination snapshot.

## Design decisions

Sort plain rows by ticket ID for stable scanning. Show evidence and warnings before suggestions. Avoid color-only signals. Require known, disjoint comma-separated `Paths` across proposed and active work using component boundaries. Flag every pairwise overlap and missing scope among ready and active rows. Leave parallel selection to the operator.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|maintenance/factory-status|origin/maintenance/factory-tools|Queue|M1–M4|

## Steps

### Slice 1

1. **[seam]** Drive `./factory status` through `code-factory/test/status.test.cjs` with bare origin, linked worktrees and strict gh stubs. Assert states, stale heads, failures, nested paths, sibling prefixes and missing scope. Compare tickets, refs and worktrees before/after. Reject write commands.
2. Implement probes, classification and rendering. Document limitations and usage.

## Success metrics

|ID|Measures|Command|Pass when|Expected before implementation|Guards against|
|---|---|---|---|---|---|
|M1|Fixtures|`node --test code-factory/test/status.test.cjs`|0|`fail:status.test.cjs`|Misclassification, writes|
|M2|Usage|`grep -F "./factory status" README.md || { echo undocumented; exit 1; }`|0|`fail:undocumented`|Omission|
|M3|Regression|`bash code-factory/test/doctor.sh && code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && env -u FACTORY_BASELINE .agents/skills/plan-feature/test/run.sh`|0|`pass`|Breakage|
|M4|Offline|`set -e; d=$(mktemp -d); trap "rm -rf \"$d\"" EXIT; cp -R factory code-factory "$d"; cd "$d"; git init -q; mkdir -p .scratch/x/issues; printf "Status: ready-for-agent\n# X\n## Acceptance criteria\n- [ ] X\n" >.scratch/x/issues/01-x.md; printf "#!/bin/sh\nexit 1\n" >gh; chmod +x gh; PATH="$PWD:$PATH" ./factory status >out; grep -i "x-01.*unknown" out`|0|`fail:Usage`|False certainty|

## Boundaries (must not)

Export `BASE=origin/maintenance/factory-tools` and `B=.agents/skills/plan-feature/boundaries.sh`.

|ID|Must not|Command|
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory README.md code-factory/status.cjs code-factory/test/status.test.cjs ".scratch/factory-tools/issues/02-status.md" ".scratch/factory-tools/plans/02/*" ".scratch/code-factory/metrics/factory-tools-02.md"`|
|B3|Alter Doctor|`"$B" unchanged "$BASE" code-factory/doctor.cjs code-factory/test/doctor.sh code-factory/factory`|

## Acceptance criteria → metrics

|Acceptance criterion|Metrics|
|---|---|
|States and dependencies|M1|
|Reconciliation|M1,M4|
|Scope warnings|M1,M4|
|Read-only fixtures|M1|
|Documentation and suites|M2,M3|

## Risks and unknowns

Registry objects may be absent locally. Surface unknown ownership.

## Out of scope

Claiming, refreshing refs, changing coordination.

## Convergence notes

|Decision|From|Why|
|---|---|---|
|Local rows, live refs, strict gh fixtures|both|Shows stale evidence|
|Coordination registry|B|Accounts for released and paused reservations|
|Scope warnings without recommendations|new|Preserves operator control|
|Offline smoke and regression|B|Exercises real CLI independently|
