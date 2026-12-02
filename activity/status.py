#!/usr/bin/env python3
"""Prints the live state of every coding agent session as one JSON object.

Sources: the per-session files hook.py writes, and herdr's own agent
detection when a herdr server runs. The bar polls this every few seconds.
"""

import json
import os
import shutil
import subprocess
import time

STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
    "omarchy", "agents", "activity",
)
COPILOT_SESSIONS = os.path.expanduser("~/.copilot/session-state")
HERDR_SEEN = os.path.join(STATE_DIR, ".herdr-since.json")

# Waiting on a human this long reads as blocked.
ANGRY_AFTER_SEC = 90
# No sign of life while working this long reads as stuck.
STUCK_AFTER_SEC = 10 * 60
STUCK_SHELL_AFTER_SEC = 25 * 60
DONE_FOR_SEC = 3 * 60
SLEEP_AFTER_SEC = 10 * 60
FORGET_AFTER_SEC = 12 * 3600
ERRORS_BEFORE_ANGRY = 3

WORKING = {"thinking", "coding", "cooking", "searching"}
WAITING = {"approval", "question"}


def pid_is_agent(pid):
    try:
        with open(f"/proc/{int(pid)}/cmdline", "rb") as f:
            cmd = f.read().decode(errors="replace").lower()
        return any(a in cmd for a in ("copilot", "claude", "codex"))
    except (OSError, TypeError, ValueError):
        return False


def orphan_subagent(rec, now):
    """Copilot subagents get their own session id but no session directory,
    and never fire sessionEnd, so their last event would read as stuck."""
    if rec.get("agent") != "copilot" or not os.path.isdir(COPILOT_SESSIONS):
        return False
    if now - rec.get("updated", now) < 60:
        return False
    return not os.path.isdir(os.path.join(COPILOT_SESSIONS, str(rec.get("session", "/"))))


def effective(rec, now):
    state = rec.get("state", "idle")
    detail = rec.get("detail", "")
    since = rec.get("since", rec.get("updated", now))
    updated = rec.get("updated", now)
    reason = ""

    if state in WAITING and now - since >= ANGRY_AFTER_SEC:
        reason = "waiting"
        state = "angry"
    elif state in WORKING:
        limit = STUCK_SHELL_AFTER_SEC if state == "cooking" else STUCK_AFTER_SEC
        if now - updated >= limit:
            state, since, reason = "angry", updated, "stuck"
        elif rec.get("errors", 0) >= ERRORS_BEFORE_ANGRY:
            state, reason = "angry", "errors"
    elif state == "done" and now - since >= DONE_FOR_SEC:
        state, since = "idle", since + DONE_FOR_SEC
    if state == "idle" and now - since >= SLEEP_AFTER_SEC:
        state = "sleeping"
    if state == "angry" and not reason:
        reason = "error"
    return state, detail, since, reason


def tighten_permissions():
    """Migrates data written by older versions: owner-only dir, files and log."""
    try:
        os.chmod(STATE_DIR, 0o700)
        for name in os.listdir(STATE_DIR):
            path = os.path.join(STATE_DIR, name)
            if os.path.isfile(path) and not os.path.islink(path):
                os.chmod(path, 0o600)
    except OSError:
        pass


def hook_sessions(now):
    out = []
    tighten_permissions()
    try:
        names = os.listdir(STATE_DIR)
    except OSError:
        return out
    for name in names:
        if not name.endswith(".json") or name.startswith("."):
            continue
        path = os.path.join(STATE_DIR, name)
        try:
            with open(path) as f:
                rec = json.load(f)
        except (OSError, ValueError):
            continue
        pid = rec.get("pid")
        verified = bool(rec.get("pidVerified")) and pid_is_agent(pid)
        dead = bool(rec.get("pidVerified")) and not verified
        age = now - rec.get("updated", 0)
        if dead or age > FORGET_AFTER_SEC or (not verified and age > 2 * 3600) or orphan_subagent(rec, now):
            try:
                os.remove(path)
            except OSError:
                pass
            continue
        state, detail, since, reason = effective(rec, now)
        out.append({
            "id": f"{rec.get('agent')}:{rec.get('session')}",
            "session": rec.get("session", ""),
            "agent": rec.get("agent", "agent"),
            "cwd": rec.get("cwd", ""),
            "state": state,
            "detail": detail,
            "since": since,
            "reason": reason,
            "source": "hook",
        })
    return out


def herdr_agents():
    if not shutil.which("herdr"):
        return []
    try:
        res = subprocess.run(["herdr", "agent", "list"], capture_output=True, text=True, timeout=1.5)
        data = json.loads(res.stdout or "{}")
    except (OSError, ValueError, subprocess.SubprocessError):
        return []
    agents = (data.get("result") or {}).get("agents") or []
    return [a for a in agents if isinstance(a, dict)]


def merge_herdr(sessions, now):
    agents = herdr_agents()
    try:
        with open(HERDR_SEEN) as f:
            seen = json.load(f)
    except (OSError, ValueError):
        seen = {}
    fresh = {}
    mapping = {"working": "thinking", "blocked": "approval", "done": "done", "idle": "idle"}
    for a in agents:
        status = mapping.get(str(a.get("agent_status")))
        if not status:
            continue
        agent = str(a.get("agent") or a.get("display_agent") or "agent").lower()
        pane = str(a.get("pane_id") or "")
        key = f"{pane}:{status}"
        since = seen.get(key, now)
        fresh[key] = since
        session_ref = (a.get("agent_session") or {}).get("value")
        cwd = a.get("foreground_cwd") or a.get("cwd") or ""
        match = next((s for s in sessions if s["source"] == "hook" and (
            (session_ref and s["session"] == session_ref) or (s["agent"] == agent and s["cwd"] == cwd))), None)
        if match:
            # herdr reads the screen, so it sees prompts hooks can't.
            if status == "approval" and match["state"] not in WAITING | {"angry"}:
                match.update(state="approval", since=since)
                if now - since >= ANGRY_AFTER_SEC:
                    match.update(state="angry", reason="waiting")
            match["pane"] = pane
            continue
        state, reason = status, ""
        if status == "approval" and now - since >= ANGRY_AFTER_SEC:
            state, reason = "angry", "waiting"
        elif status == "done" and now - since >= DONE_FOR_SEC:
            state = "idle"
        if state == "idle" and now - since >= SLEEP_AFTER_SEC:
            state = "sleeping"
        sessions.append({
            "id": f"herdr:{pane}",
            "session": session_ref or "",
            "agent": agent,
            "cwd": cwd,
            "state": state,
            "detail": str(a.get("name") or ""),
            "since": since,
            "reason": reason,
            "source": "herdr",
            "pane": pane,
        })
    if fresh != seen:
        try:
            os.makedirs(STATE_DIR, exist_ok=True)
            with open(HERDR_SEEN, "w") as f:
                json.dump(fresh, f)
        except OSError:
            pass


def main():
    now = time.time()
    sessions = hook_sessions(now)
    merge_herdr(sessions, now)
    home = os.path.expanduser("~")
    for s in sessions:
        cwd = s.get("cwd") or ""
        s["place"] = "~" + cwd[len(home):] if cwd.startswith(home) else cwd
        s["age"] = max(0, int(now - s.get("since", now)))
    sessions.sort(key=lambda s: s["id"])
    print(json.dumps({"now": now, "sessions": sessions}))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # the bar must always get JSON
        print(json.dumps({"now": time.time(), "sessions": [], "error": str(e)[:200]}))
