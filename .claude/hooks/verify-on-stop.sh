#!/usr/bin/env bash
# Stop hook: an agent may not finish while `npm run verify` is red.
# Applies only to agent sessions (see is_agent in factory-lib.sh).
# No-op until the project has a package.json with a "verify" script.
# Skips when nothing changed since the last green run.
# After one blocked stop (stop_hook_active), let the agent stop so it can hand
# the failure back instead of looping.
# Does not use jq, so the gate cannot silently fail open without it.
. "${0%/*}/factory-lib.sh"

input=$(cat)
dir=$(json_str "$input" cwd)
dir="${dir:-${CLAUDE_PROJECT_DIR:-$PWD}}"
cd "$dir" || exit 0
top=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$top"

is_agent . || exit 0
[ -f package.json ] || exit 0
grep -q '"verify"[[:space:]]*:' package.json || exit 0
printf '%s' "$input" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true' && exit 0

# Fingerprint of HEAD plus every uncommitted and untracked change.
stamp=""
if git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null); then
  stamp="$git_dir/factory-verified"
  key=$({ git rev-parse -q --verify HEAD; git diff HEAD 2>/dev/null; git ls-files -o --exclude-standard | git hash-object --stdin-paths; } | git hash-object --stdin)
  [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$key" ] && exit 0
fi

if ! out=$(npm run --silent verify 2>&1); then
  printf 'npm run verify is failing. Fix it before finishing, or record the failure in the ticket'"'"'s ## Progress and hand back.\n\n%s\n' "$(printf '%s' "$out" | tail -40)" >&2
  exit 2
fi
[ -n "$stamp" ] && printf '%s' "$key" > "$stamp"
exit 0
