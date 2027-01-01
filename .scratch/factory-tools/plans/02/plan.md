# Plan: Show the read-only factory status queue

Ticket: `.scratch/factory-tools/issues/02-status.md`

## Goal

Show operators which tickets can proceed together and where evidence is incomplete.

## Approach

Dispatch `status` from `factory` into `code-factory/status.cjs`. Separate bounded read-only probes from classification. Parse local issue headers and checkable criteria by effort. Preserve resolved and waiting-for-human states, identify origin claims including stacked branches, explain missing or unresolved dependencies, and distinguish local worktrees from ownership.

Read `git ls-remote --heads origin master factory-sessions 'agent/*'`, `git worktree list --porcelain -z` and `gh pr list --state open --limit 100` with head names, OIDs and check rollups. Validate complete records and field shapes. Mark failed, malformed, truncated, saturated or mismatched evidence unknown. Compare local tickets with advertised master using local objects only. Never fetch, allow lazy object fetching, or invoke the coordination snapshot.

Follow the separate coordination CLI’s `readClaims` and `snapshot` contract. An absent `refs/heads/factory-sessions` means branch-only coordination. For an advertised ref, read `<oid>:claims.json` locally and validate version 1, the claims map, ticket IDs and all entry fields against `readClaims`. Unreadable or invalid advertised registries mean unknown ownership. Resolved tickets take precedence. Active, paused and handoff reservations remain busy. An active heartbeat at least 30 minutes old or mismatched stack heads mean unknown freshness while retaining the reservation. Released records suppress branch-only claims for surviving branches. Without a record, an advertised `agent/<id>` or `agent/<id>-pN` claims the ticket. Show local and PR discrepancies separately.

## Design decisions

Sort plain rows by ticket ID for stable scanning. Start each row with ID and state, then dependency reasons, source evidence and scope warnings. Use text so redirected output retains every warning. Compare comma-separated `Paths` by component boundaries across ready and active work, including reservation paths. Print `overlap` with conflicting IDs and `scope unknown` for missing or invalid declarations. Leave parallel selection to the operator because incomplete evidence cannot establish safety.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|maintenance/factory-status|origin/maintenance/factory-tools|Queue|M1–M4, B1–B3|

## Steps

### Slice 1

1. **[seam]** Drive `./factory status` through `code-factory/test/status.test.cjs` with a bare origin, linked worktrees and strict Git and gh stubs. Assert all five states, missing and unresolved dependencies, stacked claims, divergent master, stale PR heads, passing, failing and pending checks, nested paths, sibling prefixes and missing scope. Compare tickets, local and remote refs and worktrees before and after. Reject write commands and unexpected PR calls.
2. Fixture the actual version 1 registry with all four reservation states, stale heartbeat, stack drift, absent ref, missing object and malformed entries. Test successful but incomplete probes, including malformed advertisements, missing porcelain record terminators, missing branch or detached markers on non-bare records, invalid rollups and a 100-item PR response. Require unknown evidence for each affected source.
3. Implement probes, classification and rendering. Document usage, output, scope syntax, coordination precedence, freshness limitations and read-only behavior. Run the independent inline smoke fixture and existing suites.

## Success metrics

|ID|Measures|Command|Pass when|Expected before implementation|Guards against|
|---|---|---|---|---|---|
|M1|Fixtures|`node --test code-factory/test/status.test.cjs`|0|`fail:status.test.cjs`|Misclassification, incomplete probes, writes|
|M2|Usage|`grep -F "./factory status" README.md || { echo undocumented; exit 1; }`|0|`fail:undocumented`|Omission|
|M3|Regression|`bash code-factory/test/doctor.sh && code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && env -u FACTORY_BASELINE .agents/skills/plan-feature/test/run.sh`|0|`pass`|Breakage|
|M4|Independent offline queue|`set -e; d=$(mktemp -d); trap "rm -rf \"$d\"" EXIT; cp -R factory code-factory "$d"; cd "$d"; git init -q -b master; git init -q --bare origin.git; git remote add origin "$PWD/origin.git"; mkdir -p .scratch/x/issues; for i in 01 02 03 04 05 06 07; do s=ready-for-agent; p=src; b=""; case $i in 02) b=01;; 03) p=src/lib;; 04) s=ready-for-human;; 05) s=resolved;; 06) p=src2;; 07) p="";; esac; printf "Status: %s\nPaths: %s\nBlocked by: %s\n# X\n## Acceptance criteria\n- [ ] X\n" "$s" "$p" "$b" >".scratch/x/issues/$i-x.md"; done; git add -f .scratch; git -c user.name=Fixture -c user.email=test@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture; git push -q origin HEAD:master HEAD:agent/x-03; printf "%s\n" "#!/bin/sh" "test \"\$1 \$2\" = \"pr list\" || { touch bad; exit 2; }" "touch called" "cat pr.json" >gh; chmod +x gh; printf "%s\n" "[{\"number\":3,\"headRefName\":\"agent/x-03\",\"headRefOid\":\"0000000000000000000000000000000000000001\",\"statusCheckRollup\":[{\"__typename\":\"CheckRun\",\"name\":\"ci\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\"}]}]" >pr.json; git show-ref >refs; git ls-remote origin >remote; git worktree list --porcelain >trees; PATH="$PWD:$PATH" ./factory status >out; test -f called; test ! -e bad; grep -Ei "^x-01 +ready.*overlap.*x-03" out; grep -Ei "^x-02 +blocked.*x-01" out; grep -Ei "^x-03 +claimed.*(pr|checks).*unknown" out; grep -Ei "^x-04 +waiting for human" out; grep -Ei "^x-05 +resolved" out; grep -Ei "^x-06 +ready" out; if grep -Ei "^x-06 .*overlap" out; then exit 1; fi; grep -Ei "^x-07 +ready.*scope unknown" out; git diff --exit-code HEAD -- .scratch; test -z "$(git ls-files --others -- .scratch)"; git show-ref >after; cmp refs after; git ls-remote origin >after; cmp remote after; git worktree list --porcelain >after; cmp trees after`|0|`fail:Usage`|Empty tests, canned output, false certainty, mutations|

## Boundaries (must not)

Export `BASE=${FACTORY_BASE:-origin/maintenance/factory-tools}` and `B=.agents/skills/plan-feature/boundaries.sh`. All boundaries must pass before and after implementation.

|ID|Must not|Command|
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory README.md code-factory/status.cjs code-factory/test/status.test.cjs ".scratch/factory-tools/issues/02-status.md" ".scratch/factory-tools/plans/02/*" ".scratch/code-factory/metrics/factory-tools-02.md"`|
|B3|Alter Doctor or coordination CLI|`"$B" unchanged "$BASE" code-factory/doctor.cjs code-factory/test/doctor.sh code-factory/factory`|

## Acceptance criteria → metrics

|Acceptance criterion|Metrics|
|---|---|
|States and dependencies|M1, M4|
|Reconciliation and unavailable or stale evidence|M1, M4|
|Scope warnings|M1, M4|
|Read-only offline fixtures|M1, M4|
|Documentation and existing suites|M2, M3|

## Risks and unknowns

The coordination CLI is available in the separate working checkout and absent from `origin/master`. Its schema could change. Treat unsupported versions and unavailable objects as unknown. A saturated PR list cannot establish completeness.

## Out of scope

Claiming, refreshing refs, changing coordination, automatic parallel selection and installing the separate CLI.

## Convergence notes

|Decision|From|Why|
|---|---|---|
|Local rows, live refs, strict gh fixtures|both|Shows stale evidence|
|Coordination registry|B|Accounts for released and paused reservations|
|Scope warnings without recommendations|new|Preserves operator control|
|Offline smoke and regression|B|Exercises real CLI independently|

## Critique resolution

| # | Severity | Action (fixed / rejected) | How, or why rejected |
|---|---|---|---|
|1|major|fixed|M4 freezes a separate inline Git fixture covering all states, blockers, overlap, disjoint scope, missing scope, stale checks and unchanged tickets, refs and worktrees. B1 alone cannot protect a new suite.|
|2|major|fixed|Verified `remoteRefs`, `readClaims`, `snapshot` and `stale` in the separate `code-factory/factory`. Specified the ref, schema, precedence, absence and failure cases with fixtures.|
|3|major|fixed|Require complete porcelain records, valid advertisements and rollups, and conservative handling of saturated PR lists. Step 2 tests successful malformed responses.|
