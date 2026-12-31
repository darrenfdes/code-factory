#!/usr/bin/env bash
# Success metrics for <effort> #<NN>, generated from plan.md.
# Frozen at the plan commit: any later edit must be justified in the PR body
# under "Success metrics changed after planning".
#
#   success.sh                     exit 0 only when every metric passes
#   FACTORY_BASELINE=1 success.sh  exit 0 only when every metric matches its
#                                  baseline expectation (the 4th argument)
cd "$(git rev-parse --show-toplevel)" || exit 1
BASE="${FACTORY_BASE:-origin/master}"   # the slice below, for a stacked slice
B=.claude/skills/plan-feature/boundaries.sh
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

# metric M1 "every input case is handled" 'node --test path/to/x.test.mjs' 'fail:Could not find'
# metric M2 "output agrees with an independent source on a fixture" 'bash path/to/reconcile.sh' 'fail:missing src/'

# Boundaries (must not): expected to pass before and after.
metric B1 "tests not deleted, skipped, or thinned" '"$B" tests-not-weakened "$BASE"' pass
# metric B2 "changes stay inside the planned paths" '"$B" paths-within "$BASE" "src/*" ".scratch/<effort>/*"' pass
# metric B3 "verify script untouched" '"$B" unchanged "$BASE" package.json' pass

exit "$failed"
