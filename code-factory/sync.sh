#!/usr/bin/env bash
# Writes each agent's own copy of the roles in code-factory/roles/. Edit the
# roles there, then run this. The copies are generated: do not edit them.
#
#   sync.sh          write the copies
#   sync.sh --check  exit 1 if a copy is missing, stale or left over
set -eu
cd "$(cd "${0%/*}/.." && pwd)"
note="Generated from code-factory/roles by code-factory/sync.sh. Do not edit."

field() { sed -n "s/^$2: //p" "$1" | head -1; }       # file key
body() { awk 'n >= 2; /^---$/ { n++ }' "$1"; }        # text after the frontmatter

emit() { # agent role-file
  local name desc access
  name=$(field "$2" name); desc=$(field "$2" description); access=$(field "$2" access)
  [ -n "$name" ] && [ -n "$desc" ] && [ -n "$access" ] || { echo "$2: needs name, description and access" >&2; exit 1; }
  case "$1" in
    claude)
      printf -- '---\nname: %s\ndescription: %s\ntools: Read, Grep, Glob, Bash\nmodel: inherit\n---\n\n<!-- %s -->\n' "$name" "$desc" "$note"; body "$2" ;;
    cursor)
      printf -- '---\nname: %s\ndescription: %s\nmodel: inherit\n' "$name" "$desc"
      [ "$access" = read-only ] && printf 'readonly: true\n'
      printf -- '---\n\n<!-- %s -->\n' "$note"; body "$2" ;;
    gemini)
      printf -- '---\nname: %s\ndescription: %s\ntools:\n  - read_file\n  - grep_search\n  - glob\n  - list_directory\n  - run_shell_command\n---\n\n<!-- %s -->\n' "$name" "$desc" "$note"; body "$2" ;;
    codex)
      # Literal TOML strings: no escapes, so the text must not hold ''' or, for
      # the one-line description, a single quote.
      case "$desc" in *"'"*) echo "$2: no single quotes in the description" >&2; exit 1 ;; esac
      if grep -q "'''" "$2"; then echo "$2: no ''' in a role" >&2; exit 1; fi
      printf "# %s\nname = '%s'\ndescription = '%s'\n" "$note" "$name" "$desc"
      [ "$access" = read-only ] && printf 'sandbox_mode = "read-only"\n'
      printf "developer_instructions = '''\n"; body "$2"; printf "'''\n" ;;
  esac
}

out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
for role in code-factory/roles/*.md; do
  n=$(basename "$role" .md)
  for agent in claude cursor gemini codex; do
    mkdir -p "$out/.$agent/agents"
    ext=md; [ "$agent" = codex ] && ext=toml
    emit "$agent" "$role" > "$out/.$agent/agents/$n.$ext"
  done
done

stale=0
for agent in claude cursor gemini codex; do
  dir=".$agent/agents"
  if [ "${1:-}" = --check ]; then
    for f in "$out/$dir"/*; do
      cmp -s "$f" "$dir/${f##*/}" || { echo "stale: $dir/${f##*/}" >&2; stale=1; }
    done
    # A generated copy whose role is gone. Your own agents are left alone.
    for f in "$dir"/*; do
      [ -e "$f" ] && [ ! -e "$out/$dir/${f##*/}" ] && grep -qF "$note" "$f" && { echo "left over: $f" >&2; stale=1; }
    done
  else
    mkdir -p "$dir"
    for f in "$dir"/*; do
      [ -e "$f" ] && [ ! -e "$out/$dir/${f##*/}" ] && grep -qF "$note" "$f" && rm "$f"
    done
    cp "$out/$dir"/* "$dir/"
  fi
done
[ "$stale" = 0 ] || { echo "run code-factory/sync.sh" >&2; exit 1; }
