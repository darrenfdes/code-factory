#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cp -R factory code-factory .claude .codex .cursor .gemini "$d/"
cd "$d"
mkdir bin
printf '#!/bin/sh\nexit 0\n' >bin/gh
chmod +x bin/gh
export PATH="$PWD/bin:$PATH" npm_config_offline=true
git init -q -b master
git -c user.name=Doctor -c user.email=doctor@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture --allow-empty
package() {
  jq -n --arg v "$1" '{scripts:{verify:$v}}' >package.json
}
doctor() {
  : >marker
  rc=0
  ./factory doctor >out 2>&1 || rc=$?
  if [[ $rc != "$1" || $(cat marker) != "$2" ]]; then cat out; exit 1; fi
}
expect() {
  grep -Eq "$1" out || { cat out; echo "Missing $1"; exit 1; }
}
package 'echo ran >>marker'
doctor 0 ran
expect '^PASS .*refs/heads/master'
lib=code-factory/hooks/factory-lib.sh
cp "$lib" original
base() {
  printf 'BASE_BRANCH="%s"\n' "$1" >"$lib"
}
git update-ref refs/remotes/origin/HEAD HEAD
base HEAD
doctor 1 ran
expect '^FAIL invalid base'
base master
cat >bin/git <<'GIT'
#!/bin/sh
case "$1" in
  check-ref-format) exit 0 ;;
  show-ref) echo git-error >&2; exit 128 ;;
  *) exit 2 ;;
esac
GIT
chmod +x bin/git
doctor 1 ran
expect 'git-error'
expect '^FAIL Git could not inspect'
rm bin/git
printf '#!/missing/interpreter\n' >bin/npm
chmod +x bin/npm
doctor 1 ''
expect '^FAIL .*npm run verify'
rm bin/npm
base topic
git branch topic
doctor 0 ran
expect '^PASS .*refs/heads/topic'
git update-ref refs/remotes/origin/topic HEAD
git branch -D topic
doctor 0 ran
expect '^PASS .*refs/remotes/origin/topic'
git tag only-tag
base only-tag
doctor 1 ran
expect '^FAIL .*only-tag.*fetch'
base 'bad name'
doctor 1 ran
expect '^FAIL .*invalid.*factory-lib'
cp original "$lib"
tools=(bash git jq gh node npm)
for missing in "${tools[@]}"; do
  mkdir restricted
  for tool in "${tools[@]}"; do
    if [[ $tool != "$missing" ]]; then ln -s "$(command -v "$tool")" "restricted/$tool"; fi
  done
  marker=ran
  case $missing in node|npm) marker='' ;; esac
  ln -s /bin/cat /bin/sh /bin/rm restricted/
  PATH="$PWD/restricted" doctor 1 "$marker"
  expect "^FAIL $missing.*install"
  case $missing in
    node) expect '^SKIP .*node' ;;
    bash|git) expect '^SKIP .*base' ;;
    npm) expect '^SKIP .*verify' ;;
    *) expect '^PASS .*refs/heads/master' ;;
  esac
  rm -r restricted
done
doctor 0 ran
for agent in 'Claude Code' Codex Cursor 'Gemini CLI'; do
  expect "^MANUAL $agent.*trust"
done
expect '^MANUAL Codex.*project.*/hooks.*three.*chang'
for event in PreToolUse Stop SessionStart; do
  expect "^PASS Codex $event"
done
rewrite() {
  jq "$2" "$1" >edited
  mv edited "$1"
}
cp .cursor/hooks.json clean
rewrite .cursor/hooks.json '.hooks.preToolUse[0].matcher="Bash"'
doctor 1 ran
expect '^FAIL Cursor preToolUse.*without a matcher'
mv clean .cursor/hooks.json
rewrite .claude/settings.json '.hooks.PreToolUse[0].matcher |= (split("|") | reverse | join("|")) | .hooks.Stop += [{hooks:[{type:"command",command:"touch unwanted"}]}]'
doctor 0 ran
test ! -e unwanted
for dir in .claude .cursor .gemini; do mv "$dir" "saved$dir"; done
doctor 0 ran
expect '^SKIP Claude Code.*installed'
expect '^SKIP Cursor'
expect '^SKIP Gemini CLI'
for dir in .claude .cursor .gemini; do mv "saved$dir" "$dir"; done
mv .codex/hooks.json saved
echo '{' >.cursor/hooks.json
rewrite .claude/settings.json '.hooks.PreToolUse[0].matcher="Bash"'
rewrite .gemini/settings.json '.hooks.BeforeTool[0].matcher="Read" | .hooks.AfterAgent[0].hooks[0].command |= sub("verify";"context")'
doctor 1 ran
expect '^FAIL .*Codex.*hooks.json'
expect '^FAIL .*Cursor.*hooks.json'
expect '^FAIL .*Claude Code.*PreToolUse.*matcher'
expect '^FAIL .*Gemini CLI.*BeforeTool.*matcher'
expect '^FAIL .*Gemini CLI.*AfterAgent.*gemini verify'
mv saved .codex/hooks.json
rewrite .codex/hooks.json '.hooks.PreToolUse[0].matcher="Bash" | .hooks.Stop[0].hooks[0].type="prompt" | .hooks.SessionStart[0].hooks[0].command="touch unwanted"'
echo '{"hooks":{"stop":[{"command":"code-factory/hooks/adapt.sh cursor guard"}]}}' >.cursor/hooks.json
chmod -x code-factory/hooks/{adapt,guard,verify-on-stop}.sh
doctor 1 ran
test ! -e unwanted
expect '^FAIL Codex PreToolUse.*matcher'
expect '^FAIL Codex Stop'
expect '^FAIL Codex SessionStart'
expect '^FAIL Cursor stop.*cursor verify'
for target in guard verify-on-stop adapt; do
  expect "^FAIL .*$target.sh.*chmod"
done
rm package.json
doctor 1 ''
expect '^FAIL .*package.json'
for value in '{' '[]' 'null' '{}' '{"scripts":{"verify":42}}' '{"scripts":{"verify":"  "}}'; do
  echo "$value" >package.json
  doctor 1 ''
  expect '^FAIL .*package.json'
  expect '^FAIL .*Codex Stop'
done
expect '^FAIL .*scripts.verify'
package 'echo ran >>marker && echo sentinel >&2 && exit 7'
doctor 1 ran
expect '^sentinel$'
expect '^FAIL .*npm run verify'
echo 'doctor tests passed'
