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
  imports = [
    ./codex
    ./wake-check
  ];

  xdg.enable = true;

  home.file.".local/bin/wbin" = {
    source = ./bin/wbin;
    executable = true;
  };

  home.file."workspace/bin/README.md".source = ./workspace/bin/README.md;
  home.file."workspace/assets/vscode-custom-css/custom.css".source =
    ./vscode/assets/vscode-custom-css/custom.css;

  home.file.".vrapperrc".source = ./vrapper/.vrapperrc;

  # Home Manager's backupFileExtension skips existing OrbStack symlinks.
  home.file.".docker/cli-plugins/docker-buildx" = {
    source = "${pkgs.docker-buildx}/bin/docker-buildx";
    force = true;
  };
  home.file.".docker/cli-plugins/docker-compose" = {
    source = "${pkgs.docker-compose}/bin/docker-compose";
    force = true;
  };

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
