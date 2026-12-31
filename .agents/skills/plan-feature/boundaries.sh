#!/usr/bin/env bash
# Boundary checks ("must not") for a plan's success.sh. A done-criterion with
# no boundary invites gaming, e.g. deleting tests to make "tests pass".
# Run inside the repo. <base> is the ref the slice is measured against
# (origin/master, or the slice below in a stack). Exit 0 pass, 1 fail, 2 misuse.
#
#   boundaries.sh tests-not-weakened <base>        no deleted test files, no fewer
#                                                  active tests, no new skips
#   boundaries.sh paths-within <base> <glob>...    every changed file matches a glob
#                                                  (* also matches across /)
#   boundaries.sh unchanged <base> <path>...       these paths are untouched
set -u

TEST_RE='(^|/)(test|tests|__tests__)/|\.(test|spec)\.[cm]?[jt]sx?$'
ACTIVE_RE='(^|[^A-Za-z0-9_.])(it|test)(\.(only|each|concurrent))?[[:space:]]*\('
SKIP_RE='(^|[^A-Za-z0-9_])(xit|xtest|xdescribe)[[:space:]]*\(|\.(skip|todo)[[:space:]]*\('

fail() { echo "boundary failed: $*" >&2; exit 1; }
usage() { sed -n '2,13p' "$0" >&2; exit 2; }

# Tracked changes against base (committed or not), plus untracked files.
changed_files() { { git diff --name-only "$1"; git ls-files -o --exclude-standard; } | sort -u; }

count_base() { # base regex
  local f n=0 c
  while IFS= read -r f; do
    c=$(git show "$1:$f" 2>/dev/null | grep -Eo "$2" | wc -l)
    n=$((n + c))
  done < <(git ls-tree -r --name-only "$1" | grep -E "$TEST_RE")
  echo "$n"
}

count_now() { # regex
  local f n=0 c
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    c=$(grep -Eo "$1" "$f" | wc -l)
    n=$((n + c))
  done < <(git ls-files --cached --others --exclude-standard | grep -E "$TEST_RE")
  echo "$n"
}

cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not in a git repo" >&2; exit 2; }
cmd="${1:-}"; base="${2:-}"
[ -n "$cmd" ] && [ -n "$base" ] || usage
git rev-parse -q --verify "$base^{commit}" >/dev/null || { echo "unknown base: $base" >&2; exit 2; }
shift 2

case "$cmd" in
  tests-not-weakened)
    deleted=$(git diff -M --name-only --diff-filter=D "$base" | grep -E "$TEST_RE")
    [ -z "$deleted" ] || fail "test files deleted: $(echo $deleted)"
    a0=$(count_base "$base" "$ACTIVE_RE"); a1=$(count_now "$ACTIVE_RE")
    [ "$a1" -ge "$a0" ] || fail "active tests dropped from $a0 to $a1"
    s0=$(count_base "$base" "$SKIP_RE"); s1=$(count_now "$SKIP_RE")
    [ "$s1" -le "$s0" ] || fail "skipped/todo tests rose from $s0 to $s1"
    ;;
  paths-within)
    [ $# -gt 0 ] || usage
    outside=""
    while IFS= read -r f; do
      ok=0
      for g in "$@"; do [[ "$f" == $g ]] && { ok=1; break; }; done
      [ "$ok" = 1 ] || outside="$outside $f"
    done < <(changed_files "$base")
    [ -z "$outside" ] || fail "changed outside the plan's paths:$outside"
    ;;
  unchanged)
    [ $# -gt 0 ] || usage
    git diff --quiet "$base" -- "$@" || fail "changed: $(git diff --name-only "$base" -- "$@" | tr '\n' ' ')"
    extra=$(git ls-files -o --exclude-standard -- "$@")
    [ -z "$extra" ] || fail "added: $(echo $extra)"
    ;;
  *) usage ;;
esac
exit 0
