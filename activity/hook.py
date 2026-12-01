#!/usr/bin/env python3
"""Records what a coding agent is doing, one small JSON file per session.

Called by agent hooks as `hook.py <agent> <event>` with the event JSON on
stdin. It must never fail or print: a failing preToolUse hook would deny the
tool call. Everything is wrapped and the exit code is always 0.
"""

import json
import os
import re
import sys
import time

STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
    "omarchy", "agents", "activity",
)
DEBUG_FLAG = os.path.join(STATE_DIR, "debug")
MAX_INPUT = 1 << 20

EDIT_TOOLS = {"edit", "create", "write", "multiedit", "applypatch", "notebookedit", "strreplaceeditor"}
SHELL_TOOLS = {"bash", "shell", "powershell", "writebash", "readbash", "runinterminal"}
SEARCH_TOOLS = {"view", "read", "grep", "glob", "ls", "webfetch", "websearch",
                "lexicalcodesearch", "semanticcodesearch", "fetchcopilotclidocumentation"}
QUESTION_TOOLS = {"askuser", "askuserquestion"}
AGENT_PROCS = ("copilot", "claude", "codex")


def private_open(path, flags):
    # Owner-only file; fchmod also tightens files that already exist.
    fd = os.open(path, flags, 0o600)
    try:
        os.fchmod(fd, 0o600)
        return os.fdopen(fd, "a" if flags & os.O_APPEND else "w")
    except BaseException:
        os.close(fd)
        raise


def norm(name):
    return re.sub(r"[^a-z]", "", str(name or "").lower())


def agent_pid():
    """The agent process the hook runs under, so a crashed session can be pruned."""
    pid = os.getppid()
    for _ in range(8):
        if pid <= 1:
            break
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode(errors="replace").lower()
            with open(f"/proc/{pid}/stat") as f:
                ppid = int(f.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
        exe = os.path.basename(cmd.split(" ", 1)[0])
        if any(a in exe for a in AGENT_PROCS) or ("node" in exe and any(a in cmd for a in AGENT_PROCS)):
            return pid, True
        pid = ppid
    return os.getppid(), False


def short(text, limit=80):
    text = re.sub(r"\s+", " ", str(text or "")).strip()
    return text if len(text) <= limit else text[: limit - 1] + "…"


def tool_args(payload):
    args = payload.get("toolArgs") or payload.get("toolInput") or payload.get("tool_input")
    if isinstance(args, str):
        try:
            args = json.loads(args)
        except ValueError:
            return {"raw": args}
    return args if isinstance(args, dict) else {}


def tool_detail(tool, args):
    for key in ("description", "command", "path", "file_path", "pattern", "url", "query", "question", "prompt"):
        if args.get(key):
            value = str(args[key])
            if key in ("path", "file_path"):
                value = os.path.basename(value.rstrip("/")) or value
            return short(f"{tool} · {value}")
    return str(tool)


def classify_tool(tool):
    t = norm(tool)
    if t in QUESTION_TOOLS:
        return "question"
    if t in EDIT_TOOLS:
        return "coding"
    if t in SHELL_TOOLS:
        return "cooking"
    if t in SEARCH_TOOLS:
        return "searching"
    if t in ("task", "agent"):
        return "thinking"
    return "coding"


def notification_state(payload):
    """Approval prompts and questions also arrive as notifications."""
    kind = norm(payload.get("notification_type") or payload.get("notificationType") or payload.get("type"))
    text = " ".join(str(payload.get(k) or "") for k in ("message", "title", "body", "text")).lower()
    if "permission" in kind or "approv" in kind or any(w in text for w in ("permission", "approv", "approuv")):
        return "approval"
    if "elicitation" in kind or "question" in kind or "question" in text:
        return "question"
    if "idle" in kind or "waiting for your input" in text:
        return "idle"
    return None


def clear_pending(rec):
    for key in ("pendingTool", "pendingSince", "permissionSince"):
        rec.pop(key, None)


def main():
    if len(sys.argv) < 3:
        return
    agent = re.sub(r"[^a-z0-9_-]", "", sys.argv[1].lower())[:32] or "agent"
    event = norm(sys.argv[2])
    raw = sys.stdin.read(MAX_INPUT) if not sys.stdin.isatty() else ""
    try:
        payload = json.loads(raw) if raw.strip() else {}
    except ValueError:
        payload = {}
    if not isinstance(payload, dict):
        payload = {}

    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    os.chmod(STATE_DIR, 0o700)
    if os.path.exists(DEBUG_FLAG):
        with private_open(os.path.join(STATE_DIR, "debug.log"), os.O_WRONLY | os.O_CREAT | os.O_APPEND) as log:
            log.write(json.dumps({"t": time.time(), "agent": agent, "event": event, "payload": payload})[:4000] + "\n")

    session = str(payload.get("sessionId") or payload.get("session_id") or "")
    pid, pid_verified = agent_pid()
    if not session:
        session = f"pid{pid}"
    session = re.sub(r"[^A-Za-z0-9_.-]", "", session)[:80]
    path = os.path.join(STATE_DIR, f"{agent}-{session}.json")

    if event == "sessionend":
        try:
            os.remove(path)
        except OSError:
            pass
        return

    try:
        with open(path) as f:
            rec = json.load(f)
    except (OSError, ValueError):
        rec = {}

    now = time.time()
    prev_state = rec.get("state")
    state, detail = prev_state or "idle", rec.get("detail", "")
    # A subagent's events belong to the session that started it.
    is_subagent = bool(payload.get("agentId") or payload.get("agent_id"))

    if event == "sessionstart":
        state, detail = "idle", ""
        rec["errors"] = 0
        clear_pending(rec)
    elif event in ("userpromptsubmit", "userpromptsubmitted"):
        state, detail = "thinking", short(payload.get("prompt"), 60)
        rec["errors"] = 0
        rec["workStart"] = now
        clear_pending(rec)
    elif event == "pretooluse":
        tool = payload.get("toolName") or payload.get("tool_name") or "tool"
        state = classify_tool(tool)
        detail = tool_detail(tool, tool_args(payload))
        rec["pendingTool"] = str(tool)
        rec["pendingSince"] = now
        rec.pop("permissionSince", None)
    elif event in ("posttooluse", "posttoolusefailure"):
        state = "thinking"
        clear_pending(rec)
        result = payload.get("toolResult")
        result_type = str(result.get("resultType", "")).lower() if isinstance(result, dict) else ""
        failed = event == "posttoolusefailure" or result_type in ("failure", "error", "denied", "rejected")
        rec["errors"] = rec.get("errors", 0) + 1 if failed else 0
    elif event == "permissionrequest":
        # Claude Code fires this only while its permission dialog is up.
        # Copilot fires it before its rules engine decides; its prompt shows up
        # as a permission_prompt notification instead.
        rec["permissionSince"] = now
        tool = payload.get("toolName") or payload.get("tool_name") or rec.get("pendingTool") or "tool"
        args = tool_args(payload)
        if args:
            detail = tool_detail(tool, args)
        if agent == "claude":
            state = "approval"
    elif event == "notification":
        guess = notification_state(payload)
        if not guess:
            return
        state = guess
        msg = payload.get("message") or payload.get("title")
        if msg:
            detail = short(msg)
    elif event == "erroroccurred":
        state = "angry"
        err = payload.get("error")
        detail = short(err.get("message") if isinstance(err, dict) else err or "error")
    elif event == "precompact":
        state = "thinking"
    elif event in ("stop", "agentstop"):
        if is_subagent:
            return
        state, detail = "done", ""
        clear_pending(rec)
    else:
        return

    if state != prev_state:
        rec["since"] = now
    rec.update({
        "agent": agent,
        "session": session,
        "pid": pid,
        "pidVerified": pid_verified,
        "cwd": str(payload.get("cwd") or rec.get("cwd") or os.getcwd()),
        "state": state,
        "detail": detail,
        "event": event,
        "updated": now,
    })
    tmp = f"{path}.{os.getpid()}.tmp"
    with private_open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC) as f:
        json.dump(rec, f)
    os.replace(tmp, path)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
