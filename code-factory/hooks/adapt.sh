#!/usr/bin/env bash
# Runs a factory hook for an agent whose hooks answer in their own JSON.
#
#   adapt.sh <cursor|gemini> <guard|verify|context>
#
# The hooks themselves speak the plain contract: JSON on stdin, exit 2 with the
# reason on stderr to block, context on stdout. Claude Code and Codex use that
# contract directly and need no adapter.
here="$(cd "${0%/*}" && pwd)"
agent=$1 event=$2
input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
  # The guard and the verify gate handle a missing jq themselves; exit codes
  # still block, only the message is less tidy.
  case "$event" in
    guard) printf '%s' "$input" | "$here/guard.sh"; exit ;;
    verify) printf '%s' "$input" | "$here/verify-on-stop.sh"; exit ;;
    *) exit 0 ;;
  esac
fi

# Cursor names the project in workspace_roots, not cwd, on lifecycle events, and
# counts its follow-ups instead of flagging them.
if [ "$agent" = cursor ]; then
  norm=$(printf '%s' "$input" | jq -c '
    .cwd = (.cwd // .workspace_roots[0]? // "")
    | .stop_hook_active = ((.loop_count // 0) > 0)' 2>/dev/null) && input=$norm
  # A stopped or failed run is not a finished one.
  if [ "$event" = verify ]; then
    case "$(printf '%s' "$input" | jq -r '.status // "completed"' 2>/dev/null)" in
      aborted|error) echo '{}'; exit 0 ;;
    esac
  fi
fi

err=$(mktemp) || { echo "adapt.sh: mktemp failed" >&2; exit 2; }
trap 'rm -f "$err"' EXIT

case "$event" in
  guard)
    printf '%s' "$input" | "$here/guard.sh" >/dev/null 2>"$err"; rc=$?
    reason=$(cat "$err")
    if [ "$rc" -eq 0 ]; then
      case "$agent" in
        cursor) echo '{"permission":"allow"}' ;;
        *) echo '{}' ;;
      esac
      exit 0
    fi
    # Anything but success blocks: a guard that crashed has checked nothing.
    [ -n "$reason" ] || reason="Blocked by factory guard: the guard failed (exit $rc)"
    case "$agent" in
      cursor) jq -n --arg r "$reason" '{permission: "deny", user_message: $r, agent_message: $r}' ;;
      *) jq -n --arg r "$reason" '{decision: "deny", reason: $r}' ;;
    esac ;;
  verify)
    printf '%s' "$input" | "$here/verify-on-stop.sh" >/dev/null 2>"$err"; rc=$?
    if [ "$rc" -ne 2 ]; then echo '{}'; exit 0; fi
    case "$agent" in
      cursor) jq -n --rawfile r "$err" '{followup_message: $r}' ;;
      *) jq -n --rawfile r "$err" '{decision: "deny", reason: $r}' ;;
    esac ;;
  context)
    out=$(printf '%s' "$input" | "$here/session-context.sh" 2>/dev/null)
    if [ -z "$out" ]; then echo '{}'; exit 0; fi
    case "$agent" in
      cursor) jq -n --arg c "$out" '{additional_context: $c}' ;;
      *) jq -n --arg c "$out" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}' ;;
    esac ;;
  *) echo "adapt.sh: unknown event '$event'" >&2; exit 2 ;;
esac
exit 0
