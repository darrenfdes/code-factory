# One shape for a tool call, whichever agent sent it:
#   {kind: "shell", command, dir} | {kind: "read" | "write", paths: [...]}
#
# Judged by the arguments first and the tool's name second, so a new tool, an
# MCP tool or another agent's name for the same thing is still covered. A tool
# that is not known to only read counts as a write.

def strings: [.. | select(type == "string")];

# Paths a patch touches (apply_patch format).
def patch_paths:
  [ split("\n")[]
    | capture("^\\s*\\*\\*\\* (Add File|Update File|Delete File|Move to): (?<p>.+?)\\s*$")
    | .p ];

(.tool_name // error("no tool name")) as $tool
| (.tool_input // {}) as $in
| (if ($in | type) == "object" then $in else {input: $in} end) as $in
| ([$in | strings[] | select(test("(?m)^\\s*\\*\\*\\* (Add|Update|Delete) File: "))]) as $patches
| ([$in | .file_path, .notebook_path, .path, .target_file, .absolute_path, .filePath,
         .source, .destination, .old_path, .new_path, .paths, .files, .edits
    | if type == "array" then .[] else . end
    | if type == "object" then (.file_path // .path) else . end
    | select(type == "string")]) as $paths
| if ($tool | test("^(apply_patch|ApplyPatch)$")) then
    {kind: "write", paths: ([$in | strings[] | patch_paths[]] + $paths)}
    | if (.paths | length) == 0 then error("patch names no file") else . end
  elif ($in.command | type) == "string" and ($paths | length) == 0 then
    {kind: "shell", command: $in.command,
     dir: ($in.working_directory // $in.workdir // $in.dir_path // $in.cwd // "")}
  elif ($in.command | type) == "array" and ($paths | length) == 0 then
    # An argument list: quote each word, so it lexes back to the same words.
    {kind: "shell", command: ($in.command | map(tostring) | @sh),
     dir: ($in.working_directory // $in.workdir // $in.dir_path // $in.cwd // "")}
  elif ($tool | test("(^|[_:.-])(read|grep|glob|ls|list|search|find|view|get|fetch)|^(Read|Grep|Glob|LS|List|Search|WebFetch|WebSearch)"; "")) then
    # Patterns and include lists reach files too, so look at every string.
    {kind: "read", paths: [$in | strings[] | split("\n")[]]}
  else
    {kind: "write", paths: ($paths + [$patches[] | patch_paths[]])}
  end
