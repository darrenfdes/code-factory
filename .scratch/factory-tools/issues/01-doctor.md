Status: resolved
Type: task

# Diagnose Code Factory setup with factory doctor

Give operators a local setup check before starting a session. Use the approved maintenance/factory-tools branch based on origin/master. Keep setup diagnostics separate from coordination ownership checks.

## Acceptance criteria
- [ ] Running ./factory doctor from the root reports required CLI dependencies and whether the configured base resolves locally or on origin using local refs.
- [ ] Check the three factory hook registrations and executable targets for each shipped agent. Distinguish manual trust checks from confirmed wiring and explain how to check trust.
- [ ] Identify missing or invalid package metadata and missing or empty scripts.verify. Run npm run verify when configured and report failures.
- [ ] Give actionable fixes, continue independent checks, exit nonzero for any failed required check and zero for healthy setup with manual reminders.
- [ ] Document usage and cover healthy, missing, broken wiring and deliberately failing verification in offline fixtures. Preserve existing factory suites.

## Progress
- Claimed on the approved maintenance branch before planning.
- Implemented the root command with test-first offline fixtures. The CLI suite passed. The template correctly reports missing package.json. Next run the frozen metrics and open the draft.

```
PASS  M1  Fixtures
PASS  M2  Package-free checkout
PASS  M3  Usage
PASS  M4  Regression
PASS  M5  Independent healthy, broken-wiring and failing-verification smoke test
PASS  B1  Weaken tests
PASS  B2  Expand scope
PASS  B3  Alter wiring or gates
```
- Opened draft PR #2 and recorded metrics. Next run independent reviews.
- Review round 1 fixed invalid HEAD, filtered Cursor guards, npm launch failures and hidden Git lookup errors. Offline regressions passed. Next rerun reviews.
- Correctness, both spec reviews, scope and silent failure review passed. A dangling agent directory symlink appears absent. All five metrics and three boundaries passed.
- Next: CI green, then gh pr ready
