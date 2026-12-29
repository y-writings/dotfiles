{
  inputs,
  hostSystem,
  githubPackages,
  homeModule,
  mkDarwinSystem,
}:
let
  username = "public";
  homeDir = "/Users/${username}";
  workspacePath = "${homeDir}/workspace";
  ghqRootPath = "${workspacePath}/repos";
  dotfilesRoot = "${../..}";
  paths = {
    inherit
      homeDir
      dotfilesRoot
      workspacePath
      ghqRootPath
      ;
  };

  pkgs = import inputs.nixpkgs {
    system = hostSystem;
    config.allowUnfree = true;
  };

  homeArgs = {
    inherit
      inputs
      paths
      ;
    gitIdentity = {
      name = "Public User";
      email = "public@example.com";
    };
    secrets = { };
  };

  baseSystemArgs = {
    system = hostSystem;
    inherit
      username
      paths
      ;
    gitIdentity = {
      name = "Public User";
      email = "public@example.com";
    };
    enabledInstallFeatures = [ ];
    secrets = { };
  };

  overlayMarker = "private-overlay-marker";

  homeConfiguration =
    extraModules:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = homeArgs;
      modules = [
        homeModule
        {
          home = {
            inherit username;
            homeDirectory = paths.homeDir;
            stateVersion = "25.11";
          };
        }
      ]
      ++ extraModules;
    };

  lazygitSettings = (import ../home/programs/lazygit { inherit pkgs; }).programs.lazygit.settings;
in
{
  exported-home-base = (homeConfiguration [ ]).activationPackage;

  codex-file-replacement =
    let
      cfg = (homeConfiguration [ ]).config;
      inherit (cfg.home) activation;
    in
    pkgs.runCommand "codex-file-replacement-check" { nativeBuildInputs = [ pkgs.gettext ]; } ''
      export HOME="$TMPDIR/home" HOME_MANAGER_BACKUP_EXT=backup
      newGenPath="$TMPDIR/generation"
      skill="$HOME/.codex/skills/git-operation"
      mkdir -p "$newGenPath" "$HOME/.codex/rules" "$skill/scripts" "$HOME/.local/bin"
      # Stand in for the writable checkout while exercising Home Manager's links.
      test ${cfg.home-files}/.codex/rules -ef "${dotfilesRoot}/nix/home/files/codex/rules"
      checkout="$TMPDIR/checkout"
      cp -R ${cfg.home-files}/.codex/rules/ "$checkout"
      cp -R ${cfg.home-files} "$newGenPath/home-files"
      chmod u+w "$checkout" "$newGenPath/home-files/.codex"
      ln -sfnT "$checkout" "$newGenPath/home-files/.codex/rules"
      # The previous generation linked the two files individually.
      oldGenPath="$TMPDIR/old-generation"
      oldSkill="$oldGenPath/home-files/.codex/skills/git-operation"
      mkdir -p "$oldSkill/scripts"
      for path in SKILL.md scripts/check.py; do
        ln -s "${../home/files/codex/skills/git-operation}/$path" "$oldSkill/$path"
        ln -s "$oldSkill/$path" "$skill/$path"
      done
      mkdir -p "$oldGenPath/home-files/.codex/rules"
      echo obsolete > "$oldGenPath/home-files/.codex/rules/obsolete.rules"
      cp "$oldGenPath/home-files/.codex/rules/obsolete.rules" "$HOME/.codex/rules/"
      echo keep > "$HOME/.codex/rules/default.rules"
      ln -s "${cfg.home-files}/.codex/rules/development.rules" "$HOME/.codex/rules/development.rules"
      echo old > "$HOME/.codex/rules/git.rules"
      echo original > "$HOME/.local/bin/wbin"
      targets=(.codex/AGENTS.md .local/bin/git-push-origin)
      for path in "''${targets[@]}"; do
        echo old > "$HOME/$path"
      done

      ${cfg.lib.bash.initHomeManagerLib}
      ${activation.checkLinkTargets.data}
      replaceCodexFiles() {
        ${activation.replaceCodexFiles.data}
      }
      echo local > "$checkout/default.rules"
      if (replaceCodexFiles) > "$TMPDIR/conflict" 2>&1; then
        echo "Conflicting default.rules must stop migration" >&2
        exit 1
      fi
      grep -q 'default.rules' "$TMPDIR/conflict"
      grep -qx local "$checkout/default.rules"
      grep -qx keep "$HOME/.codex/rules/default.rules"
      unlink "$checkout/default.rules"
      replaceCodexFiles
      ${activation.linkGeneration.data}

      echo '{"hooks":{"SessionStart":[{"hooks":[{"command":"keep"}]}]}}' > "$HOME/.codex/hooks.json"
      ${activation.installNixBuildHook.data}
      ${activation.installNixBuildHook.data}
      ${pkgs.jq}/bin/jq -e '
        .hooks.SessionStart[0].hooks[0].command == "keep" and
        (.hooks.PreToolUse | length) == 1 and
        .hooks.PreToolUse[0].hooks[0].command == "jq -f \"$HOME/.codex/quote-nix-build.jq\""
      ' "$HOME/.codex/hooks.json"

      test -L "$skill"
      test "$skill" -ef "${cfg.home-files}/.codex/skills/git-operation"
      for path in SKILL.md scripts/check.py; do
        test -L "$skill.backup/$path"
        test ! -L "$skill/$path"
        cmp "${../home/files/codex/skills/git-operation}/$path" "$skill/$path"
      done
      for path in "''${targets[@]}"; do
        test -L "$HOME/$path"
        test "$HOME/$path" -ef "${cfg.home-files}/$path"
        test ! -e "$HOME/$path.backup"
      done
      rules="$HOME/.codex/rules"
      test -L "$rules"
      test "$rules" -ef "$checkout"
      test ! -L "$rules/git.rules"
      cmp ${../home/files/codex/rules/git.rules} "$rules/git.rules"
      test ! -e "$rules/obsolete.rules"
      grep -qx old "$rules.backup/git.rules"
      grep -qx keep "$rules.backup/default.rules"
      grep -qx keep "$rules/default.rules"
      echo updated > "$rules/default.rules"
      replaceCodexFiles
      grep -qx updated "$checkout/default.rules"
      grep -qx original "$HOME/.local/bin/wbin.backup"
      touch "$out"
    '';

  codex-download =
    let
      files = (homeConfiguration [ ]).config.home-files;
    in
    pkgs.runCommand "codex-download-check"
      {
        nativeBuildInputs = [
          pkgs.codex
          pkgs.jq
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"
        rules=${files}/.codex/rules/downloads.rules
        decision() {
          codex execpolicy check --rules "$rules" -- "$@" | jq -er '.decision // "unmatched"'
        }
        test "$(decision hf download org/model --local-dir ./models)" = allow
        test "$(decision gh release download v1 --repo org/repo --dir ./assets)" = allow
        test "$(decision hf upload org/model model.bin)" = unmatched
        test "$(decision gh release upload v1 file.zip)" = unmatched
        test "$(decision download https://github.com/org/repo/file file)" = unmatched
        test "$(decision curl -fsSL https://github.com/org/repo/file)" = prompt
        test "$(decision curl -fLsS --proto =https -o file https://example.org)" = prompt
        touch "$out"
      '';

  codex-compose-local =
    let
      files = (homeConfiguration [ ]).config.home-files;
      dockerMock = pkgs.writeShellScriptBin "docker" ''
        printf '%s\n' "$@" > "$TMPDIR/docker-args"
      '';
    in
    pkgs.runCommand "codex-compose-local-check"
      {
        nativeBuildInputs = [
          dockerMock
          pkgs.codex
          pkgs.jq
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"
        wrapper=${files}/.local/bin/compose-local
        rules=${files}/.codex/rules/development.rules
        decision() {
          codex execpolicy check --rules "$rules" -- "$@" | jq -er '.decision // "unmatched"'
        }
        test "$(decision compose-local -p demo -f compose.yml up --build)" = allow
        test "$(decision docker compose -p demo push)" = unmatched
        test "$(decision docker compose push)" = forbidden

        accept() {
          "$wrapper" "$@"
          printf '%s\n' compose "$@" > expected
          diff expected "$TMPDIR/docker-args"
          rm "$TMPDIR/docker-args"
        }
        reject() {
          local status=0
          "$wrapper" "$@" 2>/dev/null || status=$?
          test "$status" = 2
          test ! -e "$TMPDIR/docker-args"
        }
        accept -p demo -f compose.yml -f "local override.yml" --env-file base.env --env-file test.env up --build -d
        accept --project-name=demo --file=compose.yml --profile test run --rm app echo "two words"
        accept -f compose.yml exec -T db sh -c 'echo "$HOME"'
        accept --env-file=test.env build --no-cache app
        accept config --quiet
        accept stop test-postgres
        accept rm -sf test-postgres
        accept down -v
        reject
        reject -f
        reject -p --file up
        reject --unknown up
        reject -p demo push
        reject --profile=test publish
        reject -f compose.yml build app --push
        reject build --push=true
        reject config --output file
        touch "$out"
      '';

  codex-gh-auth-status =
    let
      files = (homeConfiguration [ ]).config.home-files;
      ghMock = pkgs.writeShellScriptBin "gh" ''
        printf '%s\n' "$@" > "$TMPDIR/gh-args"
      '';
    in
    pkgs.runCommand "codex-gh-auth-status-check"
      {
        nativeBuildInputs = [
          ghMock
          pkgs.codex
          pkgs.jq
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"
        wrapper=${files}/.local/bin/gh-auth-status
        rules=${files}/.codex/rules/github.rules
        decision() {
          codex execpolicy check --rules "$rules" -- "$@" | jq -er .decision
        }
        test "$(decision gh auth status)" = forbidden
        test "$(decision gh auth status -a -t)" = forbidden
        test "$(decision gh-auth-status --active)" = allow
        test "$(decision gh pr view)" = allow

        "$wrapper" --active -h github.com --json hosts --jq '.hosts | keys'
        printf '%s\n' auth status --active -h github.com --json hosts --jq '.hosts | keys' > expected
        diff expected "$TMPDIR/gh-args"
        rm "$TMPDIR/gh-args"
        for flag in --show-token --show-token=true -t -at -t=true --unknown; do
          status=0
          "$wrapper" --hostname github.com "$flag" 2>/dev/null || status=$?
          test "$status" = 2
          test ! -e "$TMPDIR/gh-args"
        done
        touch "$out"
      '';

  codex-nix-build =
    let
      files = (homeConfiguration [ ]).config.home-files;
      nixMock = pkgs.writeShellScriptBin "nix" ''
        printf '%s\n' "$@" > "$TMPDIR/nix-args"
      '';
    in
    pkgs.runCommand "codex-nix-build-check"
      {
        nativeBuildInputs = [
          nixMock
          pkgs.codex
          pkgs.jq
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"
        wrapper=${files}/.local/bin/nix-build-check
        rules=${files}/.codex/rules/development.rules
        decision() {
          codex execpolicy check --rules "$rules" -- "$@" | jq -er .decision
        }
        test "$(decision nix build --no-link .#app)" = forbidden
        test "$(decision nix build .#app --profile profile)" = forbidden
        test "$(decision nix-build-check --no-link .#app)" = allow
        test "$(decision nix eval .#app)" = allow

        rewrite() {
          jq -n --arg command "$1" '{tool_name:"Bash", tool_input:{command:$command}}' |
            jq -f ${files}/.codex/quote-nix-build.jq |
            jq -r '.hookSpecificOutput.updatedInput.command'
        }
        test "$(rewrite "nix-build-check --no-link .#app 'nixpkgs#hello' .#checks.aarch64-darwin.test")" = \
          "nix-build-check --no-link '.#app' 'nixpkgs#hello' '.#checks.aarch64-darwin.test'"
        test "$(rewrite 'nix-build-check ".#app"')" = "nix-build-check '.#app'"
        quote="'"
        test "$(rewrite "nix-build-check $quote$quote.#app$quote$quote")" = "nix-build-check '.#app'"
        test -z "$(rewrite "nix-build-check '.#app")"
        test -z "$(rewrite "nix-build-check '.#app'")"
        test -z "$(rewrite 'nix-build-check .#app && echo done')"
        test -z "$(rewrite 'nix-build-check --profile result .#app')"
        test -z "$(rewrite 'nix-build-check .#app $target')"
        test -z "$(rewrite 'nix build .#app')"

        "$wrapper" --no-link .#app --argstr name "two words"
        printf '%s\n' build --no-link .#app --argstr name "two words" > expected
        diff expected "$TMPDIR/nix-args"
        rm "$TMPDIR/nix-args"
        reject() {
          local status=0
          "$wrapper" "$@" 2>/dev/null || status=$?
          test "$status" = 2
          test ! -e "$TMPDIR/nix-args"
        }
        reject --profile profile .#app
        reject .#app --profile profile
        reject --no-link .#app --profile=profile
        touch "$out"
      '';

  codex-git-push-origin =
    let
      files = (homeConfiguration [ ]).config.home-files;
    in
    pkgs.runCommand "codex-git-push-origin-check" { nativeBuildInputs = [ pkgs.git ]; } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      git init --bare -q "$TMPDIR/remote.git"
      git init -q -b feature/demo work
      cd work
      git config user.name Test
      git config user.email test@example.com
      git config push.followTags true
      git remote add origin "$TMPDIR/remote.git"
      git commit --allow-empty -qm initial
      git tag -a v1 -m release
      ${files}/.local/bin/git-push-origin
      test "$(git -C "$TMPDIR/remote.git" for-each-ref --format='%(refname)')" = refs/heads/feature/demo
      test "$(git rev-parse --abbrev-ref '@{upstream}')" = origin/feature/demo
      touch "$out"
    '';

  codex-git-operation =
    let
      files = (homeConfiguration [ ]).config.home-files;
    in
    pkgs.runCommand "codex-git-operation-check"
      {
        nativeBuildInputs = [
          pkgs.codex
          pkgs.python3
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        export CODEX_HOME="$HOME/.codex"
        mkdir -p "$TMPDIR/rules" "$CODEX_HOME/skills"
        ln -s "$TMPDIR/rules" "$CODEX_HOME/rules"
        cp ${files}/.codex/rules/git.rules "$CODEX_HOME/rules/git.rules"
        skill="$CODEX_HOME/skills/git-operation"
        ln -s ${files}/.codex/skills/git-operation "$skill"
        test -f ${files}/.codex/AGENTS.md
        codex debug prompt-input > "$TMPDIR/prompt.json"
        grep -Fq 'git-operation/SKILL.md' "$TMPDIR/prompt.json"
        grep -Fq 'push-origin' "$TMPDIR/prompt.json"

        expect() {
          local status=0 decision expected="$1" code="$2"
          shift 2
          decision=$(python3 -I "$skill/scripts/check.py" "$@") || status=$?
          test "$decision" = "$expected" && test "$status" = "$code" || {
            echo "Expected $expected ($code), got $decision ($status) for $*" >&2
            exit 1
          }
        }

        expect allow 0 git push-origin feature/demo
        expect prompt 1 git push --force origin main
        expect unmatched 1 git status --porcelain
        expect unmatched 1 git rev-parse --show-toplevel
        expect unmatched 1 git remote get-url --push origin
        expect prompt 1 git remote remove origin
        expect unmatched 1 git remote -v set-url origin https://example.invalid/repo.git
        expect unmatched 1 git reflog
        expect unmatched 1 git reflog list
        expect unmatched 1 git reflog exists HEAD
        expect allow 0 git reflog show
        expect prompt 1 git reflog expire --all
        expect "" 2 echo git status
        echo 'prefix_rule(pattern = ["git", "diff", "--", "two words"], decision = "forbidden")' > "$CODEX_HOME/rules/extra.rules"
        expect forbidden 1 git diff -- "two words"
        expect allow 0 git diff -- two words
        echo 'invalid(' > "$CODEX_HOME/rules/extra.rules"
        expect "" 2 git status
        touch "$out"
      '';

  bootstrap =
    pkgs.runCommand "bootstrap-check"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.python3
        ];
      }
      ''
        python3 ${./bootstrap.py} ${../../script/bootstrap.sh}
        touch "$out"
      '';

  wake-check =
    let
      agent = (homeConfiguration [ ]).config.launchd.agents.wake-check;
      args = agent.config.ProgramArguments;
    in
    assert agent.enable && agent.config.RunAtLoad && agent.config.KeepAlive;
    assert agent.domain == "gui" && agent.config.Label == "org.nix-community.home.wake-check";
    assert
      pkgs.lib.take 2 args == [
        "/bin/zsh"
        "-f"
      ];
    pkgs.runCommand "wake-check-test" { nativeBuildInputs = [ pkgs.zsh ]; } ''
      test -x ${builtins.elemAt args 3}
      zsh -f ${./wake-check.zsh} ${builtins.elemAt args 2}
      touch "$out"
    '';

  herdr-title-sync =
    let
      home = (homeConfiguration [ ]).config;
      agent = home.launchd.agents.herdr-title-sync;
    in
    assert agent.enable && agent.config.RunAtLoad && agent.config.KeepAlive;
    assert agent.config.Label == "org.nix-community.home.herdr-title-sync";
    assert
      agent.config.ProgramArguments == [
        "${pkgs.python3}/bin/python3"
        "${home.xdg.configFile."herdr/title_sync.py".source}"
        "${home.xdg.configHome}/herdr/sessions"
        "${home.xdg.stateHome}/herdr/title-sync"
      ];
    pkgs.runCommand "herdr-title-sync-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
      python3 -B -m unittest discover -s ${../home/files/herdr} -v
      touch "$out"
    '';

  dbeaver-vrapper = import ./dbeaver-vrapper.nix {
    inherit pkgs;
    systemConfig = (mkDarwinSystem baseSystemArgs).config;
  };

  github-package-management =
    let
      configuration = homeConfiguration [ ];
      homePackagePaths = map (package: package.outPath) configuration.config.home.packages;
      githubPackageNames = builtins.attrNames githubPackages;
      githubPackageBulkUpdateFlags = pkgs.lib.mapAttrs (
        _: package: package.passthru.updateWithBulkUpdater or null
      ) githubPackages;
      driftlinePath = inputs.driftline.packages.${hostSystem}.driftline.outPath;
      countHomePackagePath =
        path: builtins.length (builtins.filter (homePath: homePath == path) homePackagePaths);
      githubPackageHomeCounts = builtins.listToAttrs (
        map (name: {
          inherit name;
          value = countHomePackagePath githubPackages.${name}.outPath;
        }) githubPackageNames
      );
      invalidGithubPackageHomeCounts = pkgs.lib.filterAttrs (
        _: count: count != 1
      ) githubPackageHomeCounts;
      driftlineHomeCount = countHomePackagePath driftlinePath;
    in
    assert pkgs.lib.assertMsg (githubPackageNames != [ ]) "githubPackages must not be empty";
    assert pkgs.lib.assertMsg (builtins.all builtins.isBool (
      builtins.attrValues githubPackageBulkUpdateFlags
    )) "Every GitHub package must define boolean passthru.updateWithBulkUpdater metadata";
    assert pkgs.lib.assertMsg githubPackageBulkUpdateFlags.difit
      "difit must be included in bulk updates";
    assert pkgs.lib.assertMsg (
      !(githubPackages ? driftline)
    ) "githubPackages must not contain driftline";
    assert pkgs.lib.assertMsg (invalidGithubPackageHomeCounts == { })
      "GitHub packages must appear exactly once in home.packages; offending counts: ${builtins.toJSON invalidGithubPackageHomeCounts}";
    assert pkgs.lib.assertMsg (driftlineHomeCount == 1)
      "driftline must appear exactly once in home.packages; observed count: ${toString driftlineHomeCount}";
    pkgs.runCommand "github-package-management-check" { } ''
      touch "$out"
    '';

  github-package-update-script =
    let
      script = ../../scripts/update-github-packages.sh;
      fakeGit = pkgs.writeShellScriptBin "git" ''
        if [ "$*" = "rev-parse --show-toplevel" ]; then
          printf '%s\n' "$TEST_REPO_ROOT"
        else
          printf 'Unexpected git arguments: %s\n' "$*" >&2
          exit 1
        fi
      '';
      fakeNix = pkgs.writeShellScriptBin "nix" ''
        if [[ "$*" == *"builtins.currentSystem"* ]]; then
          printf '%s\n' 'aarch64-darwin'
        else
          printf '%s\n' "$TEST_PACKAGE_UPDATE_FLAGS"
        fi
      '';
      fakeNixUpdate = pkgs.writeShellScriptBin "nix-update" ''
        printf '%s\n' "$1" >> "$TEST_UPDATE_LOG"
      '';
      fakeNixfmt = pkgs.writeShellScriptBin "nixfmt" ''
        exit 0
      '';
    in
    pkgs.runCommand "github-package-update-script-check"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.jq
          pkgs.shellcheck
          fakeGit
          fakeNix
          fakeNixUpdate
          fakeNixfmt
        ];
      }
      ''
        bash -n ${script}
        shellcheck ${script}

        export TEST_REPO_ROOT="$TMPDIR/repo"
        export TEST_UPDATE_LOG="$TMPDIR/updates"
        mkdir -p "$TEST_REPO_ROOT"

        export TEST_PACKAGE_UPDATE_FLAGS='{"enabled-package-a":true,"enabled-package-b":true,"disabled-package":false}'
        ${script} > "$TMPDIR/output"
        test "$(cat "$TEST_UPDATE_LOG")" = "$(printf 'enabled-package-a\nenabled-package-b')"
        grep -Fq 'Updating enabled-package-a' "$TMPDIR/output"
        grep -Fq 'Updating enabled-package-b' "$TMPDIR/output"
        grep -Fq 'Skipping disabled-package (bulk updates disabled)' "$TMPDIR/output"

        : > "$TEST_UPDATE_LOG"
        export TEST_PACKAGE_UPDATE_FLAGS='{"enabled-package-a":false,"enabled-package-b":false}'
        ${script} > "$TMPDIR/all-disabled-output"
        test ! -s "$TEST_UPDATE_LOG"
        grep -Fq 'No GitHub packages enabled for bulk updates' "$TMPDIR/all-disabled-output"

        touch "$out"
      '';

  rex =
    let
      systemConfig = (mkDarwinSystem baseSystemArgs).config;
      homeConfig = systemConfig.home-manager.users.${username};
      caskNames = map (
        cask: if builtins.isString cask then cask else cask.name
      ) systemConfig.homebrew.casks;
      init = homeConfig.xdg.configFile."rex/init.lua";
    in
    assert builtins.elem "rex-app" caskNames;
    assert init.enable;
    assert builtins.pathExists ../home/files/rex/init.lua;
    assert !(homeConfig.home.sessionVariables ? TERM);
    assert !(homeConfig.programs.zsh.sessionVariables ? TERM);
    pkgs.runCommand "rex-check" { } ''
      test "$(readlink ${init.source})" = "${dotfilesRoot}/nix/home/files/rex/init.lua"
      touch "$out"
    '';

  bottom-color-scheme =
    let
      configuration = homeConfiguration [ ];
      bottomConfig = configuration.config.programs.bottom;
      widgetStyles = bottomConfig.settings.styles.widgets;
    in
    assert bottomConfig.enable;
    assert bottomConfig.package.pname == "bottom";
    assert widgetStyles.selected_border_colour == "#ff9e64";
    assert widgetStyles.selected_text.colour == "#1a1b26";
    assert widgetStyles.selected_text.bg_colour == "#ff9e64";
    assert widgetStyles.selected_text.bold;
    assert !(widgetStyles ? bg_colour);
    pkgs.runCommand "bottom-color-scheme-check" { } ''
      touch "$out"
    '';

  git-wt-integration =
    let
      configuration = homeConfiguration [ ];
    in
    assert configuration.config.programs.git.settings.wt.basedir == ".worktrees";
    assert configuration.config.programs.git.settings.rerere.enabled;
    assert configuration.config.programs.git.settings.pull.rebase;
    assert configuration.config.programs.git.settings.pull.autoStash;
    assert pkgs.lib.hasPrefix "eval \"$(git wt --init zsh)\""
      configuration.config.programs.zsh.initContent;
    pkgs.runCommand "git-wt-integration-check" { } ''
      touch "$out"
    '';

  lazygit-retime-commits =
    let
      retimeCommand = builtins.head lazygitSettings.customCommands;
      command = retimeCommand.command;
      commandTemplate = builtins.toFile "lazygit-retime-command.sh" command;
    in
    assert pkgs.lib.hasInfix "以降のコミットID" (builtins.head retimeCommand.prompts).body;
    assert pkgs.lib.hasInfix "{{.SelectedCommit.Hash}}" command;
    assert !pkgs.lib.hasInfix "SelectedCommitRange" command;
    assert !pkgs.lib.hasInfix "filter-branch" command;
    assert !pkgs.lib.hasInfix "refs/lazygit" command;
    assert pkgs.lib.hasInfix "git rev-list --merges" command;
    assert pkgs.lib.hasInfix "--root" command;
    assert pkgs.lib.hasInfix "--allow-empty" command;
    assert pkgs.lib.hasInfix "--no-autosquash" command;
    assert pkgs.lib.hasInfix "--no-autostash" command;
    assert pkgs.lib.hasInfix "--no-update-refs" command;
    pkgs.runCommand "lazygit-retime-commits-check"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.git
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"

        make_repo() {
            repo="$1"
            git init -q "$repo"
            git -C "$repo" config user.name Test
            git -C "$repo" config user.email test@example.com
            GIT_AUTHOR_DATE='2024-01-01T00:00:00Z' GIT_COMMITTER_DATE='2024-01-01T00:00:00Z' git -C "$repo" commit --allow-empty -qm one
            GIT_AUTHOR_DATE='2024-01-02T00:00:00Z' GIT_COMMITTER_DATE='2024-01-02T00:00:00Z' git -C "$repo" commit --allow-empty -qm two
            GIT_AUTHOR_DATE='2024-01-03T00:00:00Z' GIT_COMMITTER_DATE='2024-01-03T00:00:00Z' git -C "$repo" commit --allow-empty -qm three
            GIT_AUTHOR_DATE='2024-01-04T00:00:00Z' GIT_COMMITTER_DATE='2024-01-04T00:00:00Z' git -C "$repo" commit --allow-empty -qm four
          }

          run_command() {
            repo="$1"
            selected="$2"
            script="$TMPDIR/retime.sh"
            ${pkgs.gnused}/bin/sed \
              -e "s#{{.SelectedCommit.Hash}}#$selected#g" \
              ${commandTemplate} > "$script"
            chmod +x "$script"
            (
              cd "$repo"
              ${pkgs.bash}/bin/bash "$script"
            )
          }

        assert_date() {
          repo="$1"
          revision="$2"
          expected_author="$3"
          expected_committer="$4"
          test "$(git -C "$repo" show -s --format=%aI "$revision")" = "$expected_author"
          test "$(git -C "$repo" show -s --format=%cI "$revision")" = "$expected_committer"
        }

        unreachable_repo="$TMPDIR/unreachable"
        make_repo "$unreachable_repo"
        unreachable_branch=$(git -C "$unreachable_repo" branch --show-current)
        git -C "$unreachable_repo" branch topic HEAD~3
        git -C "$unreachable_repo" switch -q topic
        git -C "$unreachable_repo" commit --allow-empty -qm topic
        unreachable_selected=$(git -C "$unreachable_repo" rev-parse HEAD)
        git -C "$unreachable_repo" switch -q "$unreachable_branch"
        unreachable_tip=$(git -C "$unreachable_repo" rev-parse HEAD)
        if run_command "$unreachable_repo" "$unreachable_selected"; then
          printf '%s\n' 'accepted a commit outside the current branch' >&2
          exit 1
        fi
        test "$(git -C "$unreachable_repo" rev-parse HEAD)" = "$unreachable_tip"

        dirty_repo="$TMPDIR/dirty"
        make_repo "$dirty_repo"
        printf '%s\n' clean > "$dirty_repo/tracked"
        git -C "$dirty_repo" add tracked
        git -C "$dirty_repo" commit -qm tracked
        dirty_tip=$(git -C "$dirty_repo" rev-parse HEAD)
        git -C "$dirty_repo" config rebase.autoStash true
        printf '%s\n' modified > "$dirty_repo/tracked"
        dirty_selected=$(git -C "$dirty_repo" rev-parse HEAD~2)
        if run_command "$dirty_repo" "$dirty_selected"; then
          printf '%s\n' accepted a dirty worktree >&2
          exit 1
        fi
        test "$(git -C "$dirty_repo" rev-parse HEAD)" = "$dirty_tip"

        merge_repo="$TMPDIR/merge"
        make_repo "$merge_repo"
        merge_branch=$(git -C "$merge_repo" branch --show-current)
        merge_selected=$(git -C "$merge_repo" rev-parse HEAD~2)
        git -C "$merge_repo" switch -qc side "$merge_selected"
        printf '%s\n' side > "$merge_repo/side"
        git -C "$merge_repo" add side
        git -C "$merge_repo" commit -qm side
        git -C "$merge_repo" switch -q "$merge_branch"
        git -C "$merge_repo" merge --no-ff -qm merge side
        merge_graph=$(git -C "$merge_repo" log --format='%H %P')
        if run_command "$merge_repo" "$merge_selected"; then
          printf '%s\n' 'accepted a range containing a merge commit' >&2
          exit 1
        fi
        test "$(git -C "$merge_repo" log --format='%H %P')" = "$merge_graph"
        test -z "$(git -C "$merge_repo" status --porcelain)"

        retime_repo="$TMPDIR/retime"
        make_repo "$retime_repo"
        selected=$(git -C "$retime_repo" rev-parse HEAD~2)
        older=$(git -C "$retime_repo" rev-parse "$selected^")
        old_tip=$(git -C "$retime_repo" rev-parse HEAD)
        run_command "$retime_repo" "$selected"

        test "$(git -C "$retime_repo" rev-parse HEAD~3)" = "$older"
        assert_date "$retime_repo" HEAD~3 '2024-01-01T00:00:00Z' '2024-01-01T00:00:00Z'
        test "$(git -C "$retime_repo" rev-parse HEAD)" != "$old_tip"

        rewrite_date=$(git -C "$retime_repo" show -s --format=%aI HEAD~2)
        test "$rewrite_date" != '2024-01-02T00:00:00Z'
        assert_date "$retime_repo" HEAD~2 "$rewrite_date" "$rewrite_date"
        assert_date "$retime_repo" HEAD~1 "$rewrite_date" "$rewrite_date"
        assert_date "$retime_repo" HEAD "$rewrite_date" "$rewrite_date"

        autosquash_repo="$TMPDIR/autosquash"
        make_repo "$autosquash_repo"
        git -C "$autosquash_repo" commit --allow-empty -qm 'fixup! two'
        git -C "$autosquash_repo" config rebase.autoSquash true
        autosquash_selected=$(git -C "$autosquash_repo" rev-parse HEAD~3)
        autosquash_subjects=$(git -C "$autosquash_repo" log --format=%s)
        run_command "$autosquash_repo" "$autosquash_selected"

        test "$(git -C "$autosquash_repo" rev-list --count HEAD)" = 5
        test "$(git -C "$autosquash_repo" log --format=%s)" = "$autosquash_subjects"

        update_refs_repo="$TMPDIR/update-refs"
        make_repo "$update_refs_repo"
        update_refs_selected=$(git -C "$update_refs_repo" rev-parse HEAD~2)
        git -C "$update_refs_repo" branch preserved "$update_refs_selected"
        git -C "$update_refs_repo" config rebase.updateRefs true
        run_command "$update_refs_repo" "$update_refs_selected"

        test "$(git -C "$update_refs_repo" rev-parse preserved)" = "$update_refs_selected"

        root_repo="$TMPDIR/root"
        make_repo "$root_repo"
        root_selected=$(git -C "$root_repo" rev-list --max-parents=0 HEAD)
        root_old_tip=$(git -C "$root_repo" rev-parse HEAD)
        run_command "$root_repo" "$root_selected"

        test "$(git -C "$root_repo" rev-list --count HEAD)" = 4
        test "$(git -C "$root_repo" rev-list --max-parents=0 --count HEAD)" = 1
        test "$(git -C "$root_repo" rev-parse HEAD)" != "$root_old_tip"

        root_rewrite_date=$(git -C "$root_repo" show -s --format=%aI HEAD~3)
        test "$root_rewrite_date" != '2024-01-01T00:00:00Z'
        assert_date "$root_repo" HEAD~3 "$root_rewrite_date" "$root_rewrite_date"
        assert_date "$root_repo" HEAD~2 "$root_rewrite_date" "$root_rewrite_date"
        assert_date "$root_repo" HEAD~1 "$root_rewrite_date" "$root_rewrite_date"
        assert_date "$root_repo" HEAD "$root_rewrite_date" "$root_rewrite_date"

        touch "$out"
      '';

  lazygit-pagers =
    let
      diffRenderers = lazygitSettings.git.diffRenderers;
    in
    assert builtins.length diffRenderers == 2;
    assert
      (builtins.elemAt diffRenderers 0) == {
        name = "delta";
        command = "delta --paging=never --line-numbers";
      };
    assert
      (builtins.elemAt diffRenderers 1) == {
        name = "difftastic";
        command = "difft --color=always";
        type = "extDiff";
      };
    pkgs.runCommand "lazygit-pagers-check" { } ''
      touch "$out"
    '';

  exported-home-overlay =
    (homeConfiguration [
      {
        xdg.configFile."overlay-marker".text = overlayMarker;
      }
    ]).activationPackage;

  exported-darwin-base = (mkDarwinSystem baseSystemArgs).config.system.build.toplevel;

  exported-darwin-overlay =
    let
      systemWithOverlays = mkDarwinSystem (
        baseSystemArgs
        // {
          extraHomeModules = [
            (
              {
                lib,
                ...
              }:
              {
                xdg.configFile."overlay-marker".text = overlayMarker;
                programs.git.settings.alias.graph = lib.mkForce overlayMarker;
              }
            )
          ];
          extraDarwinModules = [
            (
              {
                lib,
                ...
              }:
              {
                environment.etc."overlay-marker".text = overlayMarker;
                nix.settings.extra-substituters = lib.mkAfter [ "https://overlay.example.invalid" ];
              }
            )
          ];
        }
      );
    in
    pkgs.runCommand "exported-darwin-overlay-check" { } ''
      test -f ${systemWithOverlays.config.system.build.toplevel}/etc/overlay-marker
      test "$(cat ${systemWithOverlays.config.system.build.toplevel}/etc/overlay-marker)" = '${overlayMarker}'
      test -f ${
        systemWithOverlays.config.home-manager.users.${username}.xdg.configFile."overlay-marker".source
      }
      test "$(cat ${
        systemWithOverlays.config.home-manager.users.${username}.xdg.configFile."overlay-marker".source
      })" = '${overlayMarker}'
      test '${
        systemWithOverlays.config.home-manager.users.${username}.programs.git.settings.alias.graph
      }' = '${overlayMarker}'
      test '${builtins.toJSON systemWithOverlays.config.nix.settings.extra-substituters}' = '["https://cache.nixos.org/","https://yazi.cachix.org","https://overlay.example.invalid"]'
      touch "$out"
    '';
}
