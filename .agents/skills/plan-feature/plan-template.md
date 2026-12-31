# Plan: <ticket title>

Ticket: `.scratch/<effort>/issues/NN-slug.md`
Lens: <draft plans only: the lens this plan was written through>

## Goal

<one paragraph in CONTEXT.md terms: what changes for the user, and why>

## Approach

<the design in a few paragraphs: modules touched or added, data flow, key decisions and the alternatives rejected>

## Design decisions

<for UI or similar design (see `docs/agents/factory.md`): each decision on layout, hierarchy, type, colour, spacing, interaction and states that applies, with why and what was rejected. Otherwise "None">

## Slices

One row per PR. Use one slice unless a slice is independently verifiable and reviewable.

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `agent/<effort>-<NN>` | `master` | | |
| 2 | `agent/<effort>-<NN>-p2` | `agent/<effort>-<NN>` | | |

## Steps

Per slice, in order. Mark `/tdd` seams with **[seam]**: the interface the tests drive.

### Slice 1
1.

## Success metrics

Each metric is a shell command that exits 0 on pass: deterministic, no network, and the whole set runs in under 60 seconds. Every acceptance criterion maps to at least one metric. At least one metric must catch something "the tests pass" would not. Metrics never read `scenarios/`.

**Prefer an outside source of truth over your own expected values.** Where something independent can say what is right, check against it: the tool or library that defines the behavior, a published specification, or a reference implementation, run on a fixture. An expected value the implementing agent wrote can be wrong in the same way as the code; an independent source can't be wrong in that way.

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | | | exit 0 | `fail:<reason>` | |

"Expected before implementation" is `fail:<reason>` for metrics that measure the new behavior, and `pass` only for regression guards. A new-behavior metric that already passes measures nothing. `<reason>` is an extended regex that matches the failure reason in the last 5 lines of the command's output, such as `fail:missing src/review\.ts`. It becomes the `metric` line's fourth argument, and `FACTORY_BASELINE=1 success.sh` checks it.

A metric that needs more than a one-liner calls a helper script under `.scratch/<effort>/plans/<NN>/`. The helper prints its failure reason as its last line. List each helper in **Steps** with the reference implementation and negative variants that validate it before the plan commit (see `/plan-feature` step 5).

## Boundaries (must not)

What the implementation must **not** do to get the metrics green. Each boundary is also a metric (kind **boundary**, expected to **pass** before and after). Start from these and add the plan's own:

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Delete, skip, or thin out tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Change files outside the planned paths | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" '<glob>' ...` (list this slice's paths, plus `.scratch/<effort>/*`) |
| B3 | Touch what this ticket doesn't own (e.g. the `verify` script) | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" <path> ...` |

`$BASE` is `origin/master` for slice 1, and the slice below for a stacked slice. In `success.sh`, every command is single-quoted and every variable it uses is exported.

## Acceptance criteria → metrics

| Acceptance criterion (from the ticket) | Metrics |
| --- | --- |
| | M1 |

## Risks and unknowns

-

## Out of scope

-
