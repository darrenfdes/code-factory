# Plan: Diagnose Code Factory setup with factory doctor

Ticket: `.scratch/factory-tools/issues/01-doctor.md`  

## Goal

Give operators a local preflight that reports every independent setup failure, explains repairs and identifies trust checks requiring human confirmation.

## Approach

Add an executable Bash `factory` dispatcher and `code-factory/doctor.cjs`. Check Bash, Git, jq, gh, Node and npm availability independently. Load `BASE_BRANCH` from `code-factory/hooks/factory-lib.sh`. Validate the branch name and resolve exact local and origin-tracking branch refs to commits with Git, without fetching.

Use Node’s JSON parser to check each shipped configuration against its actual event, command type where applicable, project prefix and adapter arguments. Allow unrelated registrations. Never evaluate configured commands. Require executable regular files for direct targets, adapters and delegated scripts. Report trust instructions from `docs/agent-setup.md` separately, including Codex `/hooks`.

Validate root `package.json` as an object with a nonblank string `scripts.verify`. Run `npm run verify` once when configured and available, preserving diagnostics and exit failures. Accumulate failures, explicitly identifying dependent checks blocked by missing tools.

## Design decisions

Use plain `PASS`, `FAIL` and `MANUAL` lines grouped by check, with file/event names and fixes beside failures. Color alone loses meaning in logs. Manual reminders leave successful exits unchanged.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `maintenance/factory-tools` | `origin/master` | Doctor, fixtures and usage | M1–M4 |

## Steps

### Slice 1

1. **[seam]** Drive `./factory doctor` through temporary offline Git repositories with shipped wiring, controlled PATH and real npm marker scripts. Assert output, fixes and exit codes.
2. Cover custom local and origin-only bases, tag collisions, missing tools, malformed configurations, swapped events, wrong adapter arguments, nonexecutable targets, invalid metadata, blank scripts, verification failures and simultaneous faults.
3. Implement checks and document installation, verification side effects, trust and exits in README.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | Fixtures | `bash code-factory/test/doctor.sh` | exit 0 | `fail:doctor.sh: No such file` | False positives |
| M2 | Package-free checkout | `out=$(./factory doctor 2>&1); rc=$?; echo "$out"; test "$rc" = 1 && grep -F package.json <<<"$out" && grep -F "MANUAL Codex" <<<"$out"` | exit 0 | `fail:./factory: No such file` | Early abort |
| M3 | Usage | `grep -F "./factory doctor" README.md || { echo missing-usage; exit 1; }` | exit 0 | `fail:missing-usage` | Undocumented CLI |
| M4 | Regression | `code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && .agents/skills/plan-feature/test/run.sh` | exit 0 | `pass` | Suite regressions |

## Boundaries (must not)

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Weaken tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Expand scope | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" "factory" "code-factory/doctor.cjs" "code-factory/test/doctor.sh" "README.md" ".scratch/factory-tools/*" ".scratch/code-factory/metrics/factory-tools-01.md"` |
| B3 | Alter wiring or gates | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks .agents .claude .codex .cursor .gemini .github package.json` |

## Acceptance criteria → metrics

| Acceptance criterion | Metrics |
| --- | --- |
| Dependencies and base | M1 |
| Wiring and trust | M1, M2 |
| Metadata and verification | M1, M2 |
| Repairs, continuation and exits | M1, M2 |
| Documentation, fixtures and suites | M1, M3, M4 |

## Risks and unknowns

- This checkout lacks package metadata, so healthy verification requires fixtures. Origin-tracking refs can be stale.

## Out of scope

- Coordination ownership, automatic repairs, network probes and live trust detection.

## Convergence notes
| Decision | From (A / B / both / new) | Why |
| --- | --- | --- |
| Root command and fixtures | both | Exercises the installed interface |
| Separate Node module and Bash launcher | B / new | One parser for all JSON and a missing Node diagnostic |
| Exact refs and events | B | Avoid matching tags and unrelated commands |
| Checkout and README checks | both | Independent of fixtures |
| Metrics file | new | Required by ship-ticket |
