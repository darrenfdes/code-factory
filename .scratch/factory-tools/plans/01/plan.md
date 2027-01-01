# Plan: Diagnose Code Factory setup with factory doctor

Ticket: `.scratch/factory-tools/issues/01-doctor.md`

## Goal

Give operators a local preflight that reports every independent setup failure, explains repairs and identifies trust checks requiring human confirmation.

## Approach

Add an executable `factory` dispatcher with a `/bin/sh` bootstrap and `code-factory/doctor.cjs`. Check Bash, Git, jq, gh, Node and npm availability independently before invoking anything that requires them. Use Bash to source `code-factory/hooks/factory-lib.sh` and read `BASE_BRANCH` because the library uses Bash arrays. Validate the branch name and resolve exact local and origin-tracking branch refs to commits with Git, without fetching. Report which ref resolves.

Enumerate Claude Code, Codex, Cursor and Gemini CLI. Report an absent agent directory as `SKIP` with the reason that the agent is not installed. For each present directory, require its configuration file and all three factory registrations. Report a missing or malformed configuration as a failure. This follows the README’s selective installation instructions while accounting for every shipped agent.

Use Node’s JSON parser to check each registration against its actual event, command type where applicable, project prefix and adapter arguments. Require the guard’s own registration to have the shipped matcher coverage. Compare Claude’s full set of tool alternatives independent of order, Codex’s `*` and Gemini’s `.*`. Cursor uses a direct `preToolUse` entry with no matcher. Allow unrelated registrations. Never evaluate configured commands. Require executable regular files for direct targets, adapters and delegated scripts. Report trust instructions for installed agents from `docs/agent-setup.md` separately, including Codex project trust and `/hooks` approval for all three hooks after installation or changes.

Validate root `package.json` as an object with a nonblank string `scripts.verify`. Run `npm run verify` once when configured and available, preserving diagnostics and exit failures. Accumulate failures, explicitly identifying dependent checks blocked by missing tools. Exit 1 for any required failure and 0 otherwise.

## Design decisions

Use plain `PASS`, `FAIL`, `SKIP` and `MANUAL` lines grouped by check, with file/event names and fixes beside failures. Color alone loses meaning in logs. Put the agent and event together on each wiring failure line so operators can locate the registration. Separate skipped installations from manual trust reminders because they require different follow-up. Neither changes a successful exit.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `maintenance/factory-tools` | `origin/master` | Doctor, fixtures and usage | M1–M5 |

## Steps

### Slice 1

1. **[seam]** Drive `./factory doctor` through temporary offline Git repositories with copied shipped wiring, controlled PATH, stubbed gh and real npm marker scripts. Assert output, fixes, invocation counts and exit codes. Freeze M5 inline in `success.sh` independently of the editable fixture suite.
2. Cover custom local and origin-only bases, tag collisions, unresolved and invalid bases, each missing CLI including Bash and Node, and simultaneous faults. Confirm independent checks continue and unavailable prerequisites produce clear diagnostics.
3. Cover all four agents together and a single-agent installation. Check skipped directories, missing files in present directories, malformed configurations, swapped events, narrowed guard matchers retaining the right command, unrelated registrations, wrong adapter arguments, nonexecutable direct and delegated targets, and manual trust guidance.
4. Cover absent and invalid metadata, missing, nonstring and blank scripts, successful verification and deliberately failing verification. Assert that verification runs once when configured even with an independent wiring fault, and that its diagnostic survives.
5. Implement the checks test-first at the root command seam. Update README installation instructions to include `factory` and preserve its executable bit. Document root usage, selective agent installation, local ref resolution, verification side effects, trust steps and exits.

## Success metrics

Run from the repository root. M5 uses a temporary copy, creates a local `master` commit, substitutes a local gh executable and runs npm offline. All fixture variables are assigned inside the metric’s child shell. No metric helper is needed.

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | Fixtures | `bash code-factory/test/doctor.sh` | exit 0 | `fail:doctor.sh: No such file` | False positives |
| M2 | Package-free checkout | `out=$(./factory doctor 2>&1); rc=$?; echo "$out"; test "$rc" = 1 && grep -F package.json <<<"$out" && grep -F "MANUAL Codex" <<<"$out" && grep -F "/hooks" <<<"$out"` | exit 0 | `fail:./factory: No such file` | Early abort or vague trust advice |
| M3 | Usage | `grep -F "./factory doctor" README.md || { echo missing-usage; exit 1; }` | exit 0 | `fail:missing-usage` | Undocumented CLI |
| M4 | Regression | `code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && env -u FACTORY_BASELINE .agents/skills/plan-feature/test/run.sh` | exit 0 | `pass` | Suite regressions |
| M5 | Independent healthy, broken-wiring and failing-verification smoke test | `set -e; if ! test -x ./factory; then echo missing-executable-factory; exit 1; fi; d=$(mktemp -d); trap "rm -rf -- \"$d\"" EXIT; cp -R factory code-factory .claude .codex .cursor .gemini "$d/"; cd "$d"; mkdir bin; printf "#!/bin/sh\nexit 0\n" >bin/gh; chmod +x bin/gh; export PATH="$PWD/bin:$PATH" npm_config_offline=true; git init -q -b master; git -c user.name=Doctor -c user.email=doctor@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture --allow-empty; jq -n --arg v "echo ran >>marker" "{scripts:{verify:\$v}}" >package.json; ./factory doctor >out 2>&1 || { cat out; exit 1; }; test "$(cat marker)" = ran; grep -F "MANUAL Codex" out; cp .codex/hooks.json saved; jq "del(.hooks.Stop)" saved >.codex/hooks.json; rc=0; ./factory doctor >out 2>&1 || rc=$?; test "$rc" = 1; grep -E "^FAIL .*Codex.*Stop" out; mv saved .codex/hooks.json; echo doctor-verify-sentinel >diagnostic; jq -n --arg v "echo failed >>marker && cat diagnostic >&2 && exit 7" "{scripts:{verify:\$v}}" >package.json; : >marker; rc=0; ./factory doctor >out 2>&1 || rc=$?; test "$rc" = 1; test "$(cat marker)" = failed; grep -F doctor-verify-sentinel out` | exit 0 | `fail:missing-executable-factory` | Empty suite, constant failure, missed registration, skipped or repeated verification, lost stderr |

## Boundaries (must not)

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Weaken tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Expand scope | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" "factory" "code-factory/doctor.cjs" "code-factory/test/doctor.sh" "README.md" ".scratch/factory-tools/*" ".scratch/code-factory/metrics/factory-tools-01.md"` |
| B3 | Alter wiring or gates | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks .agents .claude .codex .cursor .gemini .github package.json` |

## Acceptance criteria → metrics

| Acceptance criterion | Metrics |
| --- | --- |
| Dependencies and base | M1, M5 |
| Wiring and trust | M1, M2, M5 |
| Metadata and verification | M1, M2, M5 |
| Repairs, continuation and exits | M1, M2, M5 |
| Documentation, fixtures and suites | M1, M3, M4, M5 |

## Risks and unknowns

- This checkout lacks package metadata, so healthy verification requires fixtures. Origin-tracking refs can be stale.
- Static checks confirm the shipped registration forms. Custom matcher expressions with equivalent behavior may need manual comparison against the shipped configuration.
- A configured verification script runs project code with the operator’s privileges. Document this before the usage example.

## Out of scope

- Coordination ownership, automatic repairs, network probes, live trust detection and general-purpose equivalence checking of custom regular expressions.

## Convergence notes

| Decision | From (A / B / both / new) | Why |
| --- | --- | --- |
| Root command and fixtures | both | Exercises the installed interface |
| Separate Node module and POSIX bootstrap | B / new | One parser for all JSON and diagnostics for missing Bash or Node |
| Exact refs, events and guard matchers | B / new | Avoid matching tags, unrelated commands and guards with narrowed coverage |
| Checkout and README checks | both | Independent of fixtures |
| Selective installation | new | Follows the README while accounting for all four agents |
| Frozen inline smoke test | new | Independently exercises the CLI and verification side effects |
| Metrics file | new | Required by ship-ticket |

## Critique resolution

| # | Severity | Action (fixed / rejected) | How, or why rejected |
| --- | --- | --- | --- |
| 1 | major | fixed | B1 counts JavaScript-style tests and cannot establish shell suite coverage. M5 independently checks healthy execution, exactly one marker, a removed Codex Stop registration, and failing verification with preserved stderr in a copied offline fixture. |
| 2 | major | fixed | The shipped Claude, Codex and Gemini guard entries use matchers. Check coverage on the same registration as the command and exercise narrowed matchers in M1. |
| 3 | major | fixed | README permits copying only the directories in use. Enumerate all four, skip absent directories, fail missing configuration in present directories and cover both cases in M1 and README. |
| 4 | minor | fixed | Launch through `/bin/sh`, check Bash availability and use Bash only for dependent work such as sourcing the array-using factory library. M1 exercises missing Bash. |
