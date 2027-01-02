# Plan: Integrate multi-agent coordination into the factory CLI

Ticket: `.scratch/coordination/issues/02-integrate.md`

## Goal

Coordinate IDE sessions through one installed `./factory` while preserving the queue, setup checks and Replay.

## Approach

Route commands through the root shell dispatcher to ticket 01’s private `coordination.cjs`. Preserve atomic leases, contention retries and ownership checks. Keep plain Status local-object-only. Use `status --json` for refreshed origin snapshots and `doctor --coordination` for explicit diagnostics. Provide a human-readable live mode via `status --live`. Plain Status retains unknown ownership for missing objects. Share registry parsing and path/resource semantics. Preserve the existing installed fixture interfaces including JSON without disclosing credentials.

## Design decisions

Append owner, heartbeat age, state and resource overlaps to existing rows so blockers remain scannable. Retain explicit unknowns over optimistic labels.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|maintenance/factory-coordination|master|Integrated CLI|M1–M4|

## Steps

### Slice 1

1. **[seam]** Port all ten cases through `./factory`. Commit installed files into fixtures. Add installed, queue, watch and diagnostics cases.
2. **[seam]** Compare bare-origin refs before and after Doctor. Exercise disabled atomic support, invalid identity, malformed registry, drift and offline refusal. Verify watcher’s first heartbeat then terminate.
3. Run all external hook, planning and full Docker Replay suites separately to stay within the metric budget.
4. Integrate dispatcher, protocol and queue. Adapt 01’s workflow, setup, recovery and limitations documentation.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
|M1|Protocol|`tap=$(node --test --test-reporter=tap code-factory/test/coordination.test.mjs) && for t in race ownership recovery isolation offline installed queue watch diagnostics; do grep -Eq "^ok [0-9]+ - $t$" <<<"$tap" \|\| exit 1; done && grep -Eq '^# pass (1[4-9]\|[2-9][0-9]+)$' <<<"$tap"`|0|`fail:coordination.test.mjs`|Skipped cases|
|M2|Entry|`./factory --help && test ! -e code-factory/factory`|0|`fail:Usage`|Duplicate CLI|
|M3|Regression|`bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs`|0|`pass`|Broken CLI|
|M4|Instructions|`grep -F './factory doctor --coordination' docs/operating.md && grep -F 'supersedes ship-ticket' docs/agents/factory.md \|\| { echo missing; exit 1; }`|0|`fail:missing`|Obsolete workflow|

## Boundaries (must not)

| ID | Must not | Command |
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory code-factory/{coordination,status,registry}.cjs code-factory/test/coordination.test.mjs README.md docs/{operating,agents/factory}.md ".scratch/coordination/*" ".scratch/code-factory/metrics/coordination-02.md"`|
|B3|Alter guards|`"$B" unchanged "$BASE" .agents code-factory/hooks code-factory/git-hooks code-factory/replay.cjs`|

## Acceptance criteria → metrics

| Criterion | Metrics |
|---|---|
|CLI and Replay|M1–M3|
|Queue and JSON|M1,M3|
|Doctor|M1,M3|
|Ten cases and installation|M1|
|Documentation and regressions|M3,M4|

## Risks and unknowns

Dry runs cannot establish write permission. Full Replay requires cached Docker infrastructure.

## Out of scope

Services, dashboards and merge automation.

## Convergence notes

|Decision|From|Why|
|---|---|---|
|Root dispatch and default local modes|both|Preserve existing commands|
|Named integration cases|both|Protect concurrent behavior|
|Live text and shared registry|new|Make cross-clone ownership visible and align modes|
|Separate regression runs|new|Respect the metric time budget|
