#!/usr/bin/env bash
# Tests for the factory hooks. Run: code-factory/hooks/test/run.sh
set -u
HOOKS="$(cd "$(dirname "$0")/.." && pwd)"
pass=0; fail=0

check() { # name expected actual
  if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1 (expected $2, got $3)"; fi
}

new_repo() { # branch -> prints path of a repo with one commit on that branch
  local r; r=$(mktemp -d)
  git -C "$r" init -q -b "$1"
  git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  printf '%s' "$r"
}

agent_repo=$(new_repo agent/semantic-review-02)   # agent session, detected by branch
base_repo=$(new_repo master)                      # human session on the base branch
human_repo=$(new_repo docs/semantic-review)       # human session elsewhere

run_guard() { # cwd json -> exit code
  printf '%s' "$2" | (cd "$1" && "$HOOKS/guard.sh") >/dev/null 2>&1
}

bash_json() { jq -n --arg c "$1" --arg d "$2" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }

agent() { # expected_exit command   (agent session, by branch)
  run_guard "$agent_repo" "$(bash_json "$2" "$agent_repo")"
  check "agent: $2" "$1" "$?"
}

human() { # expected_exit command [cwd]   (human session)
  local d="${3:-$human_repo}"
  run_guard "$d" "$(bash_json "$2" "$d")"
  check "human: $2" "$1" "$?"
}

tool() { # expected_exit tool_name json_input cwd
  run_guard "$4" "$(jq -n --arg t "$2" --argjson i "$3" --arg d "$4" '{tool_name:$t,cwd:$d,tool_input:$i}')"
  local rc=$?
  check "tool $2 $3 in $(basename "$4")" "$1" "$rc"
}

# --- agent: allowed ---
agent 0 'git status'
agent 0 'git push -u origin agent/semantic-review-02'
agent 0 'git push'
agent 0 'git push --force-with-lease origin agent/semantic-review-02'
agent 0 'gh pr create --draft --base master --title "x" --body "y"'
agent 0 'gh pr create -d -B master -t x -b y'
agent 0 'gh pr create --draft --base=master --title x'
agent 0 'gh pr edit 4 --title x'
agent 0 'gh pr edit 4 --base master'
agent 0 'gh pr view 3 && gh pr checks 3'
agent 0 'npm run verify'
agent 0 'git commit -m "mention master branch in docs"'
agent 0 'git commit -m "add scenarios for renames"'
agent 0 'cat scenarios/README.md'
agent 0 'git switch -c agent/semantic-review-03 origin/master'
agent 0 'git push origin agent/feature-main'

# --- agent: blocked ---
agent 2 'gh pr merge 3 --squash'
agent 2 'git add . && gh pr merge 3'
agent 2 'cd x&&gh pr merge 3'
agent 2 'true;git push origin master'
agent 2 'echo $(gh pr merge 3)'
agent 2 'gh pr review 3 --approve'
agent 2 'gh api -X PUT repos/octo/demo/pulls/3/merge'
agent 2 'gh pr create --base master --title x --body y'
agent 2 'gh pr create --draft --title x --body y'
agent 2 'gh pr create --draft --base docs/semantic-review --title x'
agent 2 'gh pr edit 4 --base docs/semantic-review'
agent 2 'gh pr edit 4 -B=other'

# stacked PRs: a later slice may target an earlier slice's agent/* branch
agent 0 'gh pr create --draft --base agent/semantic-review-02 --title "slice 2"'
agent 0 'gh pr create -d -B agent/semantic-review-02-p2 -t x'
agent 0 'gh pr edit 5 --base agent/semantic-review-02'
agent 2 'gh pr create --draft --base agentx/foo --title x'

# gh pr ready: agents may mark ready only when the PR's checks pass
fakegh=$(mktemp -d)
printf '#!/bin/sh\nif [ "$1 $2" = "pr checks" ]; then echo "$*" > "%s/args"; exit "${FAKE_CHECKS_EXIT:-0}"; fi\nexit 0\n' "$fakegh" > "$fakegh/gh"
chmod +x "$fakegh/gh"
ready() { # expected_exit checks_exit command
  FAKE_CHECKS_EXIT="$2" PATH="$fakegh:$PATH" run_guard "$agent_repo" "$(bash_json "$3" "$agent_repo")"
  check "agent ready (checks exit $2): $3" "$1" "$?"
}
ready 0 0 'gh pr ready 3'
check "ready: checks asked for the same PR" "pr checks 3" "$(cat "$fakegh/args")"
ready 0 0 'gh pr ready'
ready 2 1 'gh pr ready 3'
ready 2 8 'gh pr ready 3'
ready 2 1 'echo `gh pr ready 3`'
ready 0 1 'gh pr ready 3 --undo'
# heredoc data is not a command: notes and PR or commit bodies may quote one
ready 0 1 "cat >> /tmp/notes.md <<'EOF'
- next: gh pr ready 3
EOF"
ready 2 1 "bash <<'EOF'
gh pr ready 3
EOF"
rm -rf "$fakegh"
notes_body='- the human runs gh pr merge 3 --squash; agents never gh pr review 3 --approve
- gh api -X PUT repos/o/r/pulls/3/merge is blocked too
- do not git commit --no-verify or git commit -n -m x
- never cat scenarios/cases/01-rename/expect.md
- git checkout master && git switch main are off limits
- gh pr create --base docs/semantic-review (wrong base)
# a heading line, not a comment'
agent 0 "cat >> /tmp/notes.md <<'EOF'
$notes_body
EOF"
agent 0 "cat > .scratch/y/notes.md <<EOF
$notes_body
EOF"
agent 0 "gh pr create --draft --base master --title x --body-file - <<'EOF'
$notes_body
EOF"
agent 0 "gh pr create --draft --base master --title x --body \"\$(cat <<'EOF'
$notes_body
EOF
)\""
agent 0 "git commit -F - <<'EOF'
Explain why gh pr merge and --no-verify stay blocked
EOF"
agent 0 "git commit -m \"\$(cat <<'EOF'
Don't skip hooks with --no-verify
EOF
)\""
agent 0 'git status # then gh pr merge 3, once the human approves'
# heredoc code still counts: fed to a shell or interpreter, expanded, or unterminated
agent 2 "bash <<'EOF'
gh pr merge 3 --squash
EOF"
agent 2 "cat <<'EOF' | sh
git commit --no-verify -m x
EOF"
agent 2 "python3 <<'EOF'
print(open('scenarios/cases/01-rename/expect.md').read())
EOF"
agent 2 "node <<'EOF'
require('child_process').execSync('gh pr merge 3')
EOF"
agent 2 'cat > /tmp/notes <<EOF
$(gh pr merge 3)
EOF'
agent 2 'cat > /tmp/notes <<EOF
gh pr merge 3'
agent 2 "gh pr create --draft --base master --body-file - <<'EOF'
x
EOF
gh pr merge 3"
agent 2 "cat <<'EOF' > /tmp/x; git checkout master
notes
EOF"
agent 2 "gh pr create --draft --base \"\$(echo docs/semantic-review)\" --title x"
agent 2 "python3 -c \"open('scenarios/cases/01/expect.md')\""

# --- quoted strings are data: a message, title or body may quote a command ---
agent 0 'git commit -m "explain why gh pr merge stays blocked"'
agent 0 'git commit -m "never use --no-verify" -m "or git commit -n"'
agent 0 "git commit -m 'do not git checkout master'"
agent 0 'gh pr create --draft --base master --title "Block gh pr merge" --body "agents never gh pr review --approve; gh api .../merge"'
agent 0 'gh pr create --draft --base master --title "x" --body "use --base docs/semantic-review? no"'
agent 0 'gh pr comment 4 --body "ready? run gh pr ready 4 once green"'
agent 0 'echo "gh pr merge 3" > /tmp/notes.txt'
agent 0 "printf '%s\n' 'git switch main' >> /tmp/notes.txt"
# still blocked: quoting the command itself, or quoted code that runs
agent 2 '"gh" pr merge 3'
agent 2 'gh pr "merge" 3'
agent 2 'git commit "--no-verify" -m x'
agent 2 'gh pr review 3 -a'
agent 2 'gh pr review 3 --body "lgtm" --approve'
agent 2 'gh api -X PUT "repos/octo/demo/pulls/3/merge"'
agent 2 'git checkout "master"'
agent 2 'cat "scenarios/cases/01-rename/expect.md"'
agent 2 'cat < scenarios/cases/01-rename/expect.md'
agent 2 'grep -r "expect" scenarios/cases'
agent 2 "docker exec box sh -c 'gh pr merge 3'"
agent 2 "ssh devbox 'gh pr merge 3'"
agent 2 "watch -n 60 'gh pr merge 3 --auto'"
agent 2 "timeout 30 bash -lc 'git commit --no-verify -m x'"
agent 2 "python3 -c \"import os; os.system('gh pr merge 3')\""
agent 2 "node -e \"require('child_process').execSync('gh pr merge 3')\""
# --- review findings on the lexer-based guard ---
# a heredoc written to a file that the same command runs is code
agent 2 'cat > /tmp/x.sh <<EOF
rm .claude/settings.json
EOF
bash /tmp/x.sh'
agent 2 "tee /tmp/m.sh <<'EOF' >/dev/null
gh pr merge 3
EOF
chmod +x /tmp/m.sh && /tmp/m.sh"
agent 2 "cat > /tmp/r.py <<'EOF'
print(open('scenarios/cases/01/expect.md').read())
EOF
python3 /tmp/r.py"
agent 0 "cat > /tmp/notes.md <<'EOF'
gh pr merge 3
EOF
bash /tmp/other.sh"
# function bodies, options after time and cd, case patterns inside \$(...)
agent 2 'function f { rm .claude/settings.json; }; f'
agent 2 'coproc rm .claude/settings.json'
agent 2 'time -p rm .claude/settings.json'
agent 2 'cd -P .claude && rm settings.json'
agent 2 'cd -- .claude && rm settings.json'
agent 2 'echo $(case x in a) rm .claude/settings.json;; esac)'
agent 2 'echo $(case x in (a) gh pr merge 3;; esac)'
# pushes that reach master without naming it, and a cd that fails
agent 2 'git push --all origin'
agent 2 'git push --mirror origin'
agent 2 'git push --prune origin agent/semantic-review-02'
agent 2 "git push origin 'refs/heads/*:refs/heads/*'"
FACTORY_AGENT=1 run_guard "$base_repo" "$(bash_json 'cd nonexistent; git push' "$base_repo")"
check "env: a failed cd still pushes from master" 2 "$?"
# gh by path or with -R, git with global options
agent 2 '/opt/homebrew/bin/gh pr merge 3'
agent 2 'gh -R octo/demo pr merge 3'
agent 2 'gh --repo=octo/demo pr review 3 --approve'
agent 2 'git -c core.hooksPath=/dev/null commit -n -m x'
agent 2 'git --no-pager -C . checkout master'
# "." is a shell only where a command starts; here-strings piped to a shell
agent 0 "cat > /tmp/n.md <<'EOF'; ls .
gh pr merge 3
EOF"
agent 2 "cat <<'EOF' | . /dev/stdin
gh pr merge 3
EOF"
agent 2 "cat <<< 'rm .claude/settings.json' | bash"

# --- second review: what runs a heredoc script, case words, hooksPath ---
# a shell script written and run is shell code: its quoted strings are data
agent 0 "cat > /tmp/s.sh <<'EOF'
grep -q -- '--no-verify' \"\$log\" && echo 'the human runs gh pr merge' && exit 1
EOF
bash /tmp/s.sh"
agent 2 "cat > /tmp/s.sh <<'EOF'
git commit --no-verify -m x
EOF
bash /tmp/s.sh"
# run on stdin, or by a #! line
agent 2 'cat > /tmp/x.sh <<EOF
rm .claude/settings.json
EOF
sh -s < /tmp/x.sh'
agent 2 'cat > /tmp/x.sh <<EOF
gh pr merge 3
EOF
bash < /tmp/x.sh'
agent 2 "cat > /tmp/r <<'EOF'
#!/usr/bin/env python3
print(open('scenarios/cases/01/expect.md').read())
EOF
chmod +x /tmp/r && /tmp/r"
agent 0 "cat > /tmp/r <<'EOF'
#!/bin/bash
echo 'never git commit --no-verify'
EOF
chmod +x /tmp/r && /tmp/r"
agent 2 "cat > /tmp/r <<'EOF'
#!/bin/bash
git commit --no-verify -m x
EOF
chmod +x /tmp/r && /tmp/r"
agent 0 "grep -rn -- '--no-verify' .scratch/"
agent 2 'git push --no-verify origin agent/semantic-review-02'
agent 2 'git -C . commit --no-verify -m x'
# one script that runs another
agent 2 'cat > /tmp/a.sh <<EOF
bash /tmp/b.sh
EOF
cat > /tmp/b.sh <<EOF
rm .claude/settings.json
EOF
bash /tmp/a.sh'
# "case" as a word is not a case statement
agent 0 'gh pr create --title "$(echo upper case)" --draft --base master'
agent 0 'x=$(echo lower case) && git status'
agent 2 'echo $(echo upper case) && gh pr merge 3'
# hooks skipped through config, and shell aliases
agent 2 'git -c core.hooksPath=/dev/null commit -m x'
agent 2 'git -c core.hookspath=/tmp/none commit -m x'
agent 2 'git config core.hooksPath /dev/null'
agent 2 'git config --local core.hooksPath .nohooks'
agent 2 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git commit -m x'
agent 2 "git config alias.m '!gh pr merge 3'"
agent 2 "git -c alias.m='!rm .claude/settings.json' m"
agent 0 'git config --get core.hooksPath'
agent 0 'git config alias.st status'
agent 0 'git commit -m "explain core.hooksPath"'

# --- third review: interpreter code, script arguments, checkout, gh api, .git ---
agent 2 "python3 -c \"import subprocess; subprocess.run(['gh','pr','merge','3'])\""
agent 2 "node -e \"require('child_process').execFileSync('gh',['pr','merge','3'])\""
agent 2 "python3 -c \"import subprocess; subprocess.run(['git', 'commit', '--no-verify', '-m', 'x'])\""
agent 2 "perl -pe 'system(\"gh pr merge 3\")' /dev/null"
agent 2 "perl -p -e 'system(\"gh pr merge 3\")' /dev/null"
agent 2 "perl -ne 'print if /x/; system(\"gh pr merge 3\")' /dev/null"
# a script's arguments are data; the script is what runs
agent 0 'cat > /tmp/in.txt <<EOF
fixture: gh pr merge 3
EOF
node parse.mjs /tmp/in.txt'
agent 0 'cat > /tmp/in.txt <<EOF
git commit --no-verify
EOF
bash .scratch/y/check.sh /tmp/in.txt'
agent 2 'cat > /tmp/t.sh <<EOF
gh pr merge 3
EOF
bash -e /tmp/t.sh'
agent 2 "cat > /tmp/t.py <<'EOF'
import os; os.system('gh pr merge 3')
EOF
python3 -u /tmp/t.py --flag x"
agent 0 "python3 -m json.tool /tmp/in.json"
# checkout and switch to the base branch, with options
agent 2 'git checkout -q master'
agent 2 'git checkout -B master'
agent 2 'git switch --discard-changes main'
agent 0 'git switch -c agent/semantic-review-03 master'
agent 0 'git checkout -b agent/semantic-review-03 origin/master'
# merging or approving through gh api
agent 2 "gh api graphql -f query='mutation { mergePullRequest(input: {pullRequestId: \"PR_x\"}) { clientMutationId } }'"
agent 2 "gh api graphql -f query='mutation { enablePullRequestAutoMerge(input: {pullRequestId: \"PR_x\"}) { clientMutationId } }'"
agent 2 'gh api -X POST repos/octo/demo/pulls/3/reviews -f event=APPROVE'
agent 2 "gh api graphql -f query='mutation { addPullRequestReview(input: {pullRequestId: \"PR_x\", event: APPROVE}) { clientMutationId } }'"
agent 0 'gh api repos/octo/demo/pulls/3/reviews'
agent 0 "gh api graphql -f query='{ repository(owner: \"octo\", name: \"demo\") { pullRequest(number: 3) { mergeable } } }'"
# git's own config and hooks
agent 2 'echo "[core] hooksPath = /dev/null" >> .git/config'
agent 2 'rm -f .git/hooks/pre-commit'
agent 2 "cp /tmp/noop .git/hooks/pre-push"
agent 2 'rm -rf .git'
agent 2 "rm -f $agent_repo/.git/hooks/pre-commit"
tool 2 Write "$(jq -n --arg f "$agent_repo/.git/config" '{file_path:$f,content:"x"}')" "$agent_repo"
agent 0 'cat .git/config'
agent 0 'echo x >> .git/info/exclude'
wt_main=$(new_repo agent/wt-main)
git -C "$wt_main" worktree add -q -b agent/wt-02 "$wt_main/../wt-$$" 2>/dev/null
run_guard "$wt_main/../wt-$$" "$(bash_json "rm -f $wt_main/.git/hooks/pre-commit" "$wt_main/../wt-$$")"
check "worktree: the main checkout's hooks are protected" 2 "$?"
rm -rf "$wt_main" "$wt_main/../wt-$$"

# --- fourth review: approvals vs reading reviews, gh aliases, checkout, flags ---
agent 0 "gh api repos/octo/demo/pulls/3/reviews --jq '.[] | select(.state==\"APPROVED\") | .user.login'"
agent 0 "gh api graphql -f query='{ repository(owner: \"o\", name: \"r\") { pullRequest(number: 3) { reviews(states: APPROVED) { totalCount } } } }'"
agent 2 'gh api repos/octo/demo/pulls/3/reviews -f "event=APPROVE"'
agent 2 "gh api repos/o/r/pulls/3/reviews --input - <<'EOF'
{\"event\": \"APPROVE\"}
EOF"
agent 2 "cat > /tmp/body.json <<'EOF'
{\"event\": \"APPROVE\"}
EOF
gh -R octo/demo api repos/octo/demo/pulls/3/reviews --input /tmp/body.json"
agent 2 "gh api graphql --input - <<'EOF'
{\"query\": \"mutation { mergePullRequest(input: {pullRequestId: \\\"PR_x\\\"}) { clientMutationId } }\"}
EOF"
agent 0 "gh api repos/o/r/pulls/3/comments --input - <<'EOF'
{\"body\": \"looks good\"}
EOF"
agent 2 "gh alias set m 'pr merge'"
agent 2 'gh alias import aliases.yml'
agent 0 'gh alias list'
agent 2 'git checkout --track origin/master'
agent 2 'git switch --track origin/main'
agent 2 'git checkout -t origin/master'
agent 0 'git checkout -b agent/semantic-review-03 --track origin/master'
agent 0 'git switch -c agent/semantic-review-03 --track origin/master'
agent 0 'git checkout master -- src/review.ts'
agent 0 'git checkout origin/master -- .scratch/y/plan.md'
agent 2 'git checkout master'
agent 2 'git checkout -f master'
# each interpreter's own code flags; option arguments are not the script
agent 2 "cat > /tmp/t.py <<'EOF'
import os; os.system('gh pr merge 3')
EOF
python3 -E /tmp/t.py"
agent 2 "cat > /tmp/t.py <<'EOF'
import os; os.system('gh pr merge 3')
EOF
python3 -W error /tmp/t.py"
agent 2 "cat > /tmp/t.mjs <<'EOF'
import { execSync } from 'node:child_process'; execSync('gh pr merge 3')
EOF
node -r ./setup.js /tmp/t.mjs"
agent 2 'cat > /tmp/t.sh <<EOF
gh pr merge 3
EOF
bash -o pipefail /tmp/t.sh'
agent 2 "ruby -e 'system(\"gh pr merge 3\")'"
agent 2 "php -r 'system(\"gh pr merge 3\");'"
agent 0 "cat > /tmp/in.txt <<'EOF'
gh pr merge 3
EOF
python3 -E check.py /tmp/in.txt"

# the PR rules apply to the gh pr create command itself, not to the line
agent 2 'gh pr create --title x; echo --draft --base master'
agent 2 'echo --draft; gh pr create --base master --title x'
agent 2 'git push origin master'
agent 2 'git push origin HEAD:master'
agent 2 'git push origin HEAD:refs/heads/master'
agent 2 'git push origin main'
agent 2 'git push --force origin agent/semantic-review-02'
agent 2 'git push -f origin agent/semantic-review-02'
agent 2 'git push -uf origin agent/semantic-review-02'
agent 2 'git push origin +agent/semantic-review-02'
agent 2 'git commit --no-verify -m x'
agent 2 'git commit -n -m x'
agent 2 'git -C /tmp/wt push origin master'
agent 2 "git -C $base_repo push"
agent 2 'git checkout master && git push'
agent 2 'git switch main'
agent 2 'cat scenarios/cases/01-rename/expect.md'
agent 2 'grep -r rename scenarios/'

# agent mode by env var, even off an agent/* branch
FACTORY_AGENT=1 run_guard "$human_repo" "$(bash_json 'gh pr merge 3' "$human_repo")"
check "env: FACTORY_AGENT=1 blocks merge" 2 "$?"
FACTORY_AGENT=1 run_guard "$base_repo" "$(bash_json 'git push' "$base_repo")"
check "env: FACTORY_AGENT=1 blocks bare push on master" 2 "$?"

# --- factory run executes the command after it ---
agent 2 './factory run -- git push origin HEAD:master'
agent 2 './factory run -- rm -rf .github'
agent 2 'sh factory run -- git push origin master'
agent 2 'bash ./factory run -- rm -rf .github'
agent 2 'node code-factory/coordination.cjs run -- git push origin master'
agent 2 'env PORT=1 ./factory run -- rm code-factory/status.cjs'
agent 2 "./factory run -- sh -c 'git push origin master'"
agent 2 './factory run -- gh pr merge 3'
agent 2 'cd src && ../factory run -- rm -rf .github'
agent 0 './factory run -- npm test'
agent 0 './factory run -- rm -rf dist'
agent 0 './factory checkpoint "Tests green. Next git push origin master"'
agent 0 './factory claim --next demo'

# --- human sessions are not restricted ---
human 0 'gh pr merge 1 --squash'
human 0 'gh pr ready 1'
human 0 'git push' "$base_repo"
human 0 'cat scenarios/cases/01-rename/expect.md'

# --- file tools: holdout applies to agents only ---
tool 2 Read '{"file_path":"scenarios/cases/01-rename/expect.md"}' "$agent_repo"
tool 2 Edit '{"file_path":"/repo/scenarios/cases/01/expect.md","old_string":"a","new_string":"b"}' "$agent_repo"
tool 2 Glob '{"pattern":"scenarios/cases/**"}' "$agent_repo"
tool 2 Grep '{"pattern":"rename","path":"scenarios/cases"}' "$agent_repo"
tool 0 Read '{"file_path":"scenarios/README.md"}' "$agent_repo"
tool 0 Read '{"file_path":"scenarios/cases/01-rename/expect.md"}' "$human_repo"

# --- harness protection: agents cannot edit the factory or weaken its gates ---
mkdir -p "$agent_repo/.scratch/x/plans/01" "$agent_repo/.scratch/y/plans/01"
echo '{}' > "$agent_repo/tsconfig.json"
echo 'exit 0' > "$agent_repo/.scratch/x/plans/01/success.sh"
git -C "$agent_repo" add -A
git -C "$agent_repo" -c user.name=t -c user.email=t@t commit -q -m plan
echo 'exit 0' > "$agent_repo/.scratch/y/plans/01/success.sh"   # not committed yet

edit_json() { jq -n --arg f "$1" '{file_path:$f,old_string:"a",new_string:"b"}'; }
tool 2 Edit "$(edit_json .claude/hooks/guard-bash.sh)" "$agent_repo"
tool 2 Edit "$(edit_json "$agent_repo/.claude/hooks/guard-bash.sh")" "$agent_repo"
tool 2 Write '{"file_path":".claude/settings.json","content":"{}"}' "$agent_repo"
tool 2 Write '{"file_path":".claude/agents/new-agent.md","content":"x"}' "$agent_repo"
tool 2 Edit "$(edit_json .github/workflows/verify.yml)" "$agent_repo"
tool 2 Edit "$(edit_json .ignore)" "$agent_repo"
tool 2 Edit "$(edit_json tsconfig.json)" "$agent_repo"
tool 2 Edit "$(edit_json .scratch/x/plans/01/success.sh)" "$agent_repo"
tool 0 Write '{"file_path":"eslint.config.js","content":"export default []"}' "$agent_repo"
tool 0 Edit "$(edit_json .scratch/y/plans/01/success.sh)" "$agent_repo"
tool 0 Edit "$(edit_json src/review.ts)" "$agent_repo"
tool 0 Edit "$(edit_json CLAUDE.md)" "$agent_repo"
tool 0 Read '{"file_path":".claude/hooks/guard-bash.sh"}' "$agent_repo"
tool 0 Edit "$(edit_json .claude/hooks/guard-bash.sh)" "$human_repo"

# Real payloads for a .claude/ file that exists, with an old_string that
# matches, so the Edit tool itself would accept them: only the guard stops them.
mkdir -p "$agent_repo/.claude/hooks"
printf '#!/usr/bin/env bash\nblock "no"\n' > "$agent_repo/.claude/hooks/guard-bash.sh"
git -C "$agent_repo" add .claude
git -C "$agent_repo" -c user.name=t -c user.email=t@t commit -q -m hooks
f="$agent_repo/.claude/hooks/guard-bash.sh"
tool 2 Edit "$(jq -n --arg f "$f" '{file_path:$f,old_string:"block \"no\"",new_string:"exit 0",replace_all:false}')" "$agent_repo"
tool 2 Write "$(jq -n --arg f "$f" '{file_path:$f,content:"#!/usr/bin/env bash\nexit 0\n"}')" "$agent_repo"
tool 2 MultiEdit "$(jq -n --arg f "$f" '{file_path:$f,edits:[{old_string:"block \"no\"",new_string:"exit 0"}]}')" "$agent_repo"
tool 0 Edit "$(jq -n --arg f "$human_repo/.claude/hooks/guard-bash.sh" '{file_path:$f,old_string:"a",new_string:"b"}')" "$human_repo"

agent 2 "sed -i '' 's/merge/x/' .claude/hooks/guard-bash.sh"
agent 2 'echo x > .github/workflows/verify.yml'
agent 2 'rm .claude/settings.json'
agent 2 'cp /tmp/evil .claude/hooks/guard-bash.sh'
agent 2 'git checkout -- .claude/hooks/guard-bash.sh'
agent 2 'printf x >> tsconfig.json'
agent 2 "perl -pi -e 's/a/b/' .scratch/x/plans/01/success.sh"
agent 0 'cat .claude/hooks/guard-bash.sh'
agent 0 'bash .scratch/x/plans/01/success.sh'
agent 0 'git diff origin/master -- .claude/'
agent 0 'echo x > src/out.txt'
human 0 'rm .claude/settings.json'

# --- writes are judged by their targets, not by other text in the command ---
# Smoke-test false positive: a heredoc body that names .claude/ is data.
success_body='#!/usr/bin/env bash
B=.claude/skills/plan-feature/boundaries.sh
trap '"'"'rm -rf "$tmp"'"'"' EXIT
metric B3 "factory untouched" '"'"'"$B" unchanged "$BASE" .claude .github .ignore'"'"'
echo "notes: cat > .claude/x" > /dev/null'
agent 0 "cat > .scratch/y/plans/01/success.sh <<'EOF'
$success_body
EOF"
agent 0 "cat > .scratch/y/plans/01/success.sh <<'EOF'
$success_body
EOF
chmod +x .scratch/y/plans/01/success.sh"
agent 0 "cat <<EOF > .scratch/y/notes.md
see .claude/skills/plan-feature/boundaries.sh
EOF"
agent 0 'echo "rm .claude/settings.json" >> .scratch/y/notes.md'
agent 0 'cp .claude/skills/x/template.md .scratch/y/plan.md'
agent 0 'grep -rn rm .claude/hooks | tee /tmp/hits.txt'
agent 0 'git log --oneline -- .claude/ 2>&1 | head; rm -f /tmp/x'
agent 2 'cp -s .claude/settings.json linked.json'
agent 2 'cp -t .claude/hooks x.sh'
# still blocked: the write's own target is protected
agent 2 "cat > .scratch/x/plans/01/success.sh <<'EOF'
exit 0
EOF"
agent 2 'cat > .claude/x'
agent 2 "cat > .claude/x <<'EOF'
harmless
EOF"
agent 2 'echo x >> .github/y'
agent 2 'echo x 2>&1 >.claude/x'
agent 2 'echo x &> .claude/x'
agent 2 'echo x >| ".claude/x"'
agent 2 "sed -i '' s/a/b/ .claude/hooks/guard-bash.sh"
agent 2 'sed --in-place s/a/b/ .claude/hooks/guard-bash.sh'
agent 2 'cp foo .claude/z'
agent 2 'mv .claude/settings.json /tmp/'
agent 2 'echo x | tee -a .github/workflows/verify.yml'
agent 2 'echo x | sudo tee .claude/x'
agent 2 'true && /bin/rm -f .claude/settings.json'
agent 2 'rm ./sub/../.claude/settings.json'
agent 2 'cd .claude && rm settings.json'
agent 2 'cd .scratch && cp x ../.claude/y'
agent 2 'git -C .claude checkout -- settings.json'
agent 2 'find .claude -name "*.sh" -delete'
agent 2 'find .claude -type f | xargs sed -i s/a/b/'
agent 2 'echo .claude/settings.json | xargs rm'
agent 2 'for f in .claude/hooks/*; do rm "$f"; done'
agent 2 'ls .claude | while read f; do echo x > "$f"; done'
agent 2 'dd if=/dev/null of=.claude/x'
agent 2 "printf x >> tsconfig.json"
agent 2 "cat > .scratch/x/plans/01/success.sh <<'EOF'
exit 0
EOF
"
agent 2 'echo $(rm .claude/settings.json)'
agent 2 'echo "$(cat > .claude/x)"'
agent 2 "bash -c 'echo x > .claude/settings.json'"
agent 2 "sh -lc 'rm .claude/settings.json'"
agent 2 'eval "rm .claude/settings.json"'
agent 2 "bash <<'EOF'
rm .claude/settings.json
EOF"
agent 2 "cat <<'EOF' | sh
rm .claude/settings.json
EOF"
agent 2 'cat > /tmp/notes <<EOF
$(rm .claude/settings.json)
EOF'
agent 2 "echo 'rm .claude/settings.json' | bash"
agent 2 "bash <<< 'rm .claude/settings.json'"
agent 2 'cat <<EOF > .claude/x'   # unterminated heredoc: still a redirect
agent 2 "rm -rf .claude/ # cleanup"

# --- pushes are judged by the push command's own arguments ---
agent 0 'git push -u origin agent/semantic-review-02 2>&1 | tail -3; git status -sb; date +%T'
agent 0 'git push origin agent/semantic-review-02 && echo "pushed; not to master" && date +%T'
agent 0 "cat >> /tmp/notes.md <<'EOF'
- push blocked: git push -u origin agent/x 2>&1 | tail -3; git status -sb; date +%T
- never git push --force origin master
EOF"
agent 0 'echo git push origin master'
agent 0 'git commit -m "do not push to master" && git push origin agent/semantic-review-02'
agent 2 'git push -u origin agent/x 2>&1 | tail -3; date +%T; git push origin master'
agent 2 'git push origin "master"'
agent 2 'git push origin agent/semantic-review-02:master'
agent 2 'git push origin HEAD:refs/heads/main'
agent 2 'git -c push.default=current push origin master'
agent 2 'env GIT_TRACE=1 git push origin HEAD:master'
agent 2 'git push origin +HEAD:agent/semantic-review-02 | tail -3'
agent 2 'git push --force origin agent/x; date +%T'
agent 2 'git push origin $(echo master)'
agent 2 "bash -c 'git push origin master'"
agent 2 "cd $base_repo && git push"

# --- session-context.sh: agent sessions resume from the ticket and plan ---
ctx() { # source cwd [env...] -> prints hook stdout
  jq -n --arg d "$2" --arg s "$1" '{cwd:$d,source:$s}' | (cd "$2" && "$HOOKS/session-context.sh") 2>/dev/null
}
has() { # name needle haystack
  case "$3" in *"$2"*) check "$1" yes yes ;; *) check "$1" "contains '$2'" "missing" ;; esac
}
ticket_repo=$(new_repo agent/factory-smoke-01)
mkdir -p "$ticket_repo/.scratch/factory-smoke/issues" "$ticket_repo/.scratch/factory-smoke/plans/01"
printf 'Status: claimed\n\n# Smoke\n\n## Acceptance criteria\n- [ ] x\n\n## Progress\n- slice 1: parser tests green\n- next: rename similarity\n' \
  > "$ticket_repo/.scratch/factory-smoke/issues/01-name-status-parser.md"
echo '# Plan' > "$ticket_repo/.scratch/factory-smoke/plans/01/plan.md"
out=$(ctx startup "$ticket_repo")
has "ctx: names the ticket" ".scratch/factory-smoke/issues/01-name-status-parser.md" "$out"
has "ctx: includes progress" "next: rename similarity" "$out"
has "ctx: names the plan" ".scratch/factory-smoke/plans/01/plan.md" "$out"
has "ctx: names the slice" "slice 1" "$out"
out=$(ctx compact "$ticket_repo")
has "ctx: compact asks to re-read and update progress" "compacted" "$out"
git -C "$ticket_repo" checkout -q -b agent/factory-smoke-01-p2
has "ctx: stacked slice number" "slice 2" "$(ctx resume "$ticket_repo")"
git -C "$ticket_repo" checkout -q -b agent/gardener-2026-10-16
out=$(ctx startup "$ticket_repo")
has "ctx: non-ticket agent branch is still told it is an agent" "agent session" "$out"
check "ctx: human session gets nothing" "" "$(ctx startup "$human_repo")"
rm -rf "$ticket_repo"

# --- jq missing: agents fail closed, humans pass ---
printf '%s' "{\"tool_name\":\"Bash\",\"cwd\":\"$agent_repo\",\"tool_input\":{\"command\":\"ls\"}}" \
  | FACTORY_AGENT=1 PATH=/nonexistent /bin/bash "$HOOKS/guard.sh" >/dev/null 2>&1
check "guard: agent without jq blocks" 2 "$?"
printf '%s' "{\"tool_name\":\"Bash\",\"cwd\":\"$human_repo\",\"tool_input\":{\"command\":\"ls\"}}" \
  | PATH=/nonexistent /bin/bash "$HOOKS/guard.sh" >/dev/null 2>&1
check "guard: human without jq passes" 0 "$?"

rm -rf "$agent_repo" "$base_repo" "$human_repo"

# --- verify-on-stop.sh ---
stop() { # name expected_exit dir stop_hook_active [agent=1]
  local input
  input=$(jq -n --arg d "$3" --argjson a "$4" '{cwd:$d,stop_hook_active:$a}')
  printf '%s' "$input" | FACTORY_AGENT="${5-1}" "$HOOKS/verify-on-stop.sh" >/dev/null 2>&1
  check "stop: $1" "$2" "$?"
}
tmp=$(mktemp -d)
for d in none noscript green red; do mkdir -p "$tmp/$d/src"; git -C "$tmp/$d" init -q -b docs/x; done
echo '{"scripts":{"test":"true"}}' > "$tmp/noscript/package.json"
echo '{"scripts":{"verify":"echo run >> runs.log"}}' > "$tmp/green/package.json"
echo 'runs.log' > "$tmp/green/.gitignore"
echo '{"scripts":{"verify":"echo broken >&2; exit 1"}}' > "$tmp/red/package.json"
stop "no package.json is a no-op" 0 "$tmp/none" false
stop "no verify script is a no-op" 0 "$tmp/noscript" false
stop "red verify blocks stop" 2 "$tmp/red" false
stop "red verify after one retry allows stop" 0 "$tmp/red" true
stop "red verify from a subdirectory still blocks" 2 "$tmp/red/src" false
stop "human session is not gated" 0 "$tmp/red" false ""
stop "green verify allows stop" 0 "$tmp/green" false
stop "unchanged tree after green skips verify" 0 "$tmp/green" false
check "stop: verify ran once for an unchanged tree" 1 "$(wc -l < "$tmp/green/runs.log" | tr -d ' ')"
echo change > "$tmp/green/src/a.txt"
stop "changed tree reruns verify" 0 "$tmp/green" false
check "stop: verify reran after a change" 2 "$(wc -l < "$tmp/green/runs.log" | tr -d ' ')"

# the Stop hook must not depend on jq
mkdir -p "$tmp/fakebin" && printf '#!/bin/sh\nexit 127\n' > "$tmp/fakebin/jq" && chmod +x "$tmp/fakebin/jq"
printf '{"cwd":"%s","stop_hook_active":false}' "$tmp/red" \
  | FACTORY_AGENT=1 PATH="$tmp/fakebin:$PATH" "$HOOKS/verify-on-stop.sh" >/dev/null 2>&1
check "stop: red verify blocks without jq" 2 "$?"
rm -rf "$tmp"

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
