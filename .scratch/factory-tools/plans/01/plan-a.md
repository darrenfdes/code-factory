# Plan: Diagnose Code Factory setup with factory doctor

Ticket: `.scratch/factory-tools/issues/01-doctor.md`  
Lens: minimal

## Goal

Give operators one root command to find setup failures before starting a session and identify trust checks they must perform manually.

## Approach

Add executable Bash `factory` with a `doctor` case. Accumulate failures while checking `bash`, `git`, `jq`, `gh`, `node`, and `npm` via `command -v`. Source `BASE_BRANCH` from `code-factory/hooks/factory-lib.sh`. Use Git to verify `refs/heads/$BASE_BRANCH` or `refs/remotes/origin/$BASE_BRANCH` as commits locally.

Use jq to match shipped commands within their proper events across all entries, accounting for Cursor’s flat structure and Gemini’s event names. Check executable core scripts and adapter where used. Never evaluate configured commands.

Use Node to parse `package.json`, require an object and nonblank string `scripts.verify`, then run `npm run verify` once when available. Preserve output and report blocked checks explicitly.

## Design decisions

Use plain `OK`, `FAIL`, and `MANUAL` lines with names and fixes so logs remain readable without color. Give agent-specific trust instructions including Codex `/hooks`. Only required failures affect exit status.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `maintenance/factory-tools` | `origin/master` | Doctor, fixtures, usage | M1–M4 |

## Steps

### Slice 1

1. **[seam]** Drive `./factory doctor` through `code-factory/test/doctor.sh` using temporary Git repositories, copied wiring, stubbed gh and offline npm. Assert diagnostics, remedies, statuses and verify markers for healthy local and origin-only custom bases, missing dependencies/base, each broken registration, nonexecutable targets, malformed or absent metadata, invalid scripts and deliberate verification failure. Combine faults to prove continuation.
2. Implement checks and document installation, usage, trust and verification effects in README.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | Fixtures | `bash code-factory/test/doctor.sh` | exit 0 | `fail:doctor.sh: No such file` | Incorrect diagnosis |
| M2 | Real checkout lacks metadata | `test -x factory && { out=$(./factory doctor 2>&1); test $? = 1 && grep -Fq package.json <<<"$out"; } || { echo missing-doctor-diagnostic; exit 1; }` | exit 0 | `fail:missing-doctor-diagnostic` | Silent success |
| M3 | Usage | `grep -Fq './factory doctor' README.md || { echo undocumented; exit 1; }` | exit 0 | `fail:undocumented` | Missing instructions |
| M4 | Existing suites | `code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && .agents/skills/plan-feature/test/run.sh` | exit 0 | `pass` | Regression |

## Boundaries (must not)

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Weaken tests | `"$B" tests-not-weakened "$BASE"` |
| B2 | Expand scope | `"$B" paths-within "$BASE" factory README.md code-factory/test/doctor.sh ".scratch/factory-tools/*"` |
| B3 | Alter wiring or gates | `"$B" unchanged "$BASE" code-factory/hooks .agents .claude .codex .cursor .gemini package.json` |

## Acceptance criteria → metrics

| Acceptance criterion (from the ticket) | Metrics |
| --- | --- |
| Dependencies and base | M1 |
| Registrations, targets and trust | M1 |
| Metadata and verification | M1, M2 |
| Fixes, continuation and status | M1, M2 |
| Documentation and suites | M1, M3, M4 |

## Risks and unknowns

- M2 assumes this template remains package-free. Trust requires operator confirmation.

## Out of scope

- Coordination ownership, fetching, automatic repairs and trust changes.
