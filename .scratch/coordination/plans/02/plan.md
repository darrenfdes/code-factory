# Plan: Integrate multi-agent coordination into the factory CLI

Ticket: `.scratch/coordination/issues/02-integrate.md`

## Goal

Let independent IDE sessions select, reserve, checkpoint and recover tickets through the installed `./factory` while retaining the existing Status queue, setup Doctor and Replay.

## Approach

Port ticket 01’s `code-factory/factory` into private `code-factory/coordination.cjs`. Dispatch from the root shell script relative to its location. Preserve `replay`, bare `doctor` and bare `status`. Add `help`, `--help`, the coordination commands, `status --live`, `status --json`, `doctor --coordination` and its JSON form. Accept `doctor --json` as the coordination diagnostic alias used by the original tests. Preserve `run -- COMMAND ...` arguments verbatim.

Keep ticket 01’s orphan `factory-sessions` registry, session digests, explicit expected-OID leases, atomic publication of registry and changed ticket refs, retries with fresh selection, ownership checks, stack ancestry and isolation. Validate raw `ls-remote` output before trimming. Require LF termination, nonzero valid OIDs, unique valid branch names, exactly the requested namespaces (`master`, `factory-sessions`, `agent/*`) and a master entry. Reject malformed snapshots before fetching or writing.

Export pure advertisement, registry and overlap validation from import-safe `status.cjs`, guarding its executable entry point. This preserves the existing two-file Status installation fixture. Keep bare Status read-only with lazy fetching disabled, local ticket discovery, origin probes, dependencies, scope, worktrees and PR checks. Show uncertainty when evidence is unavailable. Explicit live and JSON modes fetch missing snapshot objects without publishing changes. Keep JSON deterministic across clones by returning heartbeat timestamps and excluding credentials, local worktree observations and computed ages from shared rows.

## Design decisions

Keep ticket and queue classification first so existing rows remain scannable. Append owner, coordination state, heartbeat age, path and resource conflicts, and explicit unknowns. Use plain text without color dependencies. Separate live refresh from the default queue to avoid unexpected fetches. Send actionable, credential-safe errors to stderr and reserve JSON stdout for machine consumption.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `maintenance/factory-coordination` | `master` at `14b0442` | Installed CLI, integration tests and operating instructions | M1–M5, B1–B3 and regression runs |

## Steps

### Slice 1

1. **[seam]** Copy ticket 01’s coordination suite. Change its fixture to commit the root executable and required modules before cloning, then invoke `./factory` from each actual checkout or worktree. Preserve the ten original test bodies byte-for-byte from `test('race'` through EOF, including comments. Put additions before that block. Run the tests red first.
2. **[seam]** Add `installed`, `queue`, `watch`, `diagnostics` and `truncation` tests. Verify installed help and exact claim, cross-clone JSON and live owner/state/age, path and resource overlaps, missing-object uncertainty and unchanged bare Status snapshots. Observe the watcher’s first registry update, verify it stays alive, then terminate and reap it with bounded waits.
3. **[seam]** Compare bare-origin refs before and after each diagnostic. Cover healthy origin, disabled atomic support, invalid Git identity, inaccessible origin, malformed registry, worktree probe failure and stack drift. Inject a valid master advertisement followed by an unterminated `refs/heads/factory-sess` record, plus unexpected and duplicate refs. Require uncertainty in the queue and refusal in refreshed reads, diagnostics and claims without publication.
4. Integrate the dispatcher, shared validation, coordination protocol and queue incrementally against these tests. Preserve setup Doctor and Replay dispatch. Diagnose atomic capability with a dry run. Keep session secrets out of output, Git subprocesses and isolated children.
5. Adapt ticket 01’s README, operating guide and agent rules to the root CLI. Cover installation, identity, exact and next claim, watch, checkpoint, pause/resume, handoff/takeover, release, isolated execution, stack recovery, stale ownership, offline refusal, direct Git limitations and advisory resource isolation. Explain coordinated claim/checkpoint precedence over direct pushes.
6. Run M1–M5 and B1–B3. Separately run `bash code-factory/hooks/test/run.sh`, `bash code-factory/hooks/test/agents.sh`, `bash .agents/skills/plan-feature/test/run.sh` and `REPLAY_TEST_IMAGE=alpine:3.21 node --test code-factory/test/replay.test.cjs` with a cached image. Record exit codes, skips and any infrastructure blocker. Run `npm run verify` if defined. Keep these longer regression runs outside the 60-second metric budget.

## Success metrics

Run from the repository root with `FACTORY_BASE=14b0442` for this maintenance branch. Commands are single-line Bash expressions. No metric helper files are needed.

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | Original test integrity and executed integration cases | `f=code-factory/test/coordination.test.mjs; test -f "$f" \|\| { echo "missing $f"; exit 1; }; sed -n "/^test('race'/,\$p" "$f" \| shasum -a 256 \| grep -q "^7e28e58afe640189b920794fd5a699ef96a337cda33b7957b2d73b89409f180c " \|\| exit 1; tap=$(node --test --test-reporter=tap "$f") \|\| { echo "$tap"; exit 1; }; for t in race ownership recovery isolation offline "exactly one explicit claimant wins" "failed atomic pushes, malformed registries and dirty transfers fail closed" "remote changes cannot be overwritten by an outdated session" "two IDEs sharing a checkout get independent worktrees" "merged master frees reservations and unblocks dependent tickets" installed queue watch diagnostics truncation; do grep -Eq "^ok [0-9]+ - $t$" <<<"$tap" \|\| { echo "missing pass $t"; exit 1; }; done; grep -Eq "^# pass (1[5-9]\|[2-9][0-9]+)$" <<<"$tap"` | All 15 named cases pass and original bodies match ticket 01 | `fail:missing code-factory/test/coordination.test.mjs` | Deleted assertions, substituted cases, skipped tests |
| M2 | Single discoverable entry point | `h=$(./factory --help) \|\| exit 1; test ! -e code-factory/factory \|\| exit 1; ./factory help >/dev/null \|\| exit 1; for word in doctor status replay claim --next heartbeat --watch checkpoint pause resume handoff takeover release run; do grep -Fq -- "$word" <<<"$h" \|\| exit 1; done` | Both help forms succeed and list all modes | `fail:Usage` | Duplicate or incomplete CLI |
| M3 | Existing setup and queue contracts | `bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs` | Exit 0 | `pass` | Broken minimal installs, queue mutations, lost checks |
| M4 | Current operating instructions | `for text in FACTORY_SESSION FACTORY_AGENT_NAME "./factory doctor --coordination" "./factory status --live" "./factory status --json" "./factory claim --next" "./factory heartbeat --watch" "./factory checkpoint" "./factory pause" "./factory resume" "./factory handoff" "./factory takeover" "./factory release" "./factory run --" "30 minutes" "clock" "offline" "atomic" "Resources:"; do grep -Fiq -- "$text" docs/operating.md \|\| { echo "missing $text"; exit 1; }; done; grep -Fq "supersedes ship-ticket" docs/agents/factory.md && grep -Fq "factory-sessions" docs/agents/factory.md && grep -Fq "./factory claim" docs/agents/factory.md && grep -Fq "./factory checkpoint" docs/agents/factory.md && ! grep -F "code-factory/factory" README.md docs/operating.md docs/agents/factory.md` | Modes, recovery, limitations and workflow are documented at the installed path | `fail:missing` | Obsolete paths and token-only documentation |
| M5 | Independent installed bare-origin smoke | `set -e; test -f code-factory/coordination.cjs \|\| { echo "missing coordination module"; exit 1; }; d=$(mktemp -d); trap 'rm -rf "$d"' EXIT; export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=Smoke GIT_COMMITTER_NAME=Smoke GIT_AUTHOR_EMAIL=smoke@example.invalid GIT_COMMITTER_EMAIL=smoke@example.invalid FACTORY_SESSION=12345678-1234-4123-8123-123456789abc FACTORY_AGENT_NAME=Smoke; git init -q --bare -b master "$d/origin"; git clone -q "$d/origin" "$d/a"; mkdir -p "$d/a/code-factory" "$d/a/.scratch/s/issues"; cp factory "$d/a/"; cp code-factory/{status,coordination}.cjs "$d/a/code-factory/"; cd "$d/a"; printf "Status: ready-for-agent\nResources: db\n\n# Task\n## Acceptance criteria\n- [ ] test\n" >.scratch/s/issues/01-task.md; cp .scratch/s/issues/{01,02}-task.md; git add .; git commit -qm seed; git push -q origin master; git clone -q "$d/origin" "$d/b"; before=$(git ls-remote origin); ./factory doctor --coordination; test "$before" = "$(git ls-remote origin)"; ./factory claim s-01 --json >"$d/result"; w=$(jq -er .worktree "$d/result"); test "$(git -C "$d/origin" rev-parse agent/s-01)" = "$(git -C "$w" rev-parse HEAD)"; cd "$d/b"; ./factory status --json >"$d/rows"; jq -e '.[0].owner=="Smoke" and .[0].state=="active" and .[1].state=="conflict"' "$d/rows"; ./factory status --live >"$d/live"; grep -F Smoke "$d/live"; cd "$w"; old=$(git -C "$d/origin" rev-parse factory-sessions); ./factory heartbeat --watch >"$d/watch" & pid=$!; trap 'kill "$pid" 2>/dev/null \|\| true; rm -rf "$d"' EXIT; for i in {1..100}; do test "$(git -C "$d/origin" rev-parse factory-sessions)" = "$old" \|\| break; sleep 0.1; done; test "$(git -C "$d/origin" rev-parse factory-sessions)" != "$old"; kill -0 "$pid"; kill "$pid"; wait "$pid" \|\| true; trap 'rm -rf "$d"' EXIT; git -C "$d/origin" config receive.advertiseAtomic false; before=$(git ls-remote origin); if ./factory doctor --coordination; then exit 1; fi; test "$before" = "$(git ls-remote origin)"` | Installed commands publish the correct claim and heartbeat, report shared ownership and conflicts, and diagnose atomic capability without ref changes | `fail:missing coordination module` | Empty addition tests, canned success, source-checkout dependencies |

## Boundaries (must not)

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Delete, skip or thin existing tests | `"$B" tests-not-weakened "$BASE"` |
| B2 | Change unrelated files | `"$B" paths-within "$BASE" factory code-factory/{coordination,status}.cjs code-factory/test/coordination.test.mjs README.md docs/{operating,agents/factory}.md ".scratch/coordination/*" ".scratch/code-factory/metrics/coordination-02.md"` |
| B3 | Alter guards, setup internals or Replay | `"$B" unchanged "$BASE" .agents .github code-factory/hooks code-factory/git-hooks code-factory/doctor.cjs code-factory/replay.cjs` |

## Acceptance criteria → metrics

| Acceptance criterion | Metrics |
| --- | --- |
| One CLI, all coordination commands and Replay | M1, M2, M5, B3 and full Replay run |
| Read-only queue, shared ownership, conflicts and uncertainty | M1, M3, M5 |
| Default Doctor and explicit nonpublishing diagnostics | M1, M3, M5 |
| Ten original cases and disposable installed checkouts | M1, M5 |
| Documentation and regression checks | M3, M4, B3 and recorded step 6 runs |

## Risks and unknowns

- Atomic dry runs establish advertised capability. Server authorization and branch policy can still reject a real push.
- Clock skew affects stale ownership. Port and database reservations are advisory. Direct Git operations can cause drift.
- Full Replay requires Docker and a cached shell image. Record any unavailable prerequisite explicitly.
- The source hash depends on preserving original test formatting and comments. Keep fixture changes and additions above the protected block.

## Out of scope

Hosted coordination services, dashboards, automatic merging, changes to guard policy and a second executable.

## Convergence notes

| Decision | From (A / B / both / new) | Why |
| --- | --- | --- |
| Root dispatch and unchanged defaults | both | Preserve installed behavior |
| Named real-origin cases | both | Exercise contention and recovery |
| Import-safe Status validation and explicit live text | new | Share semantics without breaking minimal installation |
| Independent smoke and original-body digest | new | Verify behavior outside the implementation suite |
| Separate longer regressions | new | Respect the metric time budget |

## Critique resolution

| # | Severity | Action (fixed / rejected) | How, or why rejected |
| --- | --- | --- | --- |
| 1 | blocker | fixed | Retained the repaired TAP syntax, required all 15 named passes, computed the digest from ticket 01’s ten original bodies and added independent bare-origin checks for installation, queue, watch and diagnostics. |
| 2 | major | fixed | The existing fixture copies only `factory` and `status.cjs`. Export pure validators from guarded `status.cjs` and keep the fixture unchanged. |
| 3 | major | fixed | The draft Git wrapper strips terminal LF. Validate raw advertisement framing and permitted refs before normalization, with explicit truncation, duplicate and unexpected-ref tests. |
| 4 | major | fixed | The original guide uses the retired executable. M4 requires root CLI examples, recovery and limitation coverage, agent workflow precedence and absence of stale executable paths. |
