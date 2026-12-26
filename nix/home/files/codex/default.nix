{
  config,
  lib,
  pkgs,
  ...
}:
let
  files = {
    ".codex/AGENTS.md" = ./AGENTS.md;
    ".codex/rules/development.rules" = ./rules/development.rules;
    ".codex/rules/diagnostics.rules" = ./rules/diagnostics.rules;
    ".codex/rules/downloads.rules" = ./rules/downloads.rules;
    ".codex/rules/git.rules" = ./rules/git.rules;
    ".codex/rules/github.rules" = ./rules/github.rules;
    ".codex/rules/obsidian.rules" = ./rules/obsidian.rules;
    ".codex/rules/terraform.rules" = ./rules/terraform.rules;
    ".local/bin/gh-auth-status" = ../bin/gh-auth-status;
    ".local/bin/git-push-origin" = ../bin/git-push-origin;
    ".local/bin/nix-build-check" = ../bin/nix-build-check;
  };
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
        for file in ${lib.escapeShellArgs (builtins.attrNames files)}; do
          target="$HOME/$file"
          if [[ -f "$target" && ! -L "$target" ]]; then
            run ${pkgs.coreutils}/bin/ln -sTf -- "${config.home-files}/$file" "$target"
          fi
        done
        unset file target
      '';
}
