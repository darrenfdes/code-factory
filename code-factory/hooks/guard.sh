#!/usr/bin/env bash
# Before-tool guard for factory agents, for any coding agent whose hooks send
# the tool call as JSON on stdin. Exit 2 blocks the call; the reason is on stderr. Policy lives in docs/agents/factory.md.
#
# Applies only to agent sessions (see is_agent in factory-lib.sh). Agents may
# open draft PRs against BASE_BRANCH (or an earlier slice's agent/* branch when
# stacking), push their own branches, and mark a PR ready once its checks pass.
# Only the human approves or merges.
. "${0%/*}/factory-lib.sh"

block() {
  echo "Blocked by factory guard: $1 (see docs/agents/factory.md)" >&2
  exit 2
}

input=$(cat)
have_jq=0; command -v jq >/dev/null 2>&1 && have_jq=1
if [ "$have_jq" = 1 ]; then
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
else
  cwd=$(json_str "$input" cwd)
fi
cwd="${cwd:-$PWD}"

is_agent "$cwd" || exit 0

# Fail closed: without jq, or with a payload it cannot read, the tool call
# cannot be inspected.
[ "$have_jq" = 1 ] || block "jq is required by the guard; install it"
call=$(printf '%s' "$input" | jq -ce -f "${0%/*}/tool-call.jq" 2>/dev/null) \
  || block "the tool call could not be read"

repo_init "$cwd"
protect_msg="agents may not modify the factory (code-factory/, .github/, .ignore, agent config directories) or weaken its gates (existing lint/format/test configs, a committed success.sh)"

# tool-call.jq turns every agent's payload into one shape:
#   {kind: "shell", command, dir} | {kind: "read" | "write", paths: [...]}
kind=$(printf '%s' "$call" | jq -r .kind)
if [ "$kind" != shell ]; then
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [[ "$f" == *scenarios/cases* ]] && block "scenarios/cases is a holdout"
    [ "$kind" = write ] && is_protected "$f" && block "$protect_msg: $f"
  done < <(printf '%s' "$call" | jq -r '.paths[]')
  exit 0
fi

cmd=$(printf '%s' "$call" | jq -r .command)
# A shell tool that takes its own directory runs there, not in the session's.
dir=$(printf '%s' "$call" | jq -r .dir)
if [ -n "$dir" ]; then
  case "$dir" in /*) ;; *) dir="$cwd/$dir" ;; esac
  [ -d "$dir" ] && { cwd=$dir; repo_init "$cwd"; }
fi

# --- Checks on what each command runs --------------------------------------
# The command is lexed (shell_lex in factory-lib.sh) so that writes and pushes
# are judged by one command's own arguments and redirects, not by text that
# only appears elsewhere: a later command, a quoted string, or a heredoc body
# that is just data. Code that runs too ($(...), `...`, bash -c '...', eval,
# a heredoc or pipe fed to a shell) is queued in LX_NESTED and checked the
# same way.

# pieces <word>: the parts of a word that could be paths or refs, split at
# blanks, quotes, "=" and substitution marks, so "$(echo .claude/x)" and
# of=.claude/x are seen too.
pieces() {
  local IFS=$' \t\n' w=${1//[\$\(\)\`\"\'=<>]/ }
  set -f; PIECES=($w); set +f
}

# target_check <word>: block if the word names a protected path, as given or
# from a directory the command has cd'd into.
target_check() {
  local p b
  pieces "$1"
  for p in "${PIECES[@]}"; do
    case "$p" in
      /*) is_protected "$p" && block "$protect_msg: $p" ;;
      *) for b in "" "${CD_SEEN[@]}"; do is_protected "${b:+$b/}$p" && block "$protect_msg: $p"; done ;;
    esac
  done
  return 0
}

# git_sub <i>: sw[i] is git. Set GIT_SUB, its index GIT_AT, and GIT_DIRS (-C).
git_sub() {
  local i=$(($1+1))
  GIT_SUB=''; GIT_AT=-1; GIT_DIRS=(); GIT_CFG=()
  while [ "$i" -lt "${#sw[@]}" ]; do
    case "${sw[i]}" in
      -C) GIT_DIRS+=("${sw[i+1]}"); i=$((i+2)) ;;
      -c) GIT_CFG+=("${sw[i+1]}"); i=$((i+2)) ;;
      --git-dir|--work-tree|--namespace|--config-env) i=$((i+2)) ;;
      -*) i=$((i+1)) ;;
      *) GIT_SUB=${sw[i]}; GIT_AT=$i; return 0 ;;
    esac
  done
}

# check_git_config: after git_sub. Pointing core.hooksPath elsewhere skips
# every hook, like --no-verify; a "!" alias runs shell code out of sight.
check_git_config() {
  local v i
  shopt -s nocasematch
  for v in "${GIT_CFG[@]}"; do
    [[ "$v" == core.hookspath* ]] && block "do not skip hooks (core.hooksPath); fix the failure instead"
    [[ "$v" == alias.*=!* ]] && block "no shell aliases (alias.*=!...): run the command itself"
  done
  if [ "$GIT_SUB" = config ]; then
    for ((i = GIT_AT + 1; i < ${#sw[@]}; i++)); do
      # Setting it: a value follows (reading it with --get is fine).
      [[ "${sw[i]}" == core.hookspath && -n "${sw[i+1]}" && "${sw[i+1]}" != -* ]] \
        && block "do not skip hooks (core.hooksPath); fix the failure instead"
      [[ "${sw[i]}" == alias.* && "${sw[i+1]}" == '!'* ]] && block "no shell aliases (alias.*=!...): run the command itself"
    done
  fi
  shopt -u nocasematch
}

# check_push: sw[GIT_AT] is push; judge only its own arguments.
check_push() {
  local i=$((GIT_AT+1)) p branch
  while [ "$i" -lt "${#sw[@]}" ]; do
    pieces "${sw[i]}"
    for p in "${PIECES[@]}"; do
      [[ "$p" == --force || "$p" =~ ^-[a-zA-Z]*f[a-zA-Z]*$ ]] && block "no force pushes (use --force-with-lease on your own branch)"
      [[ "$p" == +?* ]] && block "no force pushes via +refspec"
      [[ "$p" =~ ^(.*:)?(refs/heads/)?($BASE_BRANCH|main)$ ]] && block "never push to $BASE_BRANCH or main; open a draft PR"
      # These push every branch (master too) or delete remote ones.
      case "$p" in
        --all|--branches|--mirror|--prune|*'*'*) block "push only your own branch by name (no --all, --mirror, --prune or wildcard refspecs)" ;;
      esac
    done
    i=$((i+1))
  done
  # Where the push runs: the session's cwd, or a directory it cd'd into. The
  # cd may fail and leave the shell in cwd, so check both.
  for p in "" ${CD_BASE:+"$CD_BASE"}; do
    branch=$(current_branch "$cwd" "$p" "${GIT_DIRS[@]}")
    [[ "$branch" == "$BASE_BRANCH" || "$branch" == "main" ]] && block "never push while on $branch; work on an agent/* branch"
  done
  return 0
}

# writes_at <i>: 0 if the command sw[i] changes the files it names.
writes_at() {
  local b=${sw[$1]##*/} j
  case "$b" in
    tee|mv|cp|rm|rmdir|unlink|chmod|chown|truncate|ln|install|dd|touch|rsync) return 0 ;;
    sed|perl|find)
      for ((j = $1 + 1; j < ${#sw[@]}; j++)); do
        case "$b:${sw[j]}" in
          find:-delete|sed:--in-place*|perl:--in-place*) return 0 ;;
          find:*) ;;
          *) [[ "${sw[j]}" =~ ^-[a-zA-Z0-9.]*i ]] && return 0 ;;
        esac
      done ;;
    git)
      git_sub "$1"
      case "$GIT_SUB" in rm|mv|checkout|restore|apply) return 0 ;; esac ;;
  esac
  return 1
}

# write_targets <i>: check what the write at sw[i] names. cp and install
# change only their destination, unless they link to or create the sources.
write_targets() {
  local j dest='' last='' all=0
  case "${sw[$1]##*/}" in
    cp|install)
      for ((j = $1 + 1; j < ${#sw[@]}; j++)); do
        case "${sw[j]}" in
          --link|--symbolic-link|--directory) all=1 ;;
          --target-directory=*) dest=${sw[j]#*=} ;;
          --target-directory) dest=${sw[j+1]}; j=$((j+1)) ;;
          --*) ;;
          -*)
            [[ "${sw[j]}" == *[lsd]* ]] && all=1
            [[ "${sw[j]}" == *t ]] && { dest=${sw[j+1]}; j=$((j+1)); } ;;
          *) last=${sw[j]} ;;
        esac
      done
      [ -n "$dest" ] || dest=$last ;;
    *) all=1 ;;
  esac
  if [ "$all" = 1 ]; then
    for ((j = $1; j < ${#sw[@]}; j++)); do target_check "${sw[j]}"; done
  else
    target_check "$dest"
  fi
}

# code_args: queue the arguments in sw that are code. Anywhere in the command,
# so docker exec c sh -c '...' counts: a shell's -c string, every argument of
# a command that runs a command string (watch, ssh, ...), and an interpreter's
# -c/-e code (also in flag groups: perl -pe, perl -p -e), matched as text.

# code_flag <interpreter> <word>: 0 if the word is that interpreter's flag for
# code on the command line. Each language has its own: python -E and node -r
# take no code.
code_flag() {
  case "$1" in
    python*) [[ "$2" =~ ^-[a-zA-Z]*c$ ]] ;;
    node|nodejs|bun) case "$2" in -e|-p|-pe|--eval|--print) true ;; *) false ;; esac ;;
    deno) [ "$2" = eval ] ;;
    perl) [[ "$2" =~ ^-[a-zA-Z]*[eE]$ ]] ;;
    ruby) [[ "$2" =~ ^-[a-zA-Z]*e$ ]] ;;
    php) [ "$2" = -r ] ;;
    lua|osascript) [ "$2" = -e ] ;;
    *) false ;;
  esac
}

# opt_arg <shell or interpreter> <word>: 0 if the option takes the next word
# as its argument (bash -o pipefail, python -W error, node -r ./setup.js).
opt_arg() {
  case "$1:$2" in
    *sh:-o|*sh:+o|*sh:-O|*sh:+O|*sh:--rcfile|*sh:--init-file) true ;;
    python*:-W|python*:-X) true ;;
    node:-r|node:--require|node:--import|node:--loader|node:-C|nodejs:-r|nodejs:--require|bun:-r) true ;;
    ruby:-I|ruby:-r|perl:-I|perl:-M) true ;;
    *) false ;;
  esac
}
code_args() {
  local i j b
  for ((i = 0; i < ${#sw[@]}; i++)); do
    b=${sw[i]##*/}
    if is_shell "$b"; then
      for ((j = i + 1; j < ${#sw[@]}; j++)); do
        [[ "${sw[j]}" =~ ^-[a-zA-Z]*c[a-zA-Z]*$ ]] && { LX_NESTED+=("${sw[j+1]}"); break; }
      done
    fi
    case "$b" in
      watch|ssh|script|tmux|screen|flock)
        for ((j = i + 1; j < ${#sw[@]}; j++)); do LX_NESTED+=("${sw[j]}"); done ;;
    esac
    if is_interpreter "$b"; then
      for ((j = i + 1; j < ${#sw[@]}; j++)); do
        code_flag "$b" "${sw[j]}" && [[ "${sw[j+1]}" != -* ]] && LX_TEXT+=("${sw[j+1]}")
      done
    fi
  done
}

# text_done: keep the simple command's text for the text rules, one token per
# word: blanks inside a quoted word become \x1f, so its text cannot read as a
# command of its own. gh and git are written by name, without the global
# options before their subcommand, so /usr/bin/gh -R o/r pr merge reads as
# gh pr merge.
text_done() {
  local i w t=' ' tool='' skip=0
  for ((i = 0; i < ${#swt[@]}; i++)); do
    w=${swt[i]}
    [ -n "$w" ] || continue
    if [ "$skip" -gt 0 ]; then skip=$((skip-1)); continue; fi
    if [ -n "$tool" ]; then
      case "$tool:$w" in
        gh:-R|gh:--repo|git:-C|git:-c|git:--git-dir|git:--work-tree|git:--namespace|git:--config-env) skip=1; continue ;;
        gh:--repo=*|git:-*) continue ;;
      esac
      tool=''
    fi
    case "${w##*/}" in gh|git) w=${w##*/}; tool=$w ;; esac
    t+="${w//[$' \t\n']/$'\x1f'} "
  done
  [ "$t" = ' ' ] || CMD_TEXTS+=("$t")
  swt=()
}

# simple_done: check the simple command in sw, then add it to the pipeline.
simple_done() {
  local c0=0 run_at=-1 h j b t heads=() wrote=0 ran=() ins=("${sin[@]}")
  text_done; sin=()
  [ "${#sw[@]}" -gt 0 ] || return 0
  code_args
  # The same config through the environment: GIT_CONFIG_KEY_0=core.hooksPath ...
  for j in "${sw[@]}"; do
    [[ "$j" == GIT_CONFIG_*=* ]] || continue
    shopt -s nocasematch
    [[ "$j" == *core.hookspath* ]] && block "do not skip hooks (core.hooksPath); fix the failure instead"
    shopt -u nocasematch
  done
  # Loops: a write inside one is checked against every word of the loop.
  case "${sw[0]}" in
    for|select|while|until)
      [ "$LOOP_D" -eq 0 ] && { LOOP_W=("${pw[@]}"); LOOP_WROTE=0; }
      LOOP_D=$((LOOP_D+1)) ;;
  esac
  [ "$LOOP_D" -gt 0 ] && LOOP_W+=("${sw[@]}")
  case "${sw[0]}" in
    done)
      if [ "$LOOP_D" -gt 0 ]; then
        LOOP_D=$((LOOP_D-1))
        if [ "$LOOP_D" -eq 0 ] && [ "$LOOP_WROTE" = 1 ]; then
          for j in "${LOOP_W[@]}"; do target_check "$j"; done
        fi
      fi ;;
    for|select|case) pw+=("${sw[@]}"); sw=(); return 0 ;;
  esac

  # function f { ...: the body's first command follows the name and "{".
  [ "${sw[0]}" = function ] && c0=2
  while [ "$c0" -lt "${#sw[@]}" ] && skip_word "${sw[c0]}"; do c0=$((c0+1)); done
  [ "$c0" -lt "${#sw[@]}" ] || { pw+=("${sw[@]}" "${hs[@]}"); sw=(); hs=(); return 0; }
  heads=("$c0")
  if is_wrapper "${sw[c0]##*/}"; then
    for ((j = c0 + 1; j < ${#sw[@]}; j++)); do heads+=("$j"); done
  fi
  # ./factory run -- CMD, also through sh or as node .../coordination.cjs run,
  # runs CMD from the top of the worktree.
  for ((j = c0; j < ${#sw[@]} - 1; j++)); do
    [[ "${sw[j]##*/}" =~ ^(factory|coordination\.cjs)$ && "${sw[j+1]}" == run ]] || continue
    [ "$j" = "$c0" ] || is_wrapper "${sw[c0]##*/}" || is_interpreter "${sw[c0]##*/}" || is_shell "${sw[c0]##*/}" || break
    [ "${#heads[@]}" -gt 1 ] || for ((h = j + 2; h < ${#sw[@]}; h++)); do heads+=("$h"); done
    CD_SEEN+=("$REPO_TOP")
    run_at=$((j+2)); [ "${sw[run_at]}" = -- ] && run_at=$((run_at+1))
    break
  done

  for h in "${heads[@]}"; do
    b=${sw[h]##*/}
    # Files this command runs, by what runs them: a path run as a command
    # (its #! decides), or the script given to a shell or an interpreter, as
    # its first non-option argument or on stdin (sh -s < x.sh). The script's
    # own arguments are data. A heredoc written to a file that runs is code.
    [[ "${sw[h]}" == */* ]] && EXEC_PATH+="$b"$'\x1f'
    if is_shell "$b" || is_interpreter "$b"; then
      for ((j = h + 1; j < ${#sw[@]}; j++)); do
        # bash -c, python -c/-m, perl -e, ...: the code comes from elsewhere,
        # so there is no script file. (bash -e script.sh still has one.)
        if is_shell "$b"; then
          [[ "${sw[j]}" =~ ^-[a-zA-Z]*c[a-zA-Z]*$ ]] && break
        else
          code_flag "$b" "${sw[j]}" && break
          [[ "$b" == python* && "${sw[j]}" == -m ]] && break
        fi
        # An option's argument is not the script, though a preload runs too.
        if opt_arg "$b" "${sw[j]}"; then
          [[ "${sw[j]}" == -r || "${sw[j]}" == --require || "${sw[j]}" == --import ]] && ran+=("${sw[j+1]##*/}")
          j=$((j+1)); continue
        fi
        [[ "${sw[j]}" == [-+]* ]] && continue
        ran+=("${sw[j]##*/}"); break
      done
      for j in "${ins[@]}"; do ran+=("${j##*/}"); done
      for j in "${ran[@]}"; do
        if is_shell "$b"; then EXEC_SH+="$j"$'\x1f'; else EXEC_IN+="$j"$'\x1f'; fi
      done
      ran=()
    fi
    case "$b" in
      cd|pushd)
        [ "$h" = "$c0" ] || continue
        for ((j = h + 1; j < ${#sw[@]}; j++)); do
          case "${sw[j]}" in -L|-P|-e|-@|-LP|-PL|-Pe|-eP|--) ;; *) break ;; esac
        done
        j=${sw[j]}
        [[ -n "$j" && "$j" != - && "$j" != *[\$\`~]* ]] || continue
        case "$j" in /*) CD_BASE=$j ;; *) CD_BASE=${CD_BASE:+$CD_BASE/}$j ;; esac
        CD_SEEN+=("$CD_BASE") ;;
      eval) LX_NESTED+=("${sw[*]:h+1}") ;;
    esac
    if is_shell "$b"; then
      for ((j = h + 1; j < ${#sw[@]}; j++)); do
        [[ "${sw[j]}" =~ ^-[a-zA-Z]*c[a-zA-Z]*$ ]] && break
      done
      [ "$j" -ge "${#sw[@]}" ] && [ "${#pw[@]}" -gt 0 ] && PIPE_SHELL=1   # code piped in
      for j in "${hs[@]}"; do LX_NESTED+=("$j"); done
    fi
    # gh api --input FILE: the file is the request; keep the command with it.
    j=$((h+1))
    while [ "$b" = gh ]; do
      case "${sw[j]}" in -R|--repo) j=$((j+2)) ;; --repo=*) j=$((j+1)) ;; *) break ;; esac
    done
    if [ "$b" = gh ] && [ "${sw[j]}" = api ]; then
      t=" gh api ${sw[*]:j+1} "   # as text_done writes it, without -R
      for ((j = j + 1; j < ${#sw[@]}; j++)); do
        case "${sw[j]}" in
          --input) [ "${sw[j+1]}" = - ] || { GHIN_F+=("${sw[j+1]##*/}"); GHIN_T+=("$t"); } ;;
          --input=*) [ "${sw[j]#*=}" = - ] || { GHIN_F+=("${sw[j]##*/}"); GHIN_T+=("$t"); } ;;
        esac
      done
    fi
    if [ "$b" = git ]; then
      git_sub "$h"
      check_git_config
      [ "$GIT_SUB" = push ] && check_push
    fi
    if writes_at "$h"; then
      wrote=1
      # A direct write names its own targets; one run through xargs, find
      # or similar may take them from the rest of the pipeline.
      if [ "$h" = "$c0" ] || [ "$h" = "$run_at" ]; then write_targets "$h"; else PIPE_WRITE=1; fi
    fi
  done
  [ "$wrote" = 1 ] && [ "$LOOP_D" -gt 0 ] && LOOP_WROTE=1
  # Here-strings join the pipeline's words: cat <<< 'rm x' | bash is code.
  pw+=("${sw[@]}" "${hs[@]}"); sw=(); hs=()
}

pipeline_done() {
  local j
  if [ "$PIPE_WRITE" = 1 ]; then for j in "${pw[@]}"; do target_check "$j"; done; fi
  # echo 'rm x' | bash: what is piped into a shell is code.
  if [ "$PIPE_SHELL" = 1 ]; then for j in "${pw[@]}"; do LX_NESTED+=("$j"); done; fi
  pw=(); PIPE_WRITE=0; PIPE_SHELL=0
}

# check_lexed: run the checks over LX_W/LX_K from shell_lex.
check_lexed() {
  local i=0 n=${#LX_W[@]}
  sw=(); swt=(); sin=(); pw=(); hs=(); PIPE_WRITE=0; PIPE_SHELL=0
  while [ "$i" -lt "$n" ]; do
    case "${LX_K[i]}" in
      w|h|r|i) swt+=("${LX_T[i]}") ;;
    esac
    case "${LX_K[i]}" in
      w) sw+=("${LX_W[i]}") ;;
      h) hs+=("${LX_W[i]}") ;;
      i) sin+=("${LX_W[i]}") ;;
      r) target_check "${LX_W[i]}"; [ "$LOOP_D" -gt 0 ] && LOOP_WROTE=1 ;;
      '|') simple_done ;;
      ';') simple_done; pipeline_done ;;
    esac
    i=$((i+1))
  done
  simple_done; pipeline_done
}

export LC_ALL=C
LX_NESTED=("$cmd"); LX_TEXT=(); CD_BASE=''; CD_SEEN=(); LOOP_D=0; LOOP_W=(); LOOP_WROTE=0; q=0
CMD_TEXTS=(); LX_HDATA=(); LX_HDATA_TO=(); LX_HDATA_LINE=(); hd_done=(); GHIN_F=(); GHIN_T=()
EXEC_PATH=$'\x1f'; EXEC_SH=$'\x1f'; EXEC_IN=$'\x1f'

# runs_in <list> <file>: 0 if the file name is in an EXEC_* list.
runs_in() { [[ "$1" == *$'\x1f'"$2"$'\x1f'* ]]; }

# promote <i>: heredoc data i turns out to be run. A shell runs it as code;
# an interpreter's code is matched as text; a path run directly goes by #!.
promote() {
  local body=${LX_HDATA[$1]} to=${LX_HDATA_TO[$1]#$'\x1f'} f sh=0 in=0 bang
  while [ -n "$to" ]; do
    f=${to%%$'\x1f'*}; to=${to#*$'\x1f'}
    runs_in "$EXEC_SH" "$f" && sh=1
    runs_in "$EXEC_IN" "$f" && in=1
    if runs_in "$EXEC_PATH" "$f"; then
      bang=${body%%$'\n'*}
      case "$bang" in
        '#!'*)
          set -f; bang=(${bang#\#!}); set +f
          [ "${bang[0]##*/}" = env ] && bang=("${bang[@]:1}")
          [ "${bang[0]}" = -S ] && bang=("${bang[@]:1}")
          if is_interpreter "${bang[0]##*/}"; then in=1; else sh=1; fi ;;
        *) sh=1 ;;
      esac
    fi
  done
  [ "$sh" = 1 ] && LX_NESTED+=("$body")
  [ "$in" = 1 ] && LX_TEXT+=("$body")
  [ "$sh$in" != 00 ]
}

while :; do
  while [ "$q" -lt "${#LX_NESTED[@]}" ]; do
    [ "$q" -lt 200 ] || block "command too deeply nested for the guard to check; split it up"
    shell_lex "${LX_NESTED[q]}"; q=$((q+1))
    check_lexed
  done
  # cat > x.sh <<EOF ... EOF; bash x.sh: a heredoc written to a file that the
  # command then runs is code after all (matched by file name). Code promoted
  # this way can run more files (a.sh runs b.sh), so look again at every
  # heredoc not yet promoted until nothing changes.
  queued=0
  for ((hd = 0; hd < ${#LX_HDATA[@]}; hd++)); do
    [ "${hd_done[hd]:-0}" = 1 ] && continue
    promote "$hd" && { hd_done[hd]=1; queued=1; }
  done
  [ "$queued" = 1 ] || break
done
if [ "$LOOP_WROTE" = 1 ]; then for j in "${LOOP_W[@]}"; do target_check "$j"; done; fi

# --- Checks on each command's text -------------------------------------------
# These match text, one simple command at a time (CMD_TEXTS, from text_done),
# for the command and every piece of nested code. Heredoc data and comments
# are not in it, and a quoted word is one token, so a message, title or body
# that quotes a command is not that command. Interpreter code (python -c,
# node <<EOF, ...) has no shell words; it is matched as plain text, with its
# quotes and separators as spaces, so 'gh pr merge' in code is still seen.
approve_re='event[^A-Za-z]{0,4}APPROVE([^A-Za-z]|$)'
text_rules() {
  local c=$1 sel base
  case "$c" in
    *" gh pr merge"*) block "agents never merge; the human merges" ;;
    *" gh api "*"/merge"*) block "agents never merge; the human merges" ;;
    *" git "*" --no-verify"*) block "do not skip hooks; fix the failure instead" ;;
  esac
  [[ "$c" =~ \ gh\ pr\ review\ ([^\ ]+\ )*(--approve|-a)[\ =] ]] && block "agents never approve PRs"
  # The same through the API: GraphQL mutations, and a review sent with
  # event APPROVE (REST -f event=APPROVE, GraphQL event: APPROVE). Reading
  # reviews, even filtering on state "APPROVED", is fine.
  if [[ "$c" == *" gh api "* ]]; then
    case "$c" in
      *mergePullRequest*|*enablePullRequestAutoMerge*|*mergeBranch*) block "agents never merge; the human merges" ;;
    esac
    [[ "$c" =~ $approve_re ]] && [[ "$c" == *addPullRequestReview* || "$c" == *submitPullRequestReview* || "$c" == */reviews* ]] \
      && block "agents never approve PRs"
  fi
  # A gh alias hides its expansion (gh m 3 for pr merge), like git's ! aliases.
  [[ "$c" == *" gh alias set "* || "$c" == *" gh alias import "* ]] \
    && block "no gh aliases: run the gh command itself"

  [[ "$c" =~ \ git\ (-C\ [^\ ]+\ )?commit\ ([^\ ]+\ )*-[a-zA-Z]*n[a-zA-Z]*\  ]] \
    && block "do not skip hooks (-n); fix the failure instead"

  # Holdout: scenarios/ is off limits except its README, quoted or not.
  [[ "${c//scenarios\/README.md/}" == *scenarios/* ]] && block "scenarios/ is a holdout"

  # Agents stay off the base branch. git checkout master -- path only
  # restores files, so it is fine (as is checkout -- master, a file).
  if [[ "$c" =~ \ git\ (-C\ [^\ ]+\ )?(checkout|switch)\ ((-[^\ ]*\ )*)($BASE_BRANCH|main)\ (.*) ]]; then
    [[ "${BASH_REMATCH[2]}" == checkout && ( " ${BASH_REMATCH[3]}" == *" -- "* || "${BASH_REMATCH[6]}" == "-- "* ) ]] \
      || block "agents stay on their agent/* branch"
  fi
  # --track origin/master with no new branch name creates and checks out master.
  if [[ "$c" =~ \ git\ (checkout|switch)\  && "$c" =~ \ (--track|-t)[\ =]([^\ ]*\ )?([^\ ]+/)($BASE_BRANCH|main)\  ]]; then
    [[ "$c" =~ \ (-b|-B|-c|-C)\  ]] || block "agents stay on their agent/* branch"
  fi

  # Ready for review only when every check on the PR has passed.
  if [[ "$c" =~ \ gh\ pr\ ready\  ]] && [[ "$c" != *" --undo "* ]]; then
    sel=""
    [[ "$c" =~ \ gh\ pr\ ready\ ([0-9]+|https://[^\ ]+)\  ]] && sel="${BASH_REMATCH[1]}"
    (cd "${cwd:-.}" && gh pr checks $sel >/dev/null 2>&1) \
      || block "mark ready only after every PR check passes (gh pr checks${sel:+ $sel})"
  fi

  # PR base: required on create; BASE_BRANCH, or an agent/* branch for a stacked slice.
  if [[ "$c" =~ \ gh\ pr\ create\  ]]; then
    [[ "$c" =~ \ (--draft|-d)\  ]] || block "PRs must be opened with --draft"
    [[ "$c" =~ \ (--base|-B)[\ =] ]] || block "PRs must target --base $BASE_BRANCH"
  fi
  if [[ "$c" =~ \ gh\ pr\ (create|edit)\  ]] && [[ "$c" =~ \ (--base|-B)[\ =]([^\ ]+)\  ]]; then
    base="${BASH_REMATCH[2]}"
    [[ "$base" == "$BASE_BRANCH" || "$base" == agent/* ]] || block "PRs may only target $BASE_BRANCH or an agent/* slice"
  fi
  return 0
}

# gh api --input sends a request body: read it with its command, whether it
# comes from a heredoc on stdin (--input -) or from a file one wrote.
for ((hd = 0; hd < ${#LX_HDATA[@]}; hd++)); do
  t=" ${LX_HDATA_LINE[hd]} "
  [[ "$t" == *" gh api "* && ( "$t" == *" --input - "* || "$t" == *" --input=- "* ) ]] \
    && LX_TEXT+=("$t ${LX_HDATA[hd]}")
  for ((k = 0; k < ${#GHIN_F[@]}; k++)); do
    runs_in "${LX_HDATA_TO[hd]}" "${GHIN_F[k]}" && LX_TEXT+=("${GHIN_T[k]} ${LX_HDATA[hd]}")
  done
done
for t in "${LX_TEXT[@]}"; do
  # Commas, brackets and braces too, so ['gh', 'pr', 'merge'] reads as a command.
  t=${t//[,\[\]\{\}]/ }
  CMD_TEXTS+=(" $(printf '%s' "$t" | tr ";&|()<>\`'\"" '          ' | tr -s '[:space:]' ' ') ")
done
for t in "${CMD_TEXTS[@]}"; do text_rules "$t"; done

exit 0
