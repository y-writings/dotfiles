{
  gitIdentity,
  paths,
  ...
}:
{
  programs.delta = {
    enable = true;
    enableGitIntegration = true;
  };

  programs.git = {
    enable = true;
    lfs.enable = true;

    settings = {
      user = {
        name = gitIdentity.name;
        email = gitIdentity.email;
      };
      alias = {
        graph = "log --graph --all --color --pretty=format:'%C(yellow)%h%Creset -%C(auto)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset'";
      };
      init.defaultBranch = "main";
      ghq.root = paths.ghqRootPath;
      wt.basedir = ".worktrees";
      rerere.enabled = true;
      pull.rebase = true;
      pull.autoStash = true;

      gtr.editor.default = "code";
      gtr.ai.default = "codex";
    };
  };
}
