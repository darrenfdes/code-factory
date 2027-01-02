# Plan: Integrate multi-agent coordination into the factory CLI

Ticket: `.scratch/coordination/issues/02-integrate.md`  
Lens: minimal

## Goal

Coordinate IDE sessions through one executable while preserving Doctor, Status and Replay.

## Approach

Port 01’s leased atomic registry implementation into `code-factory/coordination.cjs`. Dispatch from `factory`, retaining existing default routes. Extend `status.cjs` using locally available advertised objects. Route `status --json` to 01’s cross-clone snapshot and `doctor --coordination` to its dry-run checks.

## Design decisions

Append owner, age and resource overlaps to existing rows so queue labels remain scannable. Keep unknown states explicit. Separate JSON avoids changing human output.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|`maintenance/factory-coordination`|`master`|Integration|M1–M4|

## Steps

### Slice 1

1. **[seam]** Port all ten tests through installed `./factory` in disposable clones. Add `installed` covering watch startup, Status conflicts and uncertainty, Doctor diagnostics, drift and unchanged origin refs.
2. Integrate routes and registry. Preserve ownership, stack ancestry and isolation.
3. Adapt 01’s setup, workflow, recovery and limitations documentation. Run full Replay additionally with cached Docker image when available.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
|M1|Integration|`tap=$(node --test --test-reporter=tap code-factory/test/coordination.test.mjs) && grep -Fx '# pass 11' <<<"$tap" && grep -E '^ok [0-9]+ - installed$' <<<"$tap"`|0|`fail:coordination.test.mjs`|Skipped cases|
|M2|Help|`./factory --help && test ! -e code-factory/factory`|0|`fail:Usage`|Duplicate CLI|
|M3|Documentation|`grep -F './factory doctor --coordination' docs/operating.md && grep factory-sessions docs/agents/factory.md \|\| { echo missing; exit 1; }`|0|`fail:missing`|Stale instructions|
|M4|Regression|`bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs && REPLAY_TEST_IMAGE=alpine:3.21 node --test --test-name-pattern='summary counts\|entire manifest' code-factory/test/replay.test.cjs && code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && .agents/skills/plan-feature/test/run.sh`|0|`pass`|Broken guards|

## Boundaries (must not)

| ID | Must not | Command |
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory code-factory/{coordination,status}.cjs code-factory/test/coordination.test.mjs README.md docs/{operating,agents/factory}.md '.scratch/coordination/*'`|
|B3|Alter Replay|`"$B" unchanged "$BASE" code-factory/replay.cjs`|

## Acceptance criteria → metrics

|Criterion|Metrics|
|---|---|
|CLI, Status, Doctor|M1,M2,M4|
|Ten cases and installation|M1|
|Documentation and regressions|M3,M4|

## Risks and unknowns

Missing objects limit plain Status. Docker availability limits full Replay.

## Out of scope

Dashboard, merge automation, guard changes.
