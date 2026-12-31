# Shared by the factory hooks. Sourced, not executed.

# The one base branch every agent PR targets. Other places that name it are
# listed in docs/agents/factory.md under "Changing the base branch".
BASE_BRANCH="master"

# json_str <json> <key>: a top-level string field without jq (paths only).
json_str() {
  printf '%s' "$1" | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1
}

# current_branch [dir...]: each arg is applied as another `git -C`.
current_branch() {
  local args=() d
  for d in "$@"; do [ -n "$d" ] && args+=(-C "$d"); done
  git "${args[@]}" symbolic-ref --short -q HEAD 2>/dev/null
}

# An agent session is on an agent/* branch, or was started with FACTORY_AGENT=1.
# Human-driven sessions are not restricted by the factory hooks.
is_agent() {
  [ "${FACTORY_AGENT:-}" = "1" ] && return 0
  [[ "$(current_branch "$1")" == agent/* ]]
}

# --- Harness protection -------------------------------------------------
# Agents may not modify the factory (hooks, settings, skills, roles, CI) or
# weaken its gates (existing lint/format/test configs, a committed success.sh).
# Creating a config from scratch is allowed; reading anything is allowed.

# repo_init <cwd>: set REPO_CWD, REPO_TOP and REPO_PREFIX (cwd relative to top).
repo_init() {
  REPO_CWD="${1:-$PWD}"
  REPO_TOP=$(git -C "$REPO_CWD" rev-parse --show-toplevel 2>/dev/null) || REPO_TOP="$REPO_CWD"
  REPO_PREFIX=$(git -C "$REPO_CWD" rev-parse --show-prefix 2>/dev/null)
  REPO_TOP_REAL=$(cd "$REPO_TOP" 2>/dev/null && pwd -P)
  # The git dir that holds config and hooks: .git, or the main checkout's
  # .git in a worktree (where .git is a file).
  REPO_GIT=$(cd "$REPO_CWD" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd && pwd -P)
}

# norm_path <path>: set NORM to the path with . and .. resolved by text, so
# a/../.claude/x is .claude/x. Sets a variable, not stdout: the guard calls it
# for every word a write names, and a subshell per call is slow.
norm_path() {
  local IFS=/ part parts=()
  set -f
  for part in $1; do
    case "$part" in
      ''|.) ;;
      ..)
        if [ ${#parts[@]} -gt 0 ] && [ "${parts[${#parts[@]}-1]}" != .. ]; then
          unset "parts[${#parts[@]}-1]"; parts=("${parts[@]}")
        elif [ "${1:0:1}" != / ]; then
          parts+=(..)
        fi ;;
      *) parts+=("$part") ;;
    esac
  done
  set +f
  NORM="${parts[*]}"
  [ "${1:0:1}" = / ] && NORM="/$NORM"
  return 0
}

# to_rel <path>: set REL to the path relative to the repo top (best effort).
to_rel() {
  local p t
  norm_path "$1"; p=$NORM
  case "$p" in
    /*)
      for t in "$REPO_CWD" "$REPO_TOP" "$REPO_TOP_REAL"; do
        [ -n "$t" ] || continue
        case "$p" in "$t"/*) p="${p#"$t"/}"; [ "$t" = "$REPO_CWD" ] && p="$REPO_PREFIX$p"; break ;; esac
      done ;;
    *) p="$REPO_PREFIX$p" ;;
  esac
  norm_path "$p"; REL=$NORM
}

# is_gate_name <path>: 0 if the file name is a lint, format or test config.
is_gate_name() {
  case "${1##*/}" in
    .eslintrc*|eslint.config.*|.prettierrc*|prettier.config.*|biome.json|biome.jsonc|\
    tsconfig*.json|jsconfig.json|vitest.config.*|jest.config.*|.c8rc*|.nycrc*|\
    .markdownlint*|.shellcheckrc) return 0 ;;
  esac
  return 1
}

# is_protected <path>: 0 if an agent may not modify it. Needs repo_init.
is_protected() {
  local p; to_rel "$1"; p=$REL
  case "$p" in
    code-factory|code-factory/*|.github|.github/*|.ignore) return 0 ;;
    # Skills, hook wiring and role files of each supported agent.
    .agents|.agents/*|.claude|.claude/*|.codex|.codex/*|.cursor|.cursor/*|.gemini|.gemini/*) return 0 ;;
    # git's own config and hooks: writing them can skip every hook.
    .git|.git/config|.git/hooks|.git/hooks/*) return 0 ;;
  esac
  # A worktree's git dir is the main checkout's: compare by physical path
  # (git reports /private/var/... where the command may say /var/...).
  local g real='' IFS=$'\n'
  case "$p" in
    /*.git|/*.git/*) real=$(cd "${p%/*}" 2>/dev/null && pwd -P)/${p##*/} ;;
  esac
  for g in $REPO_GIT; do   # its logical and physical paths, one per line
    case "$p" in
      "$g"|"$g"/config|"$g"/hooks|"$g"/hooks/*) return 0 ;;
    esac
    case "$real" in
      "$g"|"$g"/config|"$g"/hooks|"$g"/hooks/*) return 0 ;;
    esac
  done
  is_gate_name "$p" && [ -e "$REPO_TOP/$p" ] && return 0
  case "${p##*/}" in
    success.sh)
      [[ "$p" == .scratch/*/plans/*/success.sh ]] \
        && git -C "$REPO_TOP" cat-file -e "HEAD:$p" 2>/dev/null && return 0 ;;
  esac
  return 1
}

# --- Shell lexing (for the guard) ---------------------------------------
# shell_lex <src> splits shell source into the words a command runs with, so
# the guard can check one command's own arguments instead of the whole line.
# It fills
#   LX_W[i]  a word, quotes removed ($(...) and `...` kept as written)
#   LX_T[i]  the same word with the $(...) and `...` in it cut out
#   LX_K[i]  w = word, r = target of a write redirect, i = file read by a
#            redirect, h = here-string,
#            | = pipe, ; = any other separator (;  &&  ||  &  newline  ( ))
# and appends to LX_NESTED the code inside it that also runs: $(...), `...`,
# <(...), >(...), and heredoc bodies fed to a shell (or never terminated).
# Other heredoc bodies are data and are skipped, except the $(...) an
# unquoted one expands; a body fed to another interpreter (python, node, ...)
# is appended to LX_TEXT, for the guard's rules that match text. Best effort,
# not a full parser; set LC_ALL=C first.
shell_lex() {
  LX_S=$1; LX_N=${#1}; LX_P=0; LX_D=0; LX_LINE=0
  LX_W=(); LX_T=(); LX_K=(); LX_HD=(); LX_WSUBS=()
  lx_scan ""
}

lx_emit() {
  [ "$LX_D" -eq 0 ] || return 0
  local t=$2 s
  for s in "${LX_WSUBS[@]}"; do [ -n "$s" ] && t=${t//"$s"/}; done
  LX_K+=("$1"); LX_W+=("$2"); LX_T+=("$t"); LX_WSUBS=()
}

# lx_scan <stop>: tokens until the end, or an unmatched ")" when stop is ")".
lx_scan() {
  local stop=$1 depth=0 incase=0 cmdpos=1 c n
  while [ "$LX_P" -lt "$LX_N" ]; do
    c=${LX_S:LX_P:1}; n=${LX_S:LX_P+1:1}
    case "$c" in
      ' '|$'\t') LX_P=$((LX_P+1)) ;;
      $'\n')
        LX_P=$((LX_P+1)); lx_emit ';' ''; lx_heredocs
        [ "$LX_D" -eq 0 ] && LX_LINE=${#LX_W[@]} ;;
      '#') lx_comment ;;
      '\') if [ "$n" = $'\n' ]; then LX_P=$((LX_P+2)); else lx_word; fi ;;
      ';') LX_P=$((LX_P+1)); lx_emit ';' '' ;;
      '&')
        case "$n" in
          '>') LX_P=$((LX_P+2)); [ "${LX_S:LX_P:1}" = '>' ] && LX_P=$((LX_P+1)); lx_redir w ;;
          '&') LX_P=$((LX_P+2)); lx_emit ';' '' ;;
          *) LX_P=$((LX_P+1)); lx_emit ';' '' ;;
        esac ;;
      '|')
        case "$n" in
          '|') LX_P=$((LX_P+2)); lx_emit ';' '' ;;
          '&') LX_P=$((LX_P+2)); lx_emit '|' '' ;;
          *) LX_P=$((LX_P+1)); lx_emit '|' '' ;;
        esac ;;
      '(') LX_P=$((LX_P+1)); depth=$((depth+1)); lx_emit ';' '' ;;
      ')')
        # Inside case ... esac, an unmatched ")" ends a pattern, not $(...).
        [ -n "$stop" ] && [ "$depth" -eq 0 ] && [ "$incase" -eq 0 ] && return 0
        LX_P=$((LX_P+1)); [ "$depth" -gt 0 ] && depth=$((depth-1)); lx_emit ';' '' ;;
      '<'|'>') lx_angle ;;
      *)
        lx_word
        # case/esac count only where a command starts: $(echo upper case)
        # is an argument, not a case statement.
        if [ "$cmdpos" = 1 ] && [ "$LX_QUOTED" = 0 ]; then
          case "$LX_WORD" in
            'case') incase=$((incase+1)) ;;
            'esac') [ "$incase" -gt 0 ] && incase=$((incase-1)) ;;
          esac
        fi
        skip_word "$LX_WORD" || cmdpos=0
        continue ;;
    esac
    # After a separator, the next word starts a command.
    case "$c" in
      $'\n'|';'|'|'|'('|')') cmdpos=1 ;;
      '&') [ "$n" = '>' ] || cmdpos=1 ;;
    esac
  done
}

lx_comment() { local rest=${LX_S:LX_P}; rest=${rest%%$'\n'*}; LX_P=$((LX_P+${#rest})); }

lx_blanks() { while [[ "${LX_S:LX_P:1}" == [\ $'\t'] ]]; do LX_P=$((LX_P+1)); done; }

lx_angle() {
  local c=${LX_S:LX_P:1} n=${LX_S:LX_P+1:1} m=${LX_S:LX_P+2:1}
  if [ "$n" = '(' ]; then # process substitution
    LX_P=$((LX_P+2)); lx_nest; LX_WSUBS=("$c($LX_RAW)"); lx_emit w "$c($LX_RAW)"; return
  fi
  if [ "$c" = '<' ]; then
    case "$n$m" in
      '<<') LX_P=$((LX_P+3)); lx_redir h ;;
      '<-') LX_P=$((LX_P+3)); lx_heredoc 1 ;;
      '<'*) LX_P=$((LX_P+2)); lx_heredoc 0 ;;
      '>'*) LX_P=$((LX_P+2)); lx_redir w ;;   # <> opens for writing too
      '&'*) LX_P=$((LX_P+2)); lx_redir - ;;
      *) LX_P=$((LX_P+1)); lx_redir - ;;
    esac
  else
    case "$n" in
      '>'|'|') LX_P=$((LX_P+2)); lx_redir w ;;
      '&') LX_P=$((LX_P+2)); lx_redir d ;;
      *) LX_P=$((LX_P+1)); lx_redir w ;;
    esac
  fi
}

# lx_redir <kind>: the redirect's operand. w = file written, d = >& (a file
# unless it is an fd), h = here-string, - = read (or <&: a file unless an fd).
lx_redir() {
  lx_blanks; lx_read
  [ -n "$LX_WORD" ] || return 0
  case "$1" in
    w) lx_emit r "$LX_WORD" ;;
    h) lx_emit h "$LX_WORD" ;;
    d) [[ "$LX_WORD" =~ ^[0-9]*-?$ ]] || lx_emit r "$LX_WORD" ;;
    -) [[ "$LX_WORD" =~ ^[0-9]*-?$ ]] || lx_emit i "$LX_WORD" ;;
  esac
  return 0
}

lx_word() {
  lx_read
  # 2>&1: the fd number belongs to the redirect, not the command.
  [[ "$LX_WORD" =~ ^[0-9]+$ && $LX_QUOTED = 0 && "${LX_S:LX_P:1}" == [\<\>] ]] && return 0
  lx_emit w "$LX_WORD"
}

# lx_read: one word at LX_P into LX_WORD (LX_QUOTED=1 if any of it was quoted).
lx_read() {
  local c n
  LX_WORD=''; LX_QUOTED=0; LX_WSUBS=()
  while [ "$LX_P" -lt "$LX_N" ]; do
    c=${LX_S:LX_P:1}
    case "$c" in
      ' '|$'\t'|$'\n'|';'|'&'|'|'|'('|')'|'<'|'>') return 0 ;;
      '\')
        n=${LX_S:LX_P+1:1}; LX_P=$((LX_P+2)); LX_QUOTED=1
        [ "$n" = $'\n' ] || LX_WORD+=$n ;;
      "'") LX_QUOTED=1; lx_squote ;;
      '"') LX_QUOTED=1; LX_P=$((LX_P+1)); lx_dq '"' ;;
      '`') lx_backtick ;;
      '$') lx_dollar 0 ;;
      *) LX_WORD+=$c; LX_P=$((LX_P+1)) ;;
    esac
  done
}

lx_squote() {
  local rest=${LX_S:LX_P+1}
  case "$rest" in
    *"'"*) rest=${rest%%"'"*}; LX_WORD+=$rest; LX_P=$((LX_P+${#rest}+2)) ;;
    *) LX_WORD+=$rest; LX_P=$LX_N ;;
  esac
}

# lx_dq <end>: double-quote rules up to <end> ('"', or '' for the whole input).
lx_dq() {
  local end=$1 c n
  while [ "$LX_P" -lt "$LX_N" ]; do
    c=${LX_S:LX_P:1}
    case "$c" in
      "$end") LX_P=$((LX_P+1)); return 0 ;;
      '\')
        n=${LX_S:LX_P+1:1}; LX_P=$((LX_P+2))
        case "$n" in '$'|'`'|'"'|'\') LX_WORD+=$n ;; $'\n') ;; *) LX_WORD+="\\$n" ;; esac ;;
      '`') lx_backtick ;;
      '$') lx_dollar 1 ;;
      *) LX_WORD+=$c; LX_P=$((LX_P+1)) ;;
    esac
  done
}

# lx_dollar <in_dq>: at "$".
lx_dollar() {
  local n=${LX_S:LX_P+1:1} start c depth
  case "$n" in
    '(') LX_P=$((LX_P+2)); lx_nest; LX_WORD+="\$($LX_RAW)"; LX_WSUBS+=("\$($LX_RAW)") ;;
    '{')
      start=$LX_P; depth=0
      while [ "$LX_P" -lt "$LX_N" ]; do
        c=${LX_S:LX_P:1}; LX_P=$((LX_P+1))
        case "$c" in
          '{') depth=$((depth+1)) ;;
          '}') depth=$((depth-1)); [ "$depth" -eq 0 ] && break ;;
          '\') LX_P=$((LX_P+1)) ;;
        esac
      done
      c=${LX_S:start:LX_P-start}; LX_WORD+=$c
      case "$c" in *'$('*|*'`'*) LX_WSUBS+=("$c"); [ "$LX_D" -eq 0 ] && LX_NESTED+=("${c:2:${#c}-3}") ;; esac ;;
    "'")
      if [ "$1" = 1 ]; then LX_WORD+='$'; LX_P=$((LX_P+1)); return 0; fi
      LX_P=$((LX_P+2))
      while [ "$LX_P" -lt "$LX_N" ]; do
        c=${LX_S:LX_P:1}; LX_P=$((LX_P+1))
        case "$c" in
          "'") break ;;
          '\') LX_WORD+=${LX_S:LX_P:1}; LX_P=$((LX_P+1)) ;;
          *) LX_WORD+=$c ;;
        esac
      done ;;
    '"')
      if [ "$1" = 1 ]; then LX_WORD+='$'; LX_P=$((LX_P+1)); return 0; fi
      LX_P=$((LX_P+2)); lx_dq '"' ;;
    *) LX_WORD+='$'; LX_P=$((LX_P+1)) ;;
  esac
}

lx_backtick() {
  local c raw=''
  LX_P=$((LX_P+1))
  while [ "$LX_P" -lt "$LX_N" ]; do
    c=${LX_S:LX_P:1}; LX_P=$((LX_P+1))
    case "$c" in
      '`') break ;;
      '\') raw+=${LX_S:LX_P:1}; LX_P=$((LX_P+1)) ;;
      *) raw+=$c ;;
    esac
  done
  LX_WORD+="\`$raw\`"; LX_WSUBS+=("\`$raw\`")
  [ "$LX_D" -eq 0 ] && LX_NESTED+=("$raw")
  return 0
}

# lx_nest: LX_P is just inside "(". Scan to its ")", set LX_RAW to what is
# inside, and queue that as code. Heredocs opened inside stay inside.
lx_nest() {
  local start=$LX_P LX_HD_BASE=${#LX_HD[@]} LX_WORD LX_QUOTED LX_WSUBS
  LX_D=$((LX_D+1)); lx_scan ')'; LX_D=$((LX_D-1))
  LX_RAW=${LX_S:start:LX_P-start}
  LX_HD=("${LX_HD[@]:0:LX_HD_BASE}")
  [ "$LX_P" -lt "$LX_N" ] && LX_P=$((LX_P+1))
  [ "$LX_D" -eq 0 ] && LX_NESTED+=("$LX_RAW")
  return 0
}

# lx_heredoc <strip_tabs>: at the delimiter word after << or <<-.
lx_heredoc() {
  lx_blanks; lx_read
  [ -n "$LX_WORD" ] && LX_HD+=("$1$LX_QUOTED$LX_WORD")
  return 0
}

# lx_heredocs: LX_P is just past a newline. Consume the pending heredoc bodies.
lx_heredocs() {
  local i=${LX_HD_BASE:-0} e delim body line rest found
  while [ "$i" -lt "${#LX_HD[@]}" ]; do
    e=${LX_HD[i]}; delim=${e:2}; body=''; found=0
    while [ "$LX_P" -lt "$LX_N" ]; do
      rest=${LX_S:LX_P}; line=${rest%%$'\n'*}
      LX_P=$((LX_P+${#line}+1))
      if [ "${e:0:1}" = 1 ]; then
        while [ "${line:0:1}" = $'\t' ]; do line=${line:1}; done
      fi
      [ "$line" = "$delim" ] && { found=1; break; }
      body+=$line$'\n'
    done
    [ "$LX_P" -gt "$LX_N" ] && LX_P=$LX_N
    if [ "$LX_D" -eq 0 ]; then
      if [ "$found" = 0 ] || lx_line_runs is_shell; then
        LX_NESTED+=("$body")
      else
        [ "${e:1:1}" = 0 ] && lx_expand "$body"
        lx_line_runs is_interpreter && LX_TEXT+=("$body")
        # Data for now; the guard treats it as code if the file it is
        # written to is run later in the same command.
        LX_HDATA+=("$body"); LX_HDATA_TO+=("$(lx_line_targets)")
        LX_HDATA_LINE+=("$(lx_line_text)")
      fi
    fi
    i=$((i+1))
  done
  LX_HD=("${LX_HD[@]:0:${LX_HD_BASE:-0}}")
}

# lx_expand <text>: queue the $(...) and `...` that an unquoted heredoc runs.
lx_expand() {
  local LX_S=$1 LX_N=${#1} LX_P=0 LX_WORD LX_WSUBS
  lx_dq ''
}

# lx_line_runs <test>: 0 if a word on the current line passes the test
# (is_shell, is_interpreter), so it may be what reads a heredoc. A shell named
# anywhere counts (docker exec -i c sh <<EOF); ., source and eval only where a
# command starts, since "." is also a common argument (ls ., cp f .).
lx_line_runs() {
  local i=$LX_LINE b cmdpos=1
  while [ "$i" -lt "${#LX_W[@]}" ]; do
    case "${LX_K[i]}" in
      w)
        b=${LX_W[i]##*/}
        case "$b" in
          .|source|eval) [ "$cmdpos" = 1 ] && "$1" "$b" && return 0 ;;
          *) "$1" "$b" && return 0 ;;
        esac
        # Still a command position after a keyword, assignment or wrapper.
        skip_word "${LX_W[i]}" || is_wrapper "$b" || cmdpos=0 ;;
      ';'|'|') cmdpos=1 ;;
    esac
    i=$((i+1))
  done
  return 1
}

# lx_line_targets: the files the current line writes (redirect targets and
# tee arguments), by basename, joined and wrapped in \x1f.
lx_line_targets() {
  local i=$LX_LINE tee=0 out=$'\x1f'
  while [ "$i" -lt "${#LX_W[@]}" ]; do
    case "${LX_K[i]}" in
      r) out+="${LX_W[i]##*/}"$'\x1f' ;;
      w)
        if [ "${LX_W[i]##*/}" = tee ]; then tee=1
        elif [ "$tee" = 1 ] && [[ "${LX_W[i]}" != -* ]]; then out+="${LX_W[i]##*/}"$'\x1f'
        fi ;;
      *) tee=0 ;;
    esac
    i=$((i+1))
  done
  printf '%s' "$out"
}

# lx_line_text: the current line's words, space-joined (gh api --input - <<EOF
# sends the heredoc as a request, so the guard reads it with its command).
lx_line_text() {
  local i=$LX_LINE out=''
  while [ "$i" -lt "${#LX_W[@]}" ]; do
    [ "${LX_K[i]}" = w ] && out+=" ${LX_T[i]}"
    i=$((i+1))
  done
  printf '%s ' "$out"
}

# Words before the command itself, and commands that run the command after them.
skip_word() {
  [[ "$1" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] && return 0
  case "$1" in '!'|'{'|'}'|if|then|elif|else|do|while|until) return 0 ;; esac
  return 1
}
is_wrapper() {
  case "$1" in
    sudo|doas|env|command|builtin|exec|nohup|nice|ionice|time|timeout|stdbuf|xargs|find|parallel|watch|coproc) return 0 ;;
  esac
  return 1
}

is_shell() {
  case "$1" in bash|sh|zsh|dash|ksh|mksh|fish|su|source|.|eval) return 0 ;; esac
  return 1
}

is_interpreter() {
  case "$1" in python|python[23]|python[23].*|node|nodejs|deno|bun|perl|ruby|php|lua|osascript|swift) return 0 ;; esac
  return 1
}
