Status: claimed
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
