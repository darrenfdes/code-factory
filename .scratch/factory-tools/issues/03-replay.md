Status: resolved
Type: task

# Benchmark agents on merged tickets

Compare workflows using reproducible pre-change checkouts and independent grading.

## Acceptance criteria
- [ ] Accept a manifest of merged tickets with pinned pre-change commits, original briefs and separate grader references. Document selecting 10–20 examples when available.
- [ ] Isolate each run from answers, grader files and other attempts. Record model, workflow, revision and outcome including timeouts.
- [ ] Report acceptance rate, human edits, CI rounds, elapsed time and cost per passing ticket. Distinguish unavailable values and handle zero passes.
- [ ] Demonstrate repeatable offline runs with synthetic Git history, a stub agent and passing and failing graders. Keep live paid runs opt-in.

## Progress
- Claimed on maintenance/factory-replay using the same local verification workflow, stacked on Status PR #3.
- Implemented replay, Docker isolation, reporting and documentation. Six focused tests passed. Next open the stacked draft and review.

```
PASS  M1  Offline replay, repeatability, deadlines and cleanup
PASS  M2  Zero passes
PASS  M3  Selection guidance
PASS  M4  Malformed input
PASS  M5  Independent CLI replay and arithmetic
PASS  M6  Existing dispatcher commands
PASS  B1  Weaken tests
PASS  B2  Expand scope
PASS  B3  Alter hooks or existing command implementations
```
- Opened draft PR #4 on Status #3 and recorded metrics. Next run independent reviews.
- Review round 1 fixed canonical grader paths, bounded Git operations, Docker diagnostics and timeout classification. Scoped cleanup assertions to this fixture and verified summary repeatability. Eight tests and all nine metrics passed.
- Correctness, both spec reviews, scope and silent failure reviews passed. Both parallel runs passed all six metrics and three boundaries. A separate stalled Git validation probe returned ETIMEDOUT before Docker started.
- Next: confirm final local verification and GitHub checks, then gh pr ready
