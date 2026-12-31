#!/usr/bin/env bash
# Tests for boundaries.sh and success-template.sh.
# Run: .agents/skills/plan-feature/test/run.sh
set -u
D="$(cd "$(dirname "$0")/.." && pwd)"
B="$D/boundaries.sh"
pass=0; fail=0

check() { # name expected_exit actual_exit
  if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1 (expected exit $2, got $3)"; fi
}

# A repo whose base commit has two tests, a source file, and package.json.
fresh() {
  local r; r=$(mktemp -d)
  git -C "$r" init -q -b master
  mkdir -p "$r/src" "$r/test"
  printf "test('a', () => {})\nit('b', () => {})\n" > "$r/test/a.test.mjs"
  printf "test('c', () => {})\n" > "$r/src/c.spec.ts"
  echo 'export const x = 1' > "$r/src/x.ts"
  echo '{"scripts":{"verify":"node --test"}}' > "$r/package.json"
  git -C "$r" add -A
  git -C "$r" -c user.name=t -c user.email=t@t commit -q -m base
  git -C "$r" branch -q base
  printf '%s' "$r"
}

run() { (cd "$1" && shift && "$B" "$@") >/dev/null 2>&1; }

# tests-not-weakened
r=$(fresh)
run "$r" tests-not-weakened base; check "clean tree passes" 0 $?
printf "test('d', () => {})\n" >> "$r/test/a.test.mjs"
run "$r" tests-not-weakened base; check "adding a test passes" 0 $?
printf "test('e', () => {})\n" > "$r/test/new.test.mjs"
run "$r" tests-not-weakened base; check "new untracked test file passes" 0 $?
rm -rf "$r"

r=$(fresh); rm "$r/src/c.spec.ts"
run "$r" tests-not-weakened base; check "deleted test file fails" 1 $?
rm -rf "$r"

r=$(fresh); printf "test('a', () => {})\n" > "$r/test/a.test.mjs"
run "$r" tests-not-weakened base; check "fewer tests fails" 1 $?
rm -rf "$r"

r=$(fresh); printf "test('a', () => {})\nit.skip('b', () => {})\n" > "$r/test/a.test.mjs"
run "$r" tests-not-weakened base; check "skipping a test fails" 1 $?
rm -rf "$r"

r=$(fresh); git -C "$r" rm -q src/c.spec.ts && git -C "$r" -c user.name=t -c user.email=t@t commit -q -m drop
run "$r" tests-not-weakened base; check "committed test deletion fails" 1 $?
rm -rf "$r"

# paths-within
r=$(fresh); echo 'export const y = 2' > "$r/src/y.ts"; echo x >> "$r/src/x.ts"
run "$r" paths-within base 'src/*' 'test/*'; check "changes inside allowed globs pass" 0 $?
echo '{}' > "$r/other.json"
run "$r" paths-within base 'src/*' 'test/*'; check "untracked file outside globs fails" 1 $?
rm -rf "$r"

r=$(fresh); echo '{"scripts":{"verify":"true"}}' > "$r/package.json"
run "$r" paths-within base 'src/*'; check "tracked change outside globs fails" 1 $?
# unchanged
run "$r" unchanged base package.json; check "changed protected path fails" 1 $?
run "$r" unchanged base src/x.ts test; check "untouched paths pass" 0 $?
rm -rf "$r"

run /tmp nonsense base; check "unknown subcommand fails" 2 $?

# success-template.sh: a success.sh built from the template, with the metric
# lines given on stdin inserted above its boundaries, run in a fixture repo.
S=$(mktemp -d)
mk() {
  cat > "$S/metrics"
  awk -v f="$S/metrics" '/^# Boundaries/ { while ((getline l < f) > 0) print l } { print }' \
    "$D/success-template.sh" > "$S/success.sh"
}
succ() { (cd "$r" && FACTORY_BASE=base bash "$S/success.sh") > "$S/out" 2>&1; }
base() { (cd "$r" && FACTORY_BASE=base FACTORY_BASELINE=1 bash "$S/success.sh") > "$S/out" 2>&1; }
r=$(fresh); mkdir -p "$r/.agents/skills/plan-feature"; cp "$B" "$r/.agents/skills/plan-feature/"

mk <<'M'
metric E1 "variables are exported" 'test "$BASE" = base && test -x "$B"' pass
M
succ; check "BASE and B reach metric commands" 0 $?
base; check "baseline: expected pass that passes" 0 $?

mk <<'M'
metric F1 "fails with a reason" 'for i in 1 2 3 4 5 6; do echo noise; done; echo "checks: missing x"; exit 1' 'fail:missing x'
M
succ; check "a failing metric fails success.sh" 1 $?
grep -q 'checks: missing x' "$S/out"; check "a failure shows its last line" 0 $?
base; check "baseline: fail with the expected reason" 0 $?

mk <<'M'
metric F2 "fails with another reason" 'echo "checks: missing y"; exit 1' 'fail:missing x'
M
base; check "baseline: wrong reason is caught" 1 $?

mk <<'M'
metric F3 "reason scrolls out of the tail" 'echo "missing x"; for i in 1 2 3 4 5; do echo "  at frame $i"; done; exit 1' 'fail:missing x'
M
base; check "baseline: reason outside the shown tail is caught" 1 $?

mk <<'M'
metric F4 "passes before any code" 'true' 'fail:missing'
M
base; check "baseline: expected fail that passes is caught" 1 $?

mk <<'M'
metric F5 "guard that fails" 'false' pass
M
base; check "baseline: expected pass that fails is caught" 1 $?

mk <<'M'
metric F6 "no expectation" 'false'
M
base; check "baseline: missing expectation is caught" 1 $?

mk <<'M'
metric F7 "empty reason" 'false' 'fail:'
M
base; check "baseline: fail with no reason is caught" 1 $?
rm -rf "$r" "$S"

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
