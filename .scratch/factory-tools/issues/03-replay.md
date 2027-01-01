Status: claimed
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
