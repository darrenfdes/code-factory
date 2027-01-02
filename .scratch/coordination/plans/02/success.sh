#!/usr/bin/env bash
# Success metrics for coordination #02, generated from plan.md.
# Frozen at the plan commit: any later edit must be justified in the PR body
# under "Success metrics changed after planning".
#
#   success.sh                     exit 0 only when every metric passes
#   FACTORY_BASELINE=1 success.sh  exit 0 only when every metric matches its
#                                  baseline expectation (the 4th argument)
cd "$(git rev-parse --show-toplevel)" || exit 1
BASE="${FACTORY_BASE:-origin/master}"   # the slice below, for a stacked slice
B=.agents/skills/plan-feature/boundaries.sh
# metric runs each command in a child `bash -c`, which sees exported variables
# only. Export every variable the plan adds here, and single-quote every metric
# command so the child expands it.
export BASE B
failed=0

# A failing metric shows only the last 5 lines of its output. Helper scripts
# print the failure reason as their last line (one sentence naming what is
# missing or wrong), never a bare stack trace.
metric() { # id  description  command  baseline-expectation
  local id="$1" desc="$2" expect="${4:-}" out ok=1 tail re
  out=$(bash -c "$3" 2>&1) || ok=0
  tail=$(printf '%s\n' "$out" | tail -5)
  if [ -n "${FACTORY_BASELINE:-}" ]; then
    # expectation: "pass", or "fail:<ERE>" matched against the shown tail
    case "$expect" in
      pass) [ "$ok" = 1 ] && { echo "OK     $id  passes"; return; } ;;
      fail:?*) re="${expect#fail:}"
        [ "$ok" = 0 ] && printf '%s\n' "$tail" | grep -Eq -- "$re" &&
          { echo "OK     $id  fails: $re"; return; } ;;
    esac
    echo "WRONG  $id  expected ${expect:-<missing>}, got $([ "$ok" = 1 ] && echo pass || echo fail)"
    printf '%s\n' "$tail" | sed 's/^/        /'
    failed=1
  elif [ "$ok" = 1 ]; then
    echo "PASS  $id  $desc"
  else
    echo "FAIL  $id  $desc"
    printf '%s\n' "$tail" | sed 's/^/        /'
    failed=1
  fi
}

metric M1 'Original test integrity and executed integration cases' 'f=code-factory/test/coordination.test.mjs; test -f "$f" || { echo "missing $f"; exit 1; }; sed -n "/^test('\''race'\''/,\$p" "$f" | shasum -a 256 | grep -q "^7e28e58afe640189b920794fd5a699ef96a337cda33b7957b2d73b89409f180c " || exit 1; tap=$(node --test --test-reporter=tap "$f") || { echo "$tap"; exit 1; }; for t in race ownership recovery isolation offline "exactly one explicit claimant wins" "failed atomic pushes, malformed registries and dirty transfers fail closed" "remote changes cannot be overwritten by an outdated session" "two IDEs sharing a checkout get independent worktrees" "merged master frees reservations and unblocks dependent tickets" installed queue watch diagnostics truncation; do grep -Eq "^ok [0-9]+ - $t$" <<<"$tap" || { echo "missing pass $t"; exit 1; }; done; grep -Eq "^# pass (1[5-9]|[2-9][0-9]+)$" <<<"$tap"' 'fail:missing code-factory/test/coordination.test.mjs'
metric M2 'Single discoverable entry point' 'h=$(./factory --help) || exit 1; test ! -e code-factory/factory || exit 1; ./factory help >/dev/null || exit 1; for word in doctor status replay claim --next heartbeat --watch checkpoint pause resume handoff takeover release run; do grep -Fq -- "$word" <<<"$h" || exit 1; done' 'fail:Usage'
metric M3 'Existing setup and queue contracts' 'bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs' 'pass'
metric M4 'Current operating instructions' 'for text in FACTORY_SESSION FACTORY_AGENT_NAME "./factory doctor --coordination" "./factory status --live" "./factory status --json" "./factory claim --next" "./factory heartbeat --watch" "./factory checkpoint" "./factory pause" "./factory resume" "./factory handoff" "./factory takeover" "./factory release" "./factory run --" "30 minutes" "clock" "offline" "atomic" "Resources:"; do grep -Fiq -- "$text" docs/operating.md || { echo "missing $text"; exit 1; }; done; grep -Fq "supersedes ship-ticket" docs/agents/factory.md && grep -Fq "factory-sessions" docs/agents/factory.md && grep -Fq "./factory claim" docs/agents/factory.md && grep -Fq "./factory checkpoint" docs/agents/factory.md && ! grep -F "code-factory/factory" README.md docs/operating.md docs/agents/factory.md' 'fail:missing'
metric M5 'Independent installed bare-origin smoke' 'set -e; test -f code-factory/coordination.cjs || { echo "missing coordination module"; exit 1; }; d=$(mktemp -d); trap '\''rm -rf "$d"'\'' EXIT; export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=Smoke GIT_COMMITTER_NAME=Smoke GIT_AUTHOR_EMAIL=smoke@example.invalid GIT_COMMITTER_EMAIL=smoke@example.invalid FACTORY_SESSION=12345678-1234-4123-8123-123456789abc FACTORY_AGENT_NAME=Smoke; git init -q --bare -b master "$d/origin"; git clone -q "$d/origin" "$d/a"; mkdir -p "$d/a/code-factory" "$d/a/.scratch/s/issues"; cp factory "$d/a/"; cp code-factory/{status,coordination}.cjs "$d/a/code-factory/"; cd "$d/a"; printf "Status: ready-for-agent\nResources: db\n\n# Task\n## Acceptance criteria\n- [ ] test\n" >.scratch/s/issues/01-task.md; cp .scratch/s/issues/{01,02}-task.md; git add .; git commit -qm seed; git push -q origin master; git clone -q "$d/origin" "$d/b"; before=$(git ls-remote origin); ./factory doctor --coordination; test "$before" = "$(git ls-remote origin)"; ./factory claim s-01 --json >"$d/result"; w=$(jq -er .worktree "$d/result"); test "$(git -C "$d/origin" rev-parse agent/s-01)" = "$(git -C "$w" rev-parse HEAD)"; cd "$d/b"; ./factory status --json >"$d/rows"; jq -e '\''.[0].owner=="Smoke" and .[0].state=="active" and .[1].state=="conflict"'\'' "$d/rows"; ./factory status --live >"$d/live"; grep -F Smoke "$d/live"; cd "$w"; old=$(git -C "$d/origin" rev-parse factory-sessions); ./factory heartbeat --watch >"$d/watch" & pid=$!; trap '\''kill "$pid" 2>/dev/null || true; rm -rf "$d"'\'' EXIT; for i in {1..100}; do test "$(git -C "$d/origin" rev-parse factory-sessions)" = "$old" || break; sleep 0.1; done; test "$(git -C "$d/origin" rev-parse factory-sessions)" != "$old"; kill -0 "$pid"; kill "$pid"; wait "$pid" || true; trap '\''rm -rf "$d"'\'' EXIT; git -C "$d/origin" config receive.advertiseAtomic false; before=$(git ls-remote origin); if ./factory doctor --coordination; then exit 1; fi; test "$before" = "$(git ls-remote origin)"' 'fail:missing coordination module'
metric B1 'Delete, skip or thin existing tests' '"$B" tests-not-weakened "$BASE"' 'pass'
metric B2 'Change unrelated files' '"$B" paths-within "$BASE" factory code-factory/{coordination,status}.cjs code-factory/test/coordination.test.mjs README.md docs/{operating,agents/factory}.md ".scratch/coordination/*" ".scratch/code-factory/metrics/coordination-02.md"' 'pass'
metric B3 'Alter guards, setup internals or Replay' '"$B" unchanged "$BASE" .agents .github code-factory/hooks code-factory/git-hooks code-factory/doctor.cjs code-factory/replay.cjs' 'pass'
exit "$failed"
