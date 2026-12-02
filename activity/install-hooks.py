#!/usr/bin/env python3
"""Installs (or with --uninstall removes) the activity hooks in Copilot CLI and Claude Code.

Every hook command ends in `exit 0` and stays silent: a failing preToolUse
hook would deny the tool call, and removing this plugin must never break
an agent.
"""

import json
import os
import shutil
import sys
import time

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "hook.py")
MARK = "omarchy-agent-activity"
COPILOT_FILE = os.path.expanduser("~/.copilot/hooks/omarchy-agent-activity.json")
CLAUDE_FILE = os.path.expanduser("~/.claude/settings.json")

COPILOT_EVENTS = ["sessionStart", "sessionEnd", "userPromptSubmitted", "preToolUse", "postToolUse",
                  "postToolUseFailure", "permissionRequest", "notification", "agentStop", "errorOccurred",
                  "preCompact"]
CLAUDE_EVENTS = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                 "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "PreCompact"]


def command(agent, event):
    # The marker comment lets uninstall find our entries among the user's own.
    return f"[ -f '{HOOK}' ] && python3 '{HOOK}' {agent} {event} >/dev/null 2>&1; exit 0 # {MARK}"


def install_copilot():
    os.makedirs(os.path.dirname(COPILOT_FILE), exist_ok=True)
    data = {"version": 1, "hooks": {
        ev: [{"type": "command", "bash": command("copilot", ev), "timeoutSec": 5}] for ev in COPILOT_EVENTS
    }}
    with open(COPILOT_FILE, "w") as f:
        json.dump(data, f, indent=2)
    print(f"copilot: {COPILOT_FILE}")


def load_claude():
    try:
        with open(CLAUDE_FILE) as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def strip_ours(hooks):
    for ev in list(hooks):
        groups = []
        for group in hooks[ev]:
            kept = [h for h in group.get("hooks", []) if MARK not in str(h.get("command", ""))]
            if kept:
                groups.append(dict(group, hooks=kept))
        if groups:
            hooks[ev] = groups
        else:
            del hooks[ev]


def save_claude(data):
    # Write through a symlinked dotfile instead of replacing the link, and
    # never loosen the permissions: settings.json can hold tokens.
    target = os.path.realpath(CLAUDE_FILE)
    mode = 0o600
    if os.path.exists(target):
        mode = os.stat(target).st_mode & 0o777
        # Created with the final mode before any content is written.
        backup = f"{target}.bak.{int(time.time())}"
        with open(target, "rb") as src:
            bfd = os.open(backup, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
            with os.fdopen(bfd, "wb") as dst:
                os.fchmod(bfd, mode)
                shutil.copyfileobj(src, dst)
    tmp = f"{target}.{os.getpid()}.tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, indent=2)
        os.replace(tmp, target)
    except BaseException:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


def install_claude():
    if not os.path.isdir(os.path.dirname(CLAUDE_FILE)):
        return
    data = load_claude()
    hooks = data.setdefault("hooks", {})
    strip_ours(hooks)
    for ev in CLAUDE_EVENTS:
        group = {"hooks": [{"type": "command", "command": command("claude", ev), "timeout": 5}]}
        if ev in ("PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"):
            group["matcher"] = "*"
        hooks.setdefault(ev, []).append(group)
    save_claude(data)
    print(f"claude: {CLAUDE_FILE}")


def uninstall():
    if os.path.exists(COPILOT_FILE):
        os.remove(COPILOT_FILE)
        print(f"removed {COPILOT_FILE}")
    if os.path.exists(CLAUDE_FILE):
        data = load_claude()
        strip_ours(data.get("hooks", {}))
        if not data.get("hooks"):
            data.pop("hooks", None)
        save_claude(data)
        print(f"cleaned {CLAUDE_FILE}")


if __name__ == "__main__":
    if "--uninstall" in sys.argv:
        uninstall()
    else:
        install_copilot()
        install_claude()
