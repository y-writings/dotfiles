{
  config,
  lib,
  paths,
  pkgs,
  ...
}:
let
  filesDir = "${paths.dotfilesRoot}/nix/home/files";
in
{
  xdg.enable = true;

  home.file.".codex/AGENTS.md".source = ./codex/AGENTS.md;
  home.file.".codex/rules/development.rules".source = ./codex/rules/development.rules;
  home.file.".codex/rules/diagnostics.rules".source = ./codex/rules/diagnostics.rules;
  home.file.".codex/rules/downloads.rules".source = ./codex/rules/downloads.rules;
  home.file.".codex/rules/git.rules".source = ./codex/rules/git.rules;
  home.file.".codex/rules/github.rules".source = ./codex/rules/github.rules;
  home.file.".codex/rules/obsidian.rules".source = ./codex/rules/obsidian.rules;
  home.file.".codex/rules/terraform.rules".source = ./codex/rules/terraform.rules;
  home.file.".codex/skills/git-operation".source = ./codex/skills/git-operation;

  home.file.".local/bin/gh-auth-status" = {
    source = ./bin/gh-auth-status;
    executable = true;
  };

  home.file.".local/bin/git-push-origin" = {
    source = ./bin/git-push-origin;
    executable = true;
  };

  home.file.".local/bin/wbin" = {
    source = ./bin/wbin;
    executable = true;
  };

  home.file."workspace/bin/README.md".source = ./workspace/bin/README.md;
  home.file."workspace/assets/vscode-custom-css/custom.css".source =
    ./vscode/assets/vscode-custom-css/custom.css;

  home.file.".vrapperrc".source = ./vrapper/.vrapperrc;

  home.file."Library/Application Support/Code/User/settings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${filesDir}/vscode/settings.json";

  home.file."Library/Application Support/Code/User/keybindings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${filesDir}/vscode/keybindings.json";

  xdg.configFile."herdr/config.toml".source = ./herdr/config.toml;
  xdg.configFile."herdr/title_sync.py".source = ./herdr/title_sync.py;

  launchd.agents.herdr-title-sync = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.python3}/bin/python3"
        "${config.xdg.configFile."herdr/title_sync.py".source}"
        "${config.xdg.configHome}/herdr/sessions"
        "${config.xdg.stateHome}/herdr/title-sync"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 10;
    };
  };

  xdg.configFile."zed/settings.json".source = lib.mkDefault ./zed/settings.json;
  xdg.configFile."zed/keymap.json".source = lib.mkDefault ./zed/keymap.json;

  xdg.configFile."karabiner/karabiner.json".source =
    config.lib.file.mkOutOfStoreSymlink "${filesDir}/karabiner/karabiner.json";

  xdg.configFile."rex/init.lua".source =
    config.lib.file.mkOutOfStoreSymlink "${filesDir}/rex/init.lua";

  xdg.configFile."nvim".source = config.lib.file.mkOutOfStoreSymlink "${filesDir}/nvim";
}
