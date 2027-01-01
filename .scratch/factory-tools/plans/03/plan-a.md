# Plan: Benchmark agents on merged tickets

Ticket: `.scratch/factory-tools/issues/03-replay.md`  
Lens: minimal

## Goal

Compare workflows on identical pre-change revisions with independent grading and explicit missing measurements.

## Approach

Dispatch `./factory replay manifest.json` to Node. Validate model, workflow, cached image, agent argv, deadline and tickets containing ID, full local commit OID, original brief and external grader path. Reject symbolic revisions. Require `--live` for networked paid execution.

Export each pinned tree without history into a fresh temporary directory. Run Docker with `--pull=never`, networking disabled by default, only that directory mounted and brief on stdin. After removing the agent container, run the grader separately with read-only script and candidate mounts. Bound both phases, force-remove timed-out containers and clean up in `finally`.

## Design decisions

Print JSON attempts before aggregate fields for auditability and reuse. Prefer explicit nulls over misleading zeros.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|`maintenance/factory-replay`|`origin/maintenance/factory-status`|CLI, tests, README|M1–M3|

## Steps

### Slice 1

1. **[seam]** Exercise CLI twice against synthetic Git history using `$REPLAY_TEST_IMAGE`, stub agent, isolation probes, passing/failing graders and timeouts.
2. Record model, workflow, revision, outcome, elapsed time and optional measured edits, CI rounds and cost. Test passes/attempts, total cost/passes, missing data and zero passes.
3. Document manifest, opt-in and representative sampling.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
|M1|Offline replay|`test -n "$REPLAY_TEST_IMAGE" && node --test code-factory/test/replay.test.cjs`|exit 0|`fail:replay.test.cjs`|Leaks, miscounts|
|M2|Sampling|`grep -F "10–20" README.md || { echo missing-sampling; exit 1; }`|exit 0|`fail:missing-sampling`|Missing guidance|
|M3|Malformed input|`out=$(./factory replay /dev/null 2>&1); test $? -ne 0 && grep -i manifest <<<"$out" || { echo missing-diagnostic; exit 1; }`|exit 0|`fail:missing-diagnostic`|Silent failure|

## Boundaries (must not)

|ID|Must not|Command|
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory README.md code-factory/replay.cjs code-factory/test/replay.test.cjs ".scratch/factory-tools/*"`|
|B3|Alter peers|`"$B" unchanged "$BASE" code-factory/doctor.cjs code-factory/status.cjs`|

## Acceptance criteria → metrics

|Criterion|Metrics|
|---|---|
|Manifest and sampling|M1–M3|
|Isolation and provenance|M1|
|Reporting|M1|
|Repeatability and opt-in|M1|

## Risks and unknowns

Operators must curate answer-free trees and trusted images. Export `BASE=origin/maintenance/factory-status` and `REPLAY_TEST_IMAGE`.

## Out of scope

Paid tests, automatic ticket discovery.
