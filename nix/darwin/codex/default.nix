{ pkgs, ... }:
{
  # Managed deny_read would disable Full Access. Keep the guard independent
  # of the selected sandbox and of user-managed hooks.json files.
  environment.etc."codex/requirements.toml".text = ''
    [features]
    hooks = true

    [hooks]
    managed_dir = "${./hooks}"

    [[hooks.PreToolUse]]
    matcher = "^(Bash|apply_patch|view_image)$"

    [[hooks.PreToolUse.hooks]]
    type = "command"
    command = "${pkgs.python3}/bin/python3 -I ${./hooks}/protect_production.py"
    timeout = 5
  '';
}
