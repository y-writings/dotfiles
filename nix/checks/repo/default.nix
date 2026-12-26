{ pkgs }:
{
  nixfmt =
    pkgs.runCommand "nixfmt-check"
      {
        nativeBuildInputs = [
          pkgs.fd
          pkgs.nixfmt
        ];
      }
      ''
        cd ${../../..}
        fd --extension nix --print0 | xargs -0 nixfmt --check
        touch "$out"
      '';
}
