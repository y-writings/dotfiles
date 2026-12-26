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

  install-features-docs =
    pkgs.runCommand "install-features-docs-check"
      {
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        python3 - <<'PY'
        from pathlib import Path

        root = Path("${../../..}")
        features = []
        for line in (root / "nix/install-features.nix").read_text().splitlines():
            line = line.strip().strip('"')
            if line and not line.startswith(("[", "]", "#")):
                features.append(line)

        if not features:
            raise SystemExit("nix/install-features.nix must list at least one feature")

        required_files = [
            root / "docs/optional-features.md",
            root / "script/create-user-toml.sh",
            root / "nix/darwin/homebrew/features.nix",
            root / "nix/user.toml.template",
        ]
        missing = []
        for path in required_files:
            text = path.read_text()
            for feature in features:
                if feature not in text:
                    missing.append(f"{path.relative_to(root)} is missing feature {feature}")

        user_nix = (root / "nix/user.nix").read_text()
        if "import ./install-features.nix" not in user_nix:
            missing.append("nix/user.nix must import ./install-features.nix")

        if missing:
            raise SystemExit("Install feature lists drifted:\n" + "\n".join(missing))
        PY
        touch "$out"
      '';

  agent-docs-paths =
    pkgs.runCommand "agent-docs-paths-check"
      {
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        python3 - <<'PY'
        import json
        import re
        from pathlib import Path

        root = Path("${../../..}")
        skill = (root / ".agents/skills/install-pkgs/SKILL.md").read_text()
        evals = json.loads((root / ".agents/skills/install-pkgs/evals/evals.json").read_text())

        missing = []
        if "packages-stable.nix" in skill or "packages-stable.nix" in json.dumps(evals):
            missing.append(
                "install-pkgs skill still mentions deleted nix/home/packages-stable.nix"
            )

        mentioned = set(re.findall(r"`((?:nix|script|scripts|docs)/[^`]+)`", skill))
        for path in sorted(mentioned):
            if any(token in path for token in ("*", "<", ">")):
                continue
            if not (root / path).exists():
                missing.append(f"SKILL.md mentions missing path {path}")

        for case in evals.get("evals", []):
            for path in case.get("files", []):
                if not (root / path).exists():
                    missing.append(f"evals.json mentions missing path {path}")

        if missing:
            raise SystemExit("Agent-facing package docs drifted:\n" + "\n".join(missing))
        PY
        touch "$out"
      '';

  git-lfs =
    let
      gitModule = builtins.readFile ../../home/programs/git/default.nix;
    in
    assert pkgs.lib.assertMsg (pkgs.lib.hasInfix "lfs.enable = true" gitModule)
      "programs.git.lfs.enable must be true so git-lfs is installed with the required LFS filters";
    assert pkgs.lib.assertMsg (
      !(pkgs.lib.hasInfix "git-lfs clean" gitModule)
    ) "Do not configure git-lfs filters by hand; enable programs.git.lfs instead";
    pkgs.runCommand "git-lfs-check" { } ''
      touch "$out"
    '';

  zed-keymap =
    pkgs.runCommand "zed-keymap-check"
      {
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        python3 - <<'PY'
        import json
        import re
        from pathlib import Path

        root = Path("${../../..}")
        text = (root / "nix/home/files/zed/keymap.json").read_text()
        data = json.loads(re.sub(r",\s*([}\]])", r"\1", text))

        seen = {}
        duplicates = []
        for index, entry in enumerate(data):
            context = entry.get("context", "")
            for section in ("bindings", "unbind"):
                for key in (entry.get(section) or {}):
                    ident = (context, section, key)
                    if ident in seen:
                        duplicates.append(
                            f"{section} {key!r} in context {context!r} "
                            f"is defined at entries {seen[ident]} and {index}"
                        )
                    else:
                        seen[ident] = index

        if duplicates:
            raise SystemExit(
                "Zed keymap has duplicate context bindings; later entries hide earlier ones:\n"
                + "\n".join(duplicates)
            )
        PY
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
