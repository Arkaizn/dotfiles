pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.services.lib

// Every Claude Code session running on this machine (the bar's agents chip;
// brain: projects/AGENTS.md): the Claude app's Code sessions, `claude` in a
// terminal, herdr panes, Agent SDK runs. Claude Code keeps one file per running
// process in ~/.claude/sessions/<pid>.json (name, folder, status busy / idle,
// when the status changed). A file whose process is gone is skipped: the pid
// must run and its start time (/proc/<pid>/stat) must be the file's procStart,
// else it is a stale file and a new process that got the same pid.
// The <pid>.*.key files next to them hold peer tokens: never read.
//
// The times come from the file (statusUpdatedAt). A session idle since its
// process started (the Claude app resumes its sessions when it starts) gets
// the time of its transcript's last message instead, marked approximate.
//
// Idle sessions can be hidden from the list (hide(key), the row's ✕); one comes back
// when it works again or finishes a newer turn (AgentsLib.isHidden). Kept in
// Quickshell.stateDir/agents-hidden.json so a reload keeps them.
//
// Polls only while something uses it: acquire() / release() (the chip), every
// 4 s, every 2 s while a panel shows the list (fast = true).
//   Agents.agents      [{ key, id, sessionId, name, kind, status, rawStatus, cwd, title, startedAt, times }] in display order, hidden ones left out
//   Agents.hiddenCount how many running sessions are hidden
//   Agents.state       "loading" | "ok" | "missing" (no sessions folder: Claude Code never ran here) | "error"
//   Agents.error       one line when state is "error"
//   Agents.working / blocked / count
//   Agents.refresh(), Agents.openFolder(cwd), Agents.hide(key), Agents.showHidden()
//
// Test overrides: QS_AGENTS_SESSIONS_DIR (a folder of <pid>.json files), QS_AGENTS_PROC (a fake /proc),
// QS_AGENTS_HIDDEN_FILE.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string claudeDir: Quickshell.env("CLAUDE_CONFIG_DIR") || home + "/.claude"
    readonly property string sessionsDir: Quickshell.env("QS_AGENTS_SESSIONS_DIR") || claudeDir + "/sessions"
    readonly property string procDir: Quickshell.env("QS_AGENTS_PROC") || "/proc"
    readonly property string hiddenFile: Quickshell.env("QS_AGENTS_HIDDEN_FILE") || Quickshell.stateDir + "/agents-hidden.json"

    property var agents: []
    property string state: "loading"
    property string error: ""
    property int hiddenCount: 0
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

    property bool _busy: false
    property var _last: []
    // key → { started, t }: the transcript's last message, looked up once per process
    property var _guesses: ({})
    property var _guessing: ({})
    // key → when it was hidden (ms)
    property var _hidden: ({})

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

    // per session file whose process still runs: "@<pid> <start time>", then the file
    // (at most 64 KiB). The start time is field 22 of /proc/<pid>/stat, counted after
    // the name in parentheses. Only <digits>.json is read, never the .key files.
    // Exit 3: no sessions folder.
    readonly property string _script:
          'cd -- "$1" 2>/dev/null || exit 3\n'
        + 'proc=$2\n'
        + 'for f in [0-9]*.json; do\n'
        + '  p=${f%.json}\n'
        + '  case $p in ""|*[!0-9]*) continue ;; esac\n'
        + '  [ -f "$f" ] && [ ! -L "$f" ] || continue\n'
        + '  { read -r st < "$proc/$p/stat"; } 2>/dev/null || continue\n'
        + '  set -f; set -- ${st##*) }; set +f\n'
        + '  [ -n "${20}" ] || continue\n'
        + '  printf "@%s %s\\n" "$p" "${20}"\n'
        + '  head -c 65536 -- "$f"\n'
        + '  printf "\\n"\n'
        + 'done\n'

    function refresh() {
        if (_busy) return
        _busy = true
        Jobs.run(["timeout", "-k", "2", "8", "sh", "-c", _script, "sh", sessionsDir, procDir], (code, out, err) => {
            _busy = false
            const t = Date.now()
            now = t
            if (code === 3) { _fail("missing", ""); return }
            if (code === 124 || code === 137) { _fail("error", "Reading the sessions took longer than 8 s"); return }
            if (code !== 0) { _fail("error", AgentsLib.clean(err ?? "", 200) || "Reading the sessions failed (exit " + code + ")"); return }
            const list = AgentsLib.parseSessions(out, t)
            _publish(list)
            _guess(list)
        })
    }
    function _fail(st, msg) {
        state = st
        error = msg
        if (agents.length) agents = []
    }
    function _publish(list) {
        _last = list
        const withGuess = list.map(a => {
            const g = _guesses[a.key]
            if (!a.times.guess || !g || g.started !== a.startedAt || !(g.t > 0)) return a
            return Object.assign({}, a, { times: Object.assign({}, a.times, { finishedAt: g.t, approx: true, guess: false }) })
        })
        const kept = AgentsLib.keepHidden(_hidden, withGuess, Date.now())
        if (JSON.stringify(kept) !== JSON.stringify(_hidden)) { _hidden = kept; _saveHidden() }
        const shown = withGuess.filter(a => !AgentsLib.isHidden(a, _hidden))
        hiddenCount = withGuess.length - shown.length
        const out = AgentsLib.order(shown)
        // don't re-notify the UI when nothing changed (a poll every 2–4 s)
        if (JSON.stringify(out) !== JSON.stringify(agents)) agents = out
        state = "ok"
        error = ""
    }

    // sessions idle since their process started: when did their last turn end?
    function _guess(list) {
        const keep = {}
        for (const a of list) if (_guesses[a.key]) keep[a.key] = _guesses[a.key]
        _guesses = keep
        for (const a of list) {
            const g = _guesses[a.key]
            if (!a.times.guess || (g && g.started === a.startedAt) || _guessing[a.key]) continue
            const key = a.key, started = a.startedAt
            const file = AgentsLib.transcriptFile(a.cwd, a.sessionId, claudeDir)
            if (file === "") { _setGuess(key, started, 0); continue }
            _guessing[key] = true
            Jobs.run(["timeout", "5", "tail", "-c", "262144", "--", file], (code, out) => {
                delete _guessing[key]
                _setGuess(key, started, code === 0 ? AgentsLib.lastTimestamp(out, Date.now()) : 0)
                _publish(_last)
            })
        }
    }
    function _setGuess(key, started, t) {
        const n = Object.assign({}, _guesses)
        n[key] = { started: started, t: t }
        _guesses = n
    }

    // hide an idle session from the list until it does something again
    function hide(key) {
        if (typeof key !== "string" || !agents.some(a => a.key === key && a.status === "idle")) return
        const n = Object.assign({}, _hidden)
        n[key] = Date.now()
        _hidden = n
        _saveHidden()
        _publish(_last)
    }
    // every hidden session back in the list
    function showHidden() {
        if (Object.keys(_hidden).length === 0) return
        _hidden = {}
        _saveHidden()
        _publish(_last)
    }
    function _saveHidden() { hiddenView.setText(JSON.stringify(_hidden) + "\n") }

    // the Files app on a session's folder (only folders of sessions in the list)
    function openFolder(cwd) {
        if (typeof cwd !== "string" || cwd === "" || !agents.some(a => a.cwd === cwd)) return
        FileManager.open(cwd)
    }

    FileView { id: hiddenView; path: root.hiddenFile; blockLoading: true; printErrors: false }
    Component.onCompleted: {
        try { _hidden = AgentsLib.loadHidden(JSON.parse(hiddenView.text() || "{}"), Date.now()) }
        catch (e) { _hidden = {} }
    }
}
