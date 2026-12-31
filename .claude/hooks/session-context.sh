#!/usr/bin/env bash
# SessionStart hook (startup, resume, clear, compact): give an agent session
# its ticket, progress and plan, so a new, cloud, or compacted session picks
# up where the last one stopped. Prints nothing for human-driven sessions.
# Stdout becomes context for the session. Always exits 0.
. "${0%/*}/factory-lib.sh"

input=$(cat)
dir=$(json_str "$input" cwd)
dir="${dir:-${CLAUDE_PROJECT_DIR:-$PWD}}"
cd "$dir" 2>/dev/null || exit 0
top=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$top"
is_agent . || exit 0
source=$(json_str "$input" source)
branch=$(current_branch .)

echo "Factory agent session on branch '$branch'. Rules: docs/agents/factory.md."

if [[ "$branch" =~ ^agent/(.+)-([0-9]{2})(-p([0-9]+))?$ ]]; then
  effort="${BASH_REMATCH[1]}"; nn="${BASH_REMATCH[2]}"; slice="${BASH_REMATCH[4]:-1}"
  ticket=$(ls ".scratch/$effort/issues/$nn-"*.md 2>/dev/null | head -1)
  plan=".scratch/$effort/plans/$nn/plan.md"
  echo "Ticket: ${ticket:-not found under .scratch/$effort/issues/}. Working on slice $slice."
  if [ -f "$plan" ]; then
    echo "Final plan: $plan (success metrics: .scratch/$effort/plans/$nn/success.sh)."
  else
    echo "No final plan yet at $plan: run /plan-feature before implementing."
  fi
  if [ -n "$ticket" ]; then
    echo "Ticket ## Progress (resume from here):"
    sed -n '/^## Progress/,/^## /{/^## /d;p;}' "$ticket" | sed '/^[[:space:]]*$/d' | tail -40
  fi
fi

if [ "$source" = "compact" ]; then
  echo "Context was just compacted. Re-read the plan and the ticket's ## Progress, then add one line to ## Progress saying where you are before continuing."
fi
exit 0
