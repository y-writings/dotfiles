# Codex checks the shell text before nix-build-check receives its argv.
# Only rewrite standalone builds with simple flags and flake installables.
def normalize:
  if . == "" or test("\\A--?[a-zA-Z0-9-]+\\z") then .
  else
    (capture("\\A(?<quote>''|'|\"|)(?<ref>(?:\\.|[a-zA-Z0-9_-]+)#[a-zA-Z0-9_.+-]+)\\k<quote>\\z")
     | "'\(.ref)'") // null
  end;

select(.tool_name == "Bash")
| .tool_input.command
| select(startswith("nix-build-check "))
| . as $original
| split(" ")[1:]
| map(normalize)
| select(all(. != null and . != "--profile"))
| (["nix-build-check"] + . | join(" "))
| select(. != $original)
| {hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "allow",
    updatedInput: {command: .}
  }}
