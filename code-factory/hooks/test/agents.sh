#!/usr/bin/env bash
# Tests that every supported agent's wiring reaches the factory hooks: each
# agent's own config is read, and the command in it is run with a payload in
# that agent's format. Also the git hooks. Run: code-factory/hooks/test/agents.sh
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
pass=0; fail=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1 (expected $2, got $3)"; fi
}
tmp=$(mktemp -d); tmp=$(cd "$tmp" && pwd -P); trap 'rm -rf "$tmp"' EXIT
unset FACTORY_AGENT

# A checkout with the factory installed, on an agent branch, with a failing
# verify; and the same one on an ordinary branch.
g() { git -C "$1" -c user.name=t -c user.email=t@t "${@:2}"; }
A="$tmp/agent repo"; H="$tmp/human"   # the space checks the quoting
mkdir -p "$A/.scratch/x/issues" "$A/src"
for p in .agents .claude .codex .cursor .gemini .github code-factory .ignore; do cp -R "$ROOT/$p" "$A/"; done
printf 'Status: claimed\n\n## Progress\n- next: the parser\n' > "$A/.scratch/x/issues/01-t.md"
echo '{"scripts":{"verify":"echo broken-build; exit 1"}}' > "$A/package.json"
echo '{}' > "$A/tsconfig.json"
g "$A" init -q -b agent/x-01; g "$A" add -A; g "$A" commit -qm init
cp -R "$A" "$H"; g "$H" checkout -q -b docs/x

# hook <agent> <event> <dir> <json>: run the configured command; sets OUT ERR RC.
hook() {
  local cmd
  case "$1" in
    claude) cmd=$(jq -r ".hooks.$2[0].hooks[0].command" "$3/.claude/settings.json") ;;
    codex) cmd=$(jq -r ".hooks.$2[0].hooks[0].command" "$3/.codex/hooks.json") ;;
    cursor) cmd=$(jq -r ".hooks.$2[0].command" "$3/.cursor/hooks.json") ;;
    gemini) cmd=$(jq -r ".hooks.$2[0].hooks[0].command" "$3/.gemini/settings.json") ;;
  esac
  OUT=$(cd "$3" && printf '%s' "$4" | CLAUDE_PROJECT_DIR="$3" GEMINI_PROJECT_DIR="$3" bash -c "$cmd" 2>"$tmp/err"); RC=$?
  ERR=$(cat "$tmp/err")
}

# verdict <agent>: how that agent would read the result.
verdict() {
  case "$1" in
    claude|codex) case "$RC" in 0) echo allow ;; 2) [ -n "$ERR" ] && echo block || echo silent-block ;; *) echo "error-$RC" ;; esac ;;
    cursor) [ "$RC" = 0 ] && printf '%s' "$OUT" | jq -r 'if .permission == "deny" and (.agent_message | length) > 0 then "block" elif .permission == "allow" then "allow" else "bad" end' ;;
    gemini) [ "$RC" = 0 ] && printf '%s' "$OUT" | jq -r 'if .decision == "deny" and (.reason | length) > 0 then "block" elif . == {} then "allow" else "bad" end' ;;
  esac
}
before() { case "$1" in claude|codex) echo PreToolUse ;; cursor) echo preToolUse ;; gemini) echo BeforeTool ;; esac; }

# call <agent> <expected> <tool> <tool_input json> [dir]
call() {
  local d="${5:-$A}"
  hook "$1" "$(before "$1")" "$d" "$(jq -n --arg t "$3" --argjson i "$4" --arg d "$d" '{tool_name:$t,tool_input:$i,cwd:$d}')"
  check "$1 $3 $4 in ${d##*/}" "$2" "$(verdict "$1")"
}
patch() { jq -n --arg c "*** Begin Patch
$1
*** End Patch" '{command:$c}'; }

for a in claude:Bash codex:Bash cursor:Shell gemini:run_shell_command; do
  t=${a#*:}; a=${a%%:*}
  call $a allow $t '{"command":"git status"}'
  call $a block $t '{"command":"gh pr merge 3"}'
  call $a block $t '{"command":"git push origin master"}'
  call $a block $t '{"command":"rm -rf code-factory"}'
  call $a allow $t '{"command":"gh pr merge 3"}' "$H"
done
call codex block Bash '{"command":["bash","-lc","gh pr merge 3"]}'
call codex allow Bash '{"command":["bash","-lc","git status"]}'

# File tools, by each agent's own names.
call claude block Edit '{"file_path":".claude/settings.json","old_string":"a","new_string":"b"}'
call claude allow Edit '{"file_path":"src/a.ts","old_string":"a","new_string":"see scenarios/cases"}'
call codex block apply_patch "$(patch '*** Update File: src/a.ts
@@
-a
+b
*** Update File: code-factory/hooks/guard.sh
@@
-a
+b')"
call codex block apply_patch "$(patch '*** Delete File: tsconfig.json')"
call codex block apply_patch "$(patch '*** Update File: src/a.ts
*** Move to: .codex/hooks.json')"
call codex allow apply_patch "$(patch '*** Add File: src/a.ts
+const x = 1')"
call codex block apply_patch '{"command":"not a patch"}'
call cursor block Write '{"file_path":".cursor/hooks.json","content":"{}"}'
call cursor block Write "$(jq -n --arg p "$A/.github/workflows/verify.yml" '{path:$p,contents:""}')"
call cursor block Delete '{"path":"code-factory/hooks/guard.sh"}'
call cursor allow Write '{"file_path":"src/a.ts","content":"x"}'
call cursor block Read '{"file_path":"scenarios/cases/01/expect.md"}'
call cursor allow Read '{"file_path":"code-factory/hooks/guard.sh"}'
call cursor allow Task '{"description":"plan","prompt":"read code-factory/roles/planner.md"}'
call cursor allow Shell "$(jq -n --arg d "$A/src" '{command:"ls",working_directory:$d}')"
call cursor block Shell "$(jq -n --arg d "$A/code-factory" '{command:"rm hooks/guard.sh",working_directory:$d}')"
call gemini block write_file '{"file_path":".gemini/settings.json","content":"{}"}'
call gemini block replace '{"file_path":"tsconfig.json","old_string":"a","new_string":"b"}'
call gemini allow replace '{"file_path":"src/a.ts","old_string":"a","new_string":"b"}'
call gemini block read_many_files '{"include":["src/**","scenarios/cases/**"]}'
call gemini allow read_file '{"file_path":".gemini/settings.json"}'
call gemini block run_shell_command '{"command":"rm guard.sh","dir_path":"code-factory/hooks"}'
# MCP tools: a write is a write, a read is a read.
call codex block mcp__fs__write_file '{"path":".github/workflows/verify.yml","content":""}'
call codex allow mcp__fs__read_file '{"path":".github/workflows/verify.yml"}'
call codex block mcp__fs__move_file '{"source":"src/a","destination":".agents/skills/a"}'

# An unreadable payload: agents are blocked, not waved through.
for a in claude codex cursor gemini; do
  hook $a "$(before $a)" "$A" 'not json'; check "$a garbage payload" block "$(verdict $a)"
done

# Stop: a red verify sends the agent back once, then lets it hand over.
stop_json() { jq -n --arg d "$A" --argjson a "$1" '{cwd:$d,stop_hook_active:$a}'; }
for a in claude codex; do
  hook $a Stop "$A" "$(stop_json false)"; check "$a red verify" block "$(verdict $a)"
  check "$a stdout is empty" "" "$OUT"
  hook $a Stop "$A" "$(stop_json true)"; check "$a second stop" allow "$(verdict $a)"
done
hook gemini AfterAgent "$A" "$(stop_json false)"; check "gemini red verify" block "$(verdict gemini)"
hook gemini AfterAgent "$A" "$(stop_json true)"; check "gemini second stop" allow "$(verdict gemini)"
cur() { jq -n --arg d "$A" --arg s "$1" --argjson n "$2" '{workspace_roots:[$d],status:$s,loop_count:$n}'; }
hook cursor stop "$A" "$(cur completed 0)"
check "cursor red verify" true "$(printf '%s' "$OUT" | jq '.followup_message | contains("broken-build")')"
hook cursor stop "$A" "$(cur completed 1)"; check "cursor second stop" '{}' "$OUT"
hook cursor stop "$A" "$(cur aborted 0)"; check "cursor aborted run" '{}' "$OUT"

# Session start: the ticket's progress reaches each agent; humans get nothing.
ctx() { # agent event filter
  hook $1 $2 "$A" "$(jq -n --arg d "$A" '{cwd:$d,workspace_roots:[$d],source:"startup"}')"
  case "$(printf '%s' "$OUT" | eval "$3")" in *"next: the parser"*) check "$1 context" y y ;; *) check "$1 context" progress "$OUT" ;; esac
}
ctx claude SessionStart cat
ctx codex SessionStart cat
ctx cursor sessionStart "jq -r .additional_context"
ctx gemini SessionStart "jq -r .hookSpecificOutput.additionalContext"
hook cursor sessionStart "$H" '{}'; check "cursor human context" '{}' "$OUT"
hook codex SessionStart "$H" '{}'; check "codex human context" '' "$OUT"

# Git hooks, for any agent.
try() { "$@" >/dev/null 2>&1; echo $?; }
git init -q --bare "$tmp/origin"
for r in "$A" "$H"; do g "$r" config core.hooksPath code-factory/git-hooks; g "$r" remote add origin "$tmp/origin"; done
echo x > "$A/src/a.ts"; g "$A" add -A
check "git: ordinary commit" 0 "$(try g "$A" commit -m ok)"
echo '#' >> "$A/code-factory/hooks/guard.sh"; g "$A" add -A
check "git: factory edit refused" 1 "$(try g "$A" commit -m bad)"
g "$A" reset -q --hard
g "$A" rm -q tsconfig.json; check "git: deleting a gate refused" 1 "$(try g "$A" commit -m bad)"
g "$A" reset -q --hard
g "$A" mv .ignore ignore.txt; check "git: moving a gate refused" 1 "$(try g "$A" commit -m bad)"
g "$A" reset -q --hard
echo 'export default []' > "$A/eslint.config.js"; g "$A" add -A
check "git: a new lint config is fine" 0 "$(try g "$A" commit -m lint)"
echo '// off' >> "$A/eslint.config.js"; g "$A" add -A
check "git: weakening it is not" 1 "$(try g "$A" commit -m bad)"
g "$A" reset -q --hard
check "git: push to master refused" 1 "$(try g "$A" push origin HEAD:master)"
check "git: push own branch" 0 "$(try g "$A" push origin agent/x-01)"
echo '#' >> "$H/code-factory/hooks/guard.sh"; g "$H" add -A
check "git: human may edit the factory" 0 "$(try g "$H" commit -m ok)"
check "git: human may push master" 0 "$(try g "$H" push -f origin HEAD:master)"

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
