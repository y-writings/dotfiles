"""Check one Git argument vector against Codex user rules without running Git."""

import json
import os
from pathlib import Path
import subprocess
import sys


def check(argv):
    if len(argv) < 2 or argv[0] != "git":
        raise ValueError("usage: check.py git <subcommand> [args ...]")

    home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    directory = home / "rules"
    rules = sorted(path for path in directory.iterdir() if path.suffix == ".rules")
    if directory / "git.rules" not in rules:
        raise ValueError("missing git.rules")

    command = ["codex", "execpolicy", "check"]
    for path in rules:
        command.extend(["--rules", str(path)])
    try:
        result = subprocess.run([*command, "--", *argv], stdout=subprocess.PIPE, timeout=15)
    except subprocess.TimeoutExpired:
        raise ValueError("execpolicy timed out") from None
    if result.returncode:
        raise ValueError(f"execpolicy exited with status {result.returncode}")
    policy = json.loads(result.stdout)
    if policy == {"matchedRules": []}:
        return "unmatched"
    if isinstance(policy, dict) and isinstance(policy.get("matchedRules"), list):
        decision = policy.get("decision")
        if policy["matchedRules"] and decision in ("allow", "prompt", "forbidden"):
            return decision
    raise ValueError("unexpected execpolicy response")


if __name__ == "__main__":
    try:
        decision = check(sys.argv[1:])
    except (OSError, ValueError) as error:
        print(f"check.py: {error}", file=sys.stderr)
        sys.exit(2)
    print(decision)
    sys.exit(0 if decision == "allow" else 1)
