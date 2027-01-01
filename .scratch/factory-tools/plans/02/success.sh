#!/usr/bin/env bash
# Success metrics for factory-tools #02, generated from plan.md.
# Frozen at the plan commit: any later edit must be justified in the PR body
# under "Success metrics changed after planning".
#
#   success.sh                     exit 0 only when every metric passes
#   FACTORY_BASELINE=1 success.sh  exit 0 only when every metric matches its
#                                  baseline expectation (the 4th argument)
cd "$(git rev-parse --show-toplevel)" || exit 1
BASE="${FACTORY_BASE:-origin/maintenance/factory-tools}"   # the slice below, for a stacked slice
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

metric M1 'Fixtures' 'node --test code-factory/test/status.test.cjs' 'fail:status.test.cjs'
metric M2 'Usage' 'grep -F "./factory status" README.md || { echo undocumented; exit 1; }' 'fail:undocumented'
metric M3 'Regression' 'bash code-factory/test/doctor.sh && code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && env -u FACTORY_BASELINE .agents/skills/plan-feature/test/run.sh' 'pass'
metric M4 'Independent offline queue' 'set -e; d=$(mktemp -d); trap "rm -rf \"$d\"" EXIT; cp -R factory code-factory "$d"; cd "$d"; git init -q -b master; git init -q --bare origin.git; git remote add origin "$PWD/origin.git"; mkdir -p .scratch/x/issues; for i in 01 02 03 04 05 06 07; do s=ready-for-agent; p=src; b=""; case $i in 02) b=01;; 03) p=src/lib;; 04) s=ready-for-human;; 05) s=resolved;; 06) p=src2;; 07) p="";; esac; printf "Status: %s\nPaths: %s\nBlocked by: %s\n# X\n## Acceptance criteria\n- [ ] X\n" "$s" "$p" "$b" >".scratch/x/issues/$i-x.md"; done; git add -f .scratch; git -c user.name=Fixture -c user.email=test@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture; git push -q origin HEAD:master HEAD:agent/x-03; printf "%s\n" "#!/bin/sh" "test \"\$1 \$2\" = \"pr list\" || { touch bad; exit 2; }" "touch called" "cat pr.json" >gh; chmod +x gh; printf "%s\n" "[{\"number\":3,\"headRefName\":\"agent/x-03\",\"headRefOid\":\"0000000000000000000000000000000000000001\",\"statusCheckRollup\":[{\"__typename\":\"CheckRun\",\"name\":\"ci\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\"}]}]" >pr.json; git show-ref >refs; git ls-remote origin >remote; git worktree list --porcelain >trees; PATH="$PWD:$PATH" ./factory status >out; test -f called; test ! -e bad; grep -Ei "^x-01 +ready.*overlap.*x-03" out; grep -Ei "^x-02 +blocked.*x-01" out; grep -Ei "^x-03 +claimed.*(pr|checks).*unknown" out; grep -Ei "^x-04 +waiting for human" out; grep -Ei "^x-05 +resolved" out; grep -Ei "^x-06 +ready" out; if grep -Ei "^x-06 .*overlap" out; then exit 1; fi; grep -Ei "^x-07 +ready.*scope unknown" out; git diff --exit-code HEAD -- .scratch; test -z "$(git ls-files --others -- .scratch)"; git show-ref >after; cmp refs after; git ls-remote origin >after; cmp remote after; git worktree list --porcelain >after; cmp trees after' 'fail:Usage'
metric B1 'Weaken tests' '"$B" tests-not-weakened "$BASE"' 'pass'
metric B2 'Expand scope' '"$B" paths-within "$BASE" factory README.md code-factory/status.cjs code-factory/test/status.test.cjs ".scratch/factory-tools/issues/02-status.md" ".scratch/factory-tools/plans/02/*" ".scratch/code-factory/metrics/factory-tools-02.md"' 'pass'
metric B3 'Alter Doctor or coordination CLI' '"$B" unchanged "$BASE" code-factory/doctor.cjs code-factory/test/doctor.sh code-factory/factory' 'pass'
exit "$failed"
