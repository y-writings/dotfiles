{
  config,
  lib,
  paths,
  pkgs,
  ...
}:
let
  files = {
    ".codex/AGENTS.md" = ./AGENTS.md;
    ".codex/quote-nix-build.jq" = ./quote-nix-build.jq;
    ".local/bin/compose-local" = ../bin/compose-local;
    ".local/bin/gh-auth-status" = ../bin/gh-auth-status;
    ".local/bin/git-push-origin" = ../bin/git-push-origin;
    ".local/bin/nix-build-check" = ../bin/nix-build-check;
  };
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
      # Codex discovers regular files through directory links and writes default.rules here.
      ".codex/rules".source =
        config.lib.file.mkOutOfStoreSymlink "${paths.dotfilesRoot}/nix/home/files/codex/rules";
      ".codex/skills/git-operation".source = ./skills/git-operation;
    };

  # force skips collision checks, but linkGeneration still backs up regular files.
  home.activation.replaceCodexFiles =
    lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        # Preserve local approvals before Home Manager backs up the old directory.
        rulesDir="$newGenPath/home-files/.codex/rules"
        oldDefault="$HOME/.codex/rules/default.rules"
        newDefault="$rulesDir/default.rules"
        if [[ ! -d "$rulesDir" || ! -w "$rulesDir" ]]; then
          errorEcho "Codex rules directory is missing or not writable: $rulesDir"
          exit 1
        fi
        if [[ ! -L "$HOME/.codex/rules" && ( -e "$oldDefault" || -L "$oldDefault" ) ]]; then
          if [[ -L "$oldDefault" || ! -f "$oldDefault" || -L "$newDefault" ]]; then
            errorEcho "Expected regular files for Codex approvals: $oldDefault and $newDefault"
            exit 1
          elif [[ ! -e "$newDefault" ]]; then
            run ${pkgs.coreutils}/bin/cp -T --update=none-fail -- "$oldDefault" "$newDefault"
          elif [[ ! -f "$newDefault" ]] || ! cmp -s "$oldDefault" "$newDefault"; then
            errorEcho "Conflicting Codex approvals. Compare $oldDefault and $newDefault before retrying."
            exit 1
          fi
        fi
        unset rulesDir oldDefault newDefault
        for file in ${lib.escapeShellArgs (builtins.attrNames files)}; do
          target="$HOME/$file"
          if [[ -f "$target" && ! -L "$target" ]]; then
            run ${pkgs.coreutils}/bin/ln -sTf -- "${config.home-files}/$file" "$target"
          fi
        done
        unset file target
      '';

  home.activation.installNixBuildHook = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${installNixBuildHook}
  '';
}
