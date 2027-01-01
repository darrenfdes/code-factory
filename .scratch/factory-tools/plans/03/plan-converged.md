# Plan: Benchmark agents on merged tickets

Ticket: `.scratch/factory-tools/issues/03-replay.md`

## Goal

Compare workflows on identical pre-change revisions with independent grading and explicit missing measurements.

## Approach

Dispatch `./factory replay MANIFEST` to Node. Validate all JSON entries before execution, including unique IDs, full local commit hashes, briefs, external graders, model, workflow, argv and timeout. Require `--live` for network access and paid execution.

Exclude .git, .scratch and scenarios. Reject symlinks and submodules. Export each pinned Git tree into a fresh temporary directory. Run cached images with `--pull=never`, isolated mounts, no inherited credentials and offline networking by default. Supply only the brief and workspace. Remove the named agent container before mounting the external grader read-only in a separate container. Bound both phases and clean up in `finally`.

## Design decisions

JSON preserves per-attempt evidence and numeric zero. Use null for unavailable totals, incomplete costs and undefined ratios. Divide all attempt costs by passes.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|`maintenance/factory-replay`|`origin/maintenance/factory-status`|Replay|M1–M4|

## Steps

### Slice 1
1. **[seam]** Test CLI twice against synthetic Git history, cached `REPLAY_TEST_IMAGE`, stub agent and independent pass/fail graders. Probe answer, grader and prior-attempt leakage, invalid pins, timeouts and cleanup.
2. **[seam]** Implement runner and `summarize`, checking metadata, outcomes, edits, CI rounds, elapsed time and cost.
Use manifest per-ticket optional nonnegative humanEdits, ciRounds and cost in USD, integer counts, sum only complete metrics. Record actual elapsed milliseconds. Distinguish infrastructure errors from failed grades. Run existing suites separately.
3. Document schema, trust assumptions, live opt-in and selecting 10–20 merged tickets.

## Success metrics

|ID|Measures|Command|Pass when|Expected before implementation|Guards against|
|---|---|---|---|---|---|
|M1|Offline replay|`node --test code-factory/test/replay.test.cjs`|0|`fail:replay.test.cjs`|Leakage|
|M2|Zero passes|`node -e 'const s=require("./code-factory/replay.cjs").summarize([{outcome:"fail",cost:7}]);require("node:assert/strict").equal(s.costPerPass,null)'`|0|`fail:MODULE_NOT_FOUND`|Invalid ratios|
|M3|Selection|`grep -E "10–20" README.md || echo missing-selection >&2 && grep -q "10–20" README.md`|0|`fail:missing-selection`|Missing guidance|

|M4|Malformed input|`out=$(./factory replay /dev/null 2>&1); test $? -ne 0 && grep -i manifest <<<"$out" || { echo missing-diagnostic; exit 1; }`|exit 0|`fail:missing-diagnostic`|Silent failure|

## Boundaries (must not)

|ID|Must not|Command|
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory README.md code-factory/replay.cjs code-factory/test/replay.test.cjs ".scratch/factory-tools/issues/03-replay.md" ".scratch/factory-tools/plans/03/*" ".scratch/code-factory/metrics/factory-tools-03.md"`|
|B3|Alter hooks|`"$B" unchanged "$BASE" code-factory/hooks code-factory/doctor.cjs code-factory/status.cjs`|

## Acceptance criteria → metrics

|Acceptance criterion|Metrics|
|---|---|
|Manifest and selection|M1,M3,M4|
|Isolation and records|M1|
|Reporting|M1,M2|
|Repeatability and opt-in|M1|

## Risks and unknowns

Operators must curate clean snapshots and trusted images.

## Out of scope

Automatic ticket mining and paid trials.

## Convergence notes

|Decision|From|Why|
|---|---|---|
|Docker and JSON|both|Separate environments and explicit missing values|
|Aggregate seam|B|Independent arithmetic check|
|Malformed input|A|Public CLI validation|
|Export restrictions|new|Keep holdouts outside attempts|
