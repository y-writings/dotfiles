{ pkgs }:
let
  helpers = import ../../helper/user-config.nix { inherit builtins; };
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

  git-identity =
    let
      evalIdentity =
        config: builtins.tryEval (builtins.deepSeq (helpers.requiredGitIdentity config) true);
      validIdentity = helpers.requiredGitIdentity {
        gitIdentity = {
          name = "Public User";
          email = "public@example.com";
        };
      };
      valid = builtins.tryEval (builtins.deepSeq validIdentity validIdentity);
      missing = evalIdentity { };
      wrongType = evalIdentity { gitIdentity = "nope"; };
      emptyName = evalIdentity {
        gitIdentity = {
          name = "";
          email = "public@example.com";
        };
      };
    in
    assert pkgs.lib.assertMsg valid.success "gitIdentity must accept a name and email table";
    assert pkgs.lib.assertMsg (valid.value.name == "Public User") "gitIdentity.name must be preserved";
    assert pkgs.lib.assertMsg (!missing.success) "gitIdentity must be required in user.toml";
    assert pkgs.lib.assertMsg (
      !wrongType.success
    ) "gitIdentity must reject a string; a table with name and email is required";
    assert pkgs.lib.assertMsg (!emptyName.success) "gitIdentity.name must be a non-empty string";
    pkgs.runCommand "git-identity-check" { } ''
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
