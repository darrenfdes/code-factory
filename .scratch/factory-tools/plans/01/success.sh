#!/usr/bin/env bash
# Success metrics for factory-tools #01, generated from plan.md.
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

metric M1 'Fixtures' 'bash code-factory/test/doctor.sh' 'fail:doctor.sh: No such file'
metric M2 'Package-free checkout' 'out=$(./factory doctor 2>&1); rc=$?; echo "$out"; test "$rc" = 1 && grep -F package.json <<<"$out" && grep -F "MANUAL Codex" <<<"$out" && grep -F "/hooks" <<<"$out"' 'fail:./factory: No such file'
metric M3 'Usage' 'grep -F "./factory doctor" README.md || { echo missing-usage; exit 1; }' 'fail:missing-usage'
metric M4 'Regression' 'code-factory/hooks/test/run.sh && code-factory/hooks/test/agents.sh && env -u FACTORY_BASELINE .agents/skills/plan-feature/test/run.sh' 'pass'
metric M5 'Independent healthy, broken-wiring and failing-verification smoke test' 'set -e; if ! test -x ./factory; then echo missing-executable-factory; exit 1; fi; d=$(mktemp -d); trap "rm -rf -- \"$d\"" EXIT; cp -R factory code-factory .claude .codex .cursor .gemini "$d/"; cd "$d"; mkdir bin; printf "#!/bin/sh\nexit 0\n" >bin/gh; chmod +x bin/gh; export PATH="$PWD/bin:$PATH" npm_config_offline=true; git init -q -b master; git -c user.name=Doctor -c user.email=doctor@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture --allow-empty; jq -n --arg v "echo ran >>marker" "{scripts:{verify:\$v}}" >package.json; ./factory doctor >out 2>&1 || { cat out; exit 1; }; test "$(cat marker)" = ran; grep -F "MANUAL Codex" out; cp .codex/hooks.json saved; jq "del(.hooks.Stop)" saved >.codex/hooks.json; rc=0; ./factory doctor >out 2>&1 || rc=$?; test "$rc" = 1; grep -E "^FAIL .*Codex.*Stop" out; mv saved .codex/hooks.json; echo doctor-verify-sentinel >diagnostic; jq -n --arg v "echo failed >>marker && cat diagnostic >&2 && exit 7" "{scripts:{verify:\$v}}" >package.json; : >marker; rc=0; ./factory doctor >out 2>&1 || rc=$?; test "$rc" = 1; test "$(cat marker)" = failed; grep -F doctor-verify-sentinel out' 'fail:missing-executable-factory'
metric B1 'Weaken tests' '.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"' 'pass'
metric B2 'Expand scope' '.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" "factory" "code-factory/doctor.cjs" "code-factory/test/doctor.sh" "README.md" ".scratch/factory-tools/*" ".scratch/code-factory/metrics/factory-tools-01.md"' 'pass'
metric B3 'Alter wiring or gates' '.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks .agents .claude .codex .cursor .gemini .github package.json' 'pass'
exit "$failed"
