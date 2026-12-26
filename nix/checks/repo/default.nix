{ pkgs }:
let
  sanitize = import ../../helper/sanitize.nix { inherit builtins; };
  allowlist = [
    "productivity"
    "tailscale"
  ];
  evalAllowlist =
    value:
    builtins.tryEval (
      sanitize.sanitizeStringListAllowlist {
        inherit value allowlist;
        fieldName = "enabledInstallFeatures";
      }
    );
  accepted = evalAllowlist [
    "productivity"
    "tailscale"
  ];
  unknownRejected = evalAllowlist [
    "productivity"
    "tailscal"
  ];
  nonStringRejected = evalAllowlist [
    "productivity"
    1
  ];
in
{
  install-features-allowlist =
    assert pkgs.lib.assertMsg accepted.success "enabledInstallFeatures must accept known feature names";
    assert pkgs.lib.assertMsg (
      accepted.value == [
        "productivity"
        "tailscale"
      ]
    ) "enabledInstallFeatures must keep known feature names";
    assert pkgs.lib.assertMsg (
      !unknownRejected.success
    ) "enabledInstallFeatures must reject unknown names such as tailscal instead of dropping them";
    assert pkgs.lib.assertMsg (
      !nonStringRejected.success
    ) "enabledInstallFeatures must reject non-string values instead of dropping them";
    pkgs.runCommand "install-features-allowlist-check" { } ''
      touch "$out"
    '';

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
