1. [major] Metric gaming: An empty test file and a command printing `x-01 unknown` can pass every new behavior metric.
Evidence: M1 runs an implementation-owned suite. M4 checks one substring. B1 counts tests against a base without the suite.
Fix: Freeze an independent fixture checking all five states, dependency reasons, overlapping and disjoint paths, stale PR evidence and unchanged Git and ticket state.

2. [major] Wrong assumptions: The registry integration lacks a verified contract.
Evidence: `git ls-tree origin/master code-factory/factory` returned nothing. The approach mentions “advertised coordination claims” without identifying a ref, schema or precedence for released reservations versus surviving branches.
Fix: Verify the installed coordination interface and fixture its actual format. Distinguish absent integration from unreadable advertised claims.

3. [major] Lenient parsing: “Mark … incomplete results … unknown” lacks tests for successful but truncated probes.
Evidence: Step 1 covers failures and stale heads. A parser accepting `worktree /tmp/w\0HEAD <oid>\0` without a branch or record terminator could report a detached worktree and miss active work.
Fix: Require complete porcelain records, validate rollup shapes, and test malformed successful responses and PR list saturation.

Slicing and scope are sound for the approved stack.

Verdict: proceed-after-fixes
