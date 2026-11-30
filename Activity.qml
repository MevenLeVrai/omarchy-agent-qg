import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Live activity of every coding agent session, read from activity/status.py
// (hook files plus herdr). Picks the most urgent mood for the bar robot,
// rotates a funny line for it, and notifies when an agent needs you.
Item {
  id: root
  visible: false

  property int pollMs: 2000
  property bool notify: true

  property var sessions: []
  // The mood each session had at the previous poll, to notify on changes only.
  property var lastStates: ({})
  property bool primed: false

  readonly property string scriptDir: String(Qt.resolvedUrl("activity")).replace(/^file:\/\//, "")

  readonly property var moodRank: ({
    angry: 9, approval: 8, question: 7, coding: 6, cooking: 5,
    searching: 4, thinking: 3, done: 2, idle: 1, sleeping: 0
  })
  readonly property var phraseCount: ({
    sleeping: 5, idle: 4, thinking: 6, coding: 5, cooking: 5,
    searching: 4, done: 5, approval: 4, question: 3, angry: 5
  })

  // The session the robot speaks for: the one that most needs attention.
  readonly property var lead: {
    var best = null
    for (var i = 0; i < sessions.length; i++) {
      var s = sessions[i]
      if (!best || rank(s.state) > rank(best.state) || (rank(s.state) === rank(best.state) && s.age < best.age))
        best = s
    }
    return best
  }
  readonly property string mood: lead ? lead.state : "sleeping"
  readonly property bool alerting: mood === "angry" || mood === "approval" || mood === "question"

  property int phraseSeed: 0
  readonly property string phrase: lead
    ? phraseFor(lead, phraseSeed)
    : fill(strings.t("mood.sleeping." + (phraseSeed % phraseCount.sleeping)), ["Agents"])

  readonly property string tooltip: {
    var lines = [phrase]
    if (sessions.length === 0) lines.push(strings.t("activity.nobody"))
    for (var i = 0; i < sessions.length; i++) lines.push(sessionLine(sessions[i]))
    return lines.join("\n")
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Like QString.arg, but placeholders may be missing from a translation.
  function fill(text, args) {
    return String(text).replace(/%(\d)/g, function(m, n) {
      var v = args[Number(n) - 1]
      return v === undefined ? m : String(v)
    })
  }

  function rank(state) { return moodRank[state] !== undefined ? moodRank[state] : 0 }

  function t(key) { return strings.t(key) }

  function agentName(id) {
    var names = { copilot: "Copilot", claude: "Claude", codex: "Codex", opencode: "OpenCode", gemini: "Gemini", pi: "Pi" }
    id = String(id || "agent")
    return names[id] || id.charAt(0).toUpperCase() + id.slice(1)
  }

  function phraseFor(session, seed) {
    var state = session.state
    var n = phraseCount[state] || 1
    var key = "mood." + state + "." + ((seed + hash(session.id)) % n)
    return fill(strings.t(key), [agentName(session.agent)])
  }

  function hash(text) {
    var h = 0
    text = String(text || "")
    for (var i = 0; i < text.length; i++) h = (h * 31 + text.charCodeAt(i)) & 0xffff
    return h
  }

  function duration(sec) {
    sec = Math.max(0, Math.round(sec || 0))
    if (sec < 60) return strings.t("activity.seconds").arg(sec)
    if (sec < 3600) return strings.t("activity.minutes").arg(Math.round(sec / 60))
    return strings.t("activity.hours").arg(Commons.I18n.formatNumber(sec / 3600, 1))
  }

  function stateLabel(session) {
    return strings.t("state." + session.state)
  }

  function sessionLine(session) {
    var parts = [agentName(session.agent) + " " + stateLabel(session)]
    if (session.age >= 30) parts[0] += " · " + strings.t("activity.since").arg(duration(session.age))
    if (session.place) parts.push(session.place)
    var line = parts.join(" — ")
    if (session.detail) line += "\n   " + session.detail
    return line
  }

  function notificationTitle(session) {
    var name = agentName(session.agent)
    if (session.state === "approval") return strings.t("notify.approval").arg(name)
    if (session.state === "question") return strings.t("notify.question").arg(name)
    var reason = session.reason || "error"
    return fill(strings.t("notify.angry." + reason), [name, duration(session.age)])
  }

  function apply(text) {
    var data
    try {
      data = JSON.parse(String(text || "{}"))
    } catch (e) {
      return
    }
    var list = Array.isArray(data.sessions) ? data.sessions : []
    var states = {}
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      states[s.id] = s.state
      var before = lastStates[s.id]
      var urgent = s.state === "approval" || s.state === "question" || s.state === "angry"
      if (primed && notify && urgent && before !== s.state) send(s)
    }
    if (lead === null || list.length !== sessions.length) phraseSeed = Math.floor(Math.random() * 60)
    lastStates = states
    sessions = list
    primed = true
  }

  function send(session) {
    var body = [session.detail || "", session.place || ""].filter(function(x) { return x !== "" }).join("\n")
    // Arguments go straight to notify-send, never through a shell.
    Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Agents", "-i", "dialog-warning",
                             notificationTitle(session), body])
  }

  onMoodChanged: phraseSeed = Math.floor(Math.random() * 60)

  Process {
    id: poll
    running: false
    command: ["python3", root.scriptDir + "/status.py"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.apply(text)
    }
  }

  Timer {
    interval: root.pollMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!poll.running) poll.running = true
  }

  // A new line every so often, so a long task doesn't repeat the same joke.
  Timer {
    interval: 15000
    running: true
    repeat: true
    onTriggered: root.phraseSeed += 1
  }
}
