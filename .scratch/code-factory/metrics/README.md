# Factory metrics

One file per ticket the factory ships, written at step 7 of `/ship-ticket` once the first draft PR exists: `.scratch/code-factory/metrics/<effort>-<NN>.md`. Separate files keep parallel PRs from conflicting on a shared table.

Review the rollup weekly. A repeated failure becomes a rule in `AGENTS.md` or a check in `verify`.

## File shape

```markdown
Date: 2026-10-14
Ticket: .scratch/<effort>/issues/NN-slug.md
PR: https://github.com/OWNER/REPO/pull/N
CI rounds: 0
Outcome: draft-open | ready | handed-back
```

- `PR:` one line per slice, in merge order.
- `CI rounds:` CI fix rounds across every slice. Each fix commit raises it, so the file stays current with the CI run that follows.
- `Outcome:` the agent's end state for the ticket:
  - `draft-open`: the draft PR is open and the agent is still working. A file left at `draft-open` after its session ended marks an abandoned run.
  - `ready`: the last slice's final commit, which the agent marks ready once CI is green on it.
  - `handed-back`: the agent stopped and set the ticket to `ready-for-human`.

A metric that checks this file accepts both `draft-open` and `ready`: the file moves from one to the other after the reviews.

The human adds `Merged without edits: yes | no` when merging. The rollup counts each `Outcome:`, sums `CI rounds:`, and gives the merge-without-edits rate of the `ready` tickets.
