{ lib, pkgs, ... }:
let
  wakeEvents = pkgs.runCommandCC "wake-events" { } ''
    $CC -fobjc-arc -fblocks -framework Foundation -framework AppKit -I${./.} ${./wake-events.m} -o "$out"
  '';
in
{
  launchd.agents.wake-check = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    domain = "gui";
    config = {
      ProgramArguments = [
        "/bin/zsh"
        "-f"
        "${./wake-check.zsh}"
        "${wakeEvents}"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
    };
  };
}
