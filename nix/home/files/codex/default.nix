{
  config,
  lib,
  pkgs,
  ...
}:
let
  files = {
    ".codex/AGENTS.md" = ./AGENTS.md;
    ".codex/quote-nix-build.jq" = ./quote-nix-build.jq;
    ".codex/rules/development.rules" = ./rules/development.rules;
    ".codex/rules/diagnostics.rules" = ./rules/diagnostics.rules;
    ".codex/rules/downloads.rules" = ./rules/downloads.rules;
    ".codex/rules/git.rules" = ./rules/git.rules;
    ".codex/rules/github.rules" = ./rules/github.rules;
    ".codex/rules/obsidian.rules" = ./rules/obsidian.rules;
    ".codex/rules/terraform.rules" = ./rules/terraform.rules;
    ".local/bin/compose-local" = ../bin/compose-local;
    ".local/bin/gh-auth-status" = ../bin/gh-auth-status;
    ".local/bin/git-push-origin" = ../bin/git-push-origin;
    ".local/bin/nix-build-check" = ../bin/nix-build-check;
  };
  ruleFiles = lib.filter (lib.hasPrefix ".codex/rules/") (builtins.attrNames files);
  # Other tools also register hooks here, so keep hooks.json writable and merge our entry.
  installNixBuildHook = pkgs.writeShellScript "install-nix-build-hook" ''
    set -eu
    cd "$HOME/.codex"
    if [[ -L hooks.json ]]; then
      echo "Refusing to replace symlinked hooks.json" >&2
      exit 1
    fi
    input=/dev/null
    if [[ -e hooks.json ]]; then input=hooks.json; fi
    tmp=$(${pkgs.coreutils}/bin/mktemp hooks.json.XXXXXX)
    trap 'rm -f "$tmp"' EXIT
    ${pkgs.jq}/bin/jq -es --arg cmd 'jq -f "$HOME/.codex/quote-nix-build.jq"' '
      if length == 0 then {}
      elif length == 1 and (.[0] | type) == "object" then .[0]
      else error("Invalid hooks.json") end
      | if any(.hooks.PreToolUse[]?.hooks[]?; .command == $cmd) then .
        else .hooks.PreToolUse += [{
          matcher: "^Bash$",
          hooks: [{type: "command", command: $cmd}]
        }] end
    ' "$input" > "$tmp"
    if ! cmp -s "$input" "$tmp"; then
      mv "$tmp" hooks.json
    fi
  '';
in
{
  home.file =
    lib.mapAttrs (target: source: {
      inherit source;
      executable = lib.hasPrefix ".local/bin/" target;
      force = true;
    }) files
    // {
      # Codex follows directory symlinks but skips symlinked SKILL.md files.
      ".codex/skills/git-operation".source = ./skills/git-operation;
    };

  # force skips collision checks, but linkGeneration still backs up regular files.
  home.activation.replaceCodexFiles =
    lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        # Home Manager only removes links. Retire unchanged managed copies too.
        if [[ -n "''${oldGenPath:-}" ]]; then
          for oldRule in "$oldGenPath"/home-files/.codex/rules/*.rules; do
            [[ -f "$oldRule" ]] || continue
            file=".codex/rules/''${oldRule##*/}"
            target="$HOME/$file"
            if [[ ! -e "${config.home-files}/$file" && -f "$target" && ! -L "$target" ]] &&
                cmp -s "$oldRule" "$target"; then
              run ${pkgs.coreutils}/bin/unlink -- "$target"
            fi
          done
          unset oldRule
        fi
        for file in ${lib.escapeShellArgs (builtins.attrNames files)}; do
          target="$HOME/$file"
          if [[ -f "$target" && ! -L "$target" ]]; then
            run ${pkgs.coreutils}/bin/ln -sTf -- "${config.home-files}/$file" "$target"
          fi
        done
        unset file target
      '';

  # Codex skips symlinked .rules during discovery, even though explicit
  # execpolicy checks follow them. Keep the directory writable for default.rules.
  home.activation.installCodexRules = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    for file in ${lib.escapeShellArgs ruleFiles}; do
      run ${pkgs.coreutils}/bin/install -m 0444 -T -- "${config.home-files}/$file" "$HOME/$file"
    done
    unset file
  '';

  home.activation.installNixBuildHook = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${installNixBuildHook}
  '';
}
