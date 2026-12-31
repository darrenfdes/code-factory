## Ticket and plan

<!-- ticket: .scratch/<effort>/issues/NN-slug.md -->
<!-- plan:   .scratch/<effort>/plans/NN/plan.md (critique.md shows what the adversarial review changed) -->

## Stack

<!-- one PR: "Single PR." Stacked: list every PR in merge order and mark this one, e.g.
1. #12 slice 1/3 → master
2. **#13 slice 2/3 → slice 1 (this PR)**
3. #14 slice 3/3 → slice 2
Merge bottom-up and delete each branch as you merge it, so the next PR retargets to master. -->

## What changed

<!-- two to five bullets, in CONTEXT.md terms -->

## Design decisions

<!-- UI or similar design: what was chosen, why, and what was rejected, as built. Otherwise "None". -->

## Acceptance criteria

<!-- copy from the ticket; check each one met, or say why not -->

## Success metrics

<!-- paste the last `success.sh` run. Metrics belonging to later slices may FAIL; label them. -->

```
```

Improvement rounds used: 0 / 5

Success metrics changed after planning: <!-- "No", or which ones and why -->

## Reviews

- [ ] `/code-review` (correctness): findings fixed or listed below
- [ ] Spec review (`spec-reviewer`): verdict, plus any criteria marked unverified
- [ ] Scope review (`scope-reviewer`): verdict, plus any justified creep or weakening
- [ ] `npm run verify` green locally (or not yet applicable)
- CI fix rounds used: 0 / 2

## Review first

<!-- where a human should look first: risky logic, judgment calls, rejected findings, anything uncertain -->

---
Agent-authored. The agent marks it ready only after CI, the success metrics and both ticket reviews pass. Merge requires human approval.
