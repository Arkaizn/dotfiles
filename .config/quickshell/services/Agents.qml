pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.services.lib

// The Claude Code agents on this machine (the bar's agents chip; brain:
// projects/AGENTS.md). They run in herdr, driven by the agent bridge
// (~/src/claude-remote-mcp, service agent-bridge); the bridge's GET /agents is
// `herdr agent list`, so this reads that directly: the same data, no bridge
// token in the shell.
//
// herdr has no timestamps: when an agent started working / finished is noted
// here on every state change (AgentsLib.merge) and kept in
// Quickshell.stateDir/agents.json, so a reload keeps them. One already
// finished when first seen gets its folder's newest transcript time (approx.).
//
// Polls only while something uses it: acquire() / release() (the chip), every
// 4 s, every 2 s while a panel shows the list (fast = true).
//   Agents.agents      [{ key, id, name, kind, status, cwd, title, times }] in display order
//   Agents.state       "loading" | "ok" | "missing" (herdr not installed) | "error"
//   Agents.error       one line when state is "error"
//   Agents.working / blocked / count
//   Agents.refresh(), Agents.openFolder(cwd)
//
// Test overrides: QS_HERDR_BIN (a stub that prints a list), QS_AGENTS_STATE_FILE.
Singleton {
    id: root

    readonly property string herdr: Quickshell.env("QS_HERDR_BIN") || "herdr"
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string stateFile: Quickshell.env("QS_AGENTS_STATE_FILE") || Quickshell.stateDir + "/agents.json"

    property var agents: []
    property string state: "loading"
    property string error: ""
    readonly property int count: agents.length
    readonly property int working: agents.filter(a => a.status === "working").length
    readonly property int blocked: agents.filter(a => a.status === "blocked").length
    readonly property string summary: AgentsLib.summary(agents)
    // ticks while a list is shown, for "for 4 min" labels
    property real now: Date.now()

    property int users: 0
    property int fastUsers: 0
    readonly property bool fast: fastUsers > 0
    function acquire() { users++ }
    function release() { users = Math.max(0, users - 1) }
    function showing(on) { fastUsers = Math.max(0, fastUsers + (on ? 1 : -1)); if (on) refresh() }

    property var _times: ({})
    property string _saved: ""
    property bool _busy: false
    property var _guessing: ({})

    Timer {
        interval: root.fast ? 2000 : 4000
        running: root.users > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    Timer {
        interval: 30000
        running: root.fast
        repeat: true
        onTriggered: root.now = Date.now()
    }

    function refresh() {
        if (_busy) return
        _busy = true
        Jobs.run(["timeout", "-k", "2", "8", herdr, "agent", "list"], (code, out, err) => {
            _busy = false
            const t = Date.now()
            now = t
            if (code === 127) { _fail("missing", ""); return }
            if (code === 124 || code === 137) { _fail("error", "herdr didn't answer within 8 s"); return }
            const r = code === 0 ? AgentsLib.parseList(out) : { ok: false, error: AgentsLib.errorText(err) || AgentsLib.errorText(out) || "herdr agent list failed (exit " + code + ")" }
            if (!r.ok) { _fail("error", r.error); return }
            _times = AgentsLib.merge(_times, r.agents, t)
            _publish(r.agents)
            _save()
            _guess(r.agents)
        })
    }
    function _fail(st, msg) {
        state = st
        error = msg
        if (agents.length) agents = []
    }
    property var _last: []
    function _publish(list) {
        _last = list
        const out = AgentsLib.order(list, _times).map(a => Object.assign({}, a, { times: _times[a.key] }))
        // don't re-notify the UI when nothing changed (a poll every 2–4 s; "seen" always moves)
        const plain = x => JSON.stringify(x, (k, v) => k === "seen" ? undefined : v)
        if (plain(out) !== plain(agents)) agents = out
        state = "ok"
        error = ""
    }

    // the folder's newest Claude transcript, for agents that had finished before we saw them
    function _guess(list) {
        for (const a of list) {
            const e = _times[a.key]
            if (!e || !e.guess || _guessing[a.key]) continue
            const dir = AgentsLib.transcriptDir(a.cwd, home)
            if (dir === "") { e.guess = false; continue }
            _guessing[a.key] = true
            const key = a.key
            Jobs.run(["timeout", "5", "find", dir, "-maxdepth", "1", "-name", "*.jsonl", "-printf", "%T@\\n"], (code, out) => {
                delete _guessing[key]
                const cur = _times[key]
                if (!cur || !cur.guess) return
                const t = AgentsLib.newestMtime(out, Date.now())
                const n = Object.assign({}, _times)
                n[key] = Object.assign({}, cur, { guess: false, finishedAt: t > 0 ? t : null, approx: t > 0 })
                _times = n
                _publish(_last)
                _save()
            })
        }
    }

    // saved on a real change, and every ~20 s for the "last seen" stamps (they move on every poll)
    property real _savedAt: 0
    function _save() {
        const strip = JSON.stringify(_times, (k, v) => k === "seen" ? undefined : v)
        const t = Date.now()
        if (strip === _saved && t - _savedAt < 20000) return
        _saved = strip
        _savedAt = t
        file.setText(JSON.stringify(_times) + "\n")
    }

    // the Files app on an agent's folder (only folders of agents in the list)
    function openFolder(cwd) {
        if (typeof cwd !== "string" || cwd === "" || !agents.some(a => a.cwd === cwd)) return
        FileManager.open(cwd)
    }

    FileView { id: file; path: root.stateFile; blockLoading: true; printErrors: false }
    Component.onCompleted: {
        try {
            _times = AgentsLib.loadTimes(JSON.parse(file.text() || "{}"), Date.now())
            _saved = JSON.stringify(_times, (k, v) => k === "seen" ? undefined : v)
        } catch (e) { _times = {} }
    }
}
