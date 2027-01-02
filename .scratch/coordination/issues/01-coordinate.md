Status: resolved
Type: task

# Coordinate factory sessions across IDEs

Human-directed maintenance on agent-agnostic (base 87d7616), outside protected agent branches. Build the first three phases using Git origin and Node without services. Provide a single executable CLI and update the shared workflow.

## Acceptance criteria
- [x] Concurrent clones select independent ready tickets, skip busy work, expose shared status and owner identity, and fail closed offline.
- [x] Enforce session ownership for CLI operations, heartbeat, explicit stale takeover preserving committed work, checkpoint, pause, resume, handoff, release and doctor.
- [x] Detect conflicts on declared paths and resources, isolate worktrees, ports and test database namespaces. Keep stacked PRs viable.
- [x] Real local Git integration tests, usage and limitations. Preserve existing guards. No dashboard or merge automation.

## Progress

- Local maintenance complete. GitHub DNS failed and the source checkout prevents Git index writes. Publication and remote verification remain pending.
- Success metrics changed after planning. M1 now matches Node TAP's literal separator in "ok 1 - race". The original expression rejected all named passes. Rechecked the negative baseline and all six metrics. No acceptance check removed.
- Ten local integration tests passed. The sandbox denies listening on loopback, so tests exercised the registry-only port fallback.
