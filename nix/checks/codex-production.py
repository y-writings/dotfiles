"""Exercise the installed hook command with synthetic events, never their payloads."""

import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tomllib


policy = tomllib.loads(Path(sys.argv[1]).read_text())
assert policy["features"]["hooks"]
assert "allowed_permission_profiles" not in policy
assert "allowed_sandbox_modes" not in policy
assert "deny_read" not in policy.get("permissions", {}).get("filesystem", {})
hook, = policy["hooks"]["PreToolUse"]
handler, = hook["hooks"]
command = shlex.split(handler["command"])
home = Path.home()


def check(expected, tool="Bash", **args):
    assert re.search(hook["matcher"], tool)
    event = {
        "hook_event_name": "PreToolUse",
        "permission_mode": "bypassPermissions",
        "cwd": str(home / "workspace"),
        "tool_name": tool,
        "tool_input": args,
    }
    result = subprocess.run(command, input=json.dumps(event), capture_output=True, text=True)
    assert result.returncode == expected, (event, result)
    if expected == 2:
        assert "~/production" in result.stderr


for payload in [
    "ls ~/production",
    'cat "$HOME/production/file name"',
    "echo data >${HOME}/production/out",
    f"test -e {home}/PRODUCTION/file",
    "rg needle ../production",
    "cp file ~/workspace/../production/target",
    "sh -c 'cat ~/production/file'",
]:
    check(2, command=payload)

check(2, command="pwd", workdir=str(home / "production"))
check(2, "view_image", path="../production/image.png")
for action in ["Add File", "Update File", "Delete File", "Move to"]:
    check(2, "apply_patch", command=f"*** Begin Patch\n*** {action}: ../production/file\n*** End Patch")

check(0, command="ls ~/production-backup")
check(0, command="cat ./production/config")
check(0, command="rg production ~/workspace")
check(0, "apply_patch", command="*** Update File: AGENTS.md\n+Avoid ~/production")
