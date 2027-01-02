#!/usr/bin/env bash
# Success metrics for coordination #01, generated from plan.md.
# Frozen at the plan commit: any later edit must be justified in the PR body
# under "Success metrics changed after planning".
#
#   success.sh                     exit 0 only when every metric passes
#   FACTORY_BASELINE=1 success.sh  exit 0 only when every metric matches its
#                                  baseline expectation (the 4th argument)
cd "$(git rev-parse --show-toplevel)" || exit 1
BASE="${FACTORY_BASE:-87d7616}"   # the slice below, for a stacked slice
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

metric M1 integration 'tap=$(node --test --test-reporter=tap code-factory/test/coordination.test.mjs) && for t in race ownership recovery isolation offline; do grep -Eq "^ok [0-9]+ - $t$" <<<"$tap" || exit 1; done' fail:coordination.test.mjs
metric M2 executable './code-factory/factory --help' 'fail:No such file'
metric M3 workflow 'grep -F "supersedes ship-ticket" docs/agents/factory.md && grep -F "factory-sessions" docs/agents/factory.md && grep -F "factory claim" docs/operating.md || { echo missing; exit 1; }' fail:missing
metric B1 tests '"$B" tests-not-weakened "$BASE"' pass
metric B2 scope '"$B" paths-within "$BASE" code-factory/factory code-factory/test/coordination.test.mjs docs/agents/factory.md docs/operating.md README.md ".scratch/coordination/*"' pass
metric B3 guards '"$B" unchanged "$BASE" code-factory/hooks code-factory/git-hooks .github .agents' pass
exit "$failed"
