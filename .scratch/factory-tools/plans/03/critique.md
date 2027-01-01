1. [major] Metric gaming: A runner that always fails grading can pass every check.
Evidence: M1 runs an implementation-owned test file. M2 checks only zero passes. M4 accepts any error mentioning “manifest.” A trivial passing test and unconditional diagnostic suffice.
Fix: Freeze an independent CLI fixture in `success.sh` with one pass, one failure and a timeout. Assert exact revisions, isolation, acceptance rate, costs including failures, missing values and cleanup across repeated runs.

2. [major] Isolation: A grader stored in the pinned tree remains visible to the agent.
Evidence: The plan excludes only “.git, .scratch and scenarios.” Mounting `tests/grade.sh` separately after agent exit leaves its tracked copy in the export.
Fix: Require grader sources outside the exported repository and verify a grader sentinel is absent during execution. Document checking historical trees for equivalent copies.

3. [minor] Regression coverage: The shared dispatcher can lose Doctor or Status without failing the metrics.
Evidence: `factory:2–8` handles both commands. Step 2 says “Run existing suites separately,” with no corresponding metric.
Fix: Add a passing baseline metric for both existing suites.

Slicing and path boundaries are sound. No external record parser is specified.

Verdict: proceed-after-fixes
