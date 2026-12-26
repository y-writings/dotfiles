"""Reject explicit production paths without probing the filesystem."""

import json
import os
import re
import shlex
import sys


HOME = os.path.expanduser("~")
PROTECTED = (HOME + "/production").casefold()
PATCH_PATH = re.compile(r"^\*\*\* (?:Add File|Update File|Delete File|Move to): (.+)$", re.M)


def absolute_path(path, cwd):
    path = re.sub(r"^(?:~|\$HOME|\$\{HOME\})(?=/|$)", lambda _: HOME, path)
    return "/" + os.path.normpath(os.path.join(cwd, path)).lstrip("/")


def protected(path, cwd):
    absolute = absolute_path(path, cwd).casefold()
    return absolute == PROTECTED or absolute.startswith(PROTECTED + "/")


def command_paths(command):
    # Include redirections, option values and paths inside nested shell strings.
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        for word in lexer:
            yield word.split("=", 1)[-1]
    except ValueError:
        pass  # A script or heredoc need not tokenize as a single shell command.
    yield from re.split(r"""[\s'"=<>|&;():\x60]+""", command)


def blocked(event):
    args = event["tool_input"]
    cwd = absolute_path(event["cwd"], HOME)
    if protected(cwd, HOME):
        return True
    if args.get("workdir"):
        cwd = absolute_path(args["workdir"], cwd)
        if protected(cwd, HOME):
            return True
    if event["tool_name"] == "apply_patch":
        paths = PATCH_PATH.findall(args["command"])
    elif event["tool_name"] == "view_image":
        paths = [args["path"]]
    else:
        paths = command_paths(args["command"])
    return any(protected(path, cwd) for path in paths)


if __name__ == "__main__":
    if blocked(json.load(sys.stdin)):
        print("~/production へのアクセスは禁止されています。", file=sys.stderr)
        sys.exit(2)
