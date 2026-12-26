.pragma library

// Pure logic of the session overview (services/Agents.qml, the bar's agents chip):
// reading Claude Code's session files, ordering and the labels. No QML, no I/O;
// tested in tests/lib.test.mjs.
//
// Claude Code keeps one file per running process in ~/.claude/sessions/<pid>.json:
// { pid, procStart, sessionId, cwd, name, kind, entrypoint, status ("busy" / "idle"),
//   startedAt, statusUpdatedAt, … }. The service prints, per file whose process still
// runs, "@<pid> <its start time from /proc/<pid>/stat>" and then the file.
//
// Each agent carries its times = { since, finishedAt, approx, guess } (ms since epoch):
//   since       when it entered its current status (null = unknown)
//   finishedAt  when its last turn ended; null = unknown
//   approx      finishedAt is a guess (the last message in its transcript)
//   guess       still to be guessed: idle since its process started (the Claude app
//               resumes its sessions at start), so statusUpdatedAt isn't a finish

// the states shown; anything else is "unknown" (its word kept as rawStatus)
const STATUS = { busy: "working", idle: "idle" }
const BUSY = { working: true, blocked: true }
const MAX_AGENTS = 100
// idle this soon after the process started = it hasn't run a turn yet
const FRESH_MS = 5000

// text from outside: plain, no control characters, capped
function clean(s, max) {
    if (typeof s !== "string") return ""
    s = s.replace(/[\u0000-\u001f\u007f-\u009f​-‏‪-‮⁦-⁩]/g, " ").replace(/\s+/g, " ").trim()
    return s.length > max ? s.slice(0, max - 1) + "…" : s
}
function cleanPath(s) {
    if (typeof s !== "string" || !s.startsWith("/") || s.length > 4096 || /[\u0000-\u001f\u007f]/.test(s)) return ""
    return s
}
function okTime(t, now) { return typeof t === "number" && isFinite(t) && t > 0 && t <= now + 60000 }

// where the session runs, from its entrypoint
const PLACES = { "claude-desktop": "Claude app", "cli": "Terminal", "claude-vscode": "VS Code",
                 "claude-jetbrains": "JetBrains", "sdk-ts": "Agent SDK", "sdk-py": "Agent SDK", "sdk-cli": "Agent SDK" }
function placeLabel(entrypoint) {
    const e = clean(entrypoint, 40)
    return PLACES[e] || e
}

// the service's output → [{ key, id, sessionId, name, kind, status, rawStatus, cwd, title, startedAt, times }]
// A record whose file isn't this process's (pid or start time differ: a stale file
// and a new process with the same pid) is dropped, so is anything malformed.
function parseSessions(stdout, now) {
    const out = [], at = {}
    for (const rec of ("\n" + String(stdout ?? "")).split("\n@").slice(1)) {
        const nl = rec.indexOf("\n")
        if (nl < 0) continue
        const head = rec.slice(0, nl).trim().split(" ")
        const pid = head[0], start = head[1] ?? ""
        if (!/^\d{1,10}$/.test(pid) || !/^\d{1,20}$/.test(start)) continue
        let d
        try { d = JSON.parse(rec.slice(nl + 1)) } catch (e) { continue }
        if (!d || typeof d !== "object" || Array.isArray(d)) continue
        if (String(d.pid) !== pid) continue
        if (d.procStart !== undefined && String(d.procStart) !== start) continue
        const sid = typeof d.sessionId === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(d.sessionId) ? d.sessionId : ""
        const key = sid || "pid-" + pid
        const raw = clean(d.status, 32)
        const status = STATUS[raw] || "unknown"
        const cwd = cleanPath(d.cwd)
        const startedAt = okTime(d.startedAt, now) ? d.startedAt : null
        const changed = okTime(d.statusUpdatedAt, now) ? d.statusUpdatedAt : null
        let times = { since: changed, finishedAt: null, approx: false, guess: false }
        if (status === "idle") {
            const ran = changed !== null && startedAt !== null && changed - startedAt > FRESH_MS
            if (ran) times.finishedAt = changed
            else times.guess = true
        }
        const kind = clean(d.kind, 32)
        const a = {
            key: key, id: pid, sessionId: sid,
            name: clean(d.name, 80) || folderName(cwd) || "Session " + pid,
            kind: kind,
            status: status,
            rawStatus: status === "unknown" ? raw : "",
            cwd: cwd,
            title: [placeLabel(d.entrypoint), kind && kind !== "interactive" ? kind : ""].filter(s => s !== "").join(" · "),
            startedAt: startedAt,
            times: times
        }
        // the same session twice (a process restarted before the old file went): the newest wins
        if (at[key] !== undefined) {
            if ((out[at[key]].startedAt ?? 0) < (startedAt ?? 0)) out[at[key]] = a
            continue
        }
        if (out.length >= MAX_AGENTS) break
        at[key] = out.length
        out.push(a)
    }
    return out
}

// display order: needs you (blocked), working, done, idle, unknown; newest change first
function order(agents) {
    const rank = { blocked: 0, working: 1, done: 2, idle: 3, unknown: 4 }
    const t = a => { const e = a.times || {}; return (BUSY[a.status] ? e.since : e.finishedAt) || 0 }
    return agents.slice().sort((a, b) => (rank[a.status] - rank[b.status]) || (t(b) - t(a)) || a.name.localeCompare(b.name))
}

function pad2(n) { return String(n).padStart(2, "0") }
// 14:05 today, "Mon 14:05" this week, "3 Nov 14:05" before
function when(t, now) {
    const d = new Date(t), n = new Date(now)
    const hm = pad2(d.getHours()) + ":" + pad2(d.getMinutes())
    const day0 = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime()
    const days = Math.round((day0(n) - day0(d)) / 86400000)
    if (days <= 0) return hm
    if (days === 1) return "yesterday " + hm
    if (days < 7) return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()] + " " + hm
    return d.getDate() + " " + ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()] + " " + hm
}
// "40 s", "4 min", "2 h 5 min", "3 d"
function span(ms) {
    const s = Math.max(0, Math.floor(ms / 1000))
    if (s < 60) return s + " s"
    if (s < 3600) return Math.floor(s / 60) + " min"
    if (s < 86400) { const m = Math.floor((s % 3600) / 60); return Math.floor(s / 3600) + " h" + (m ? " " + m + " min" : "") }
    return Math.floor(s / 86400) + " d"
}

const STATE_LABEL = { working: "Working", blocked: "Needs approval", done: "Done", idle: "Idle", unknown: "Unknown" }
// an unknown status shows its own word ("waiting" → "Waiting")
function stateLabel(status, raw) {
    if (status === "unknown" && typeof raw === "string" && raw !== "") return raw.charAt(0).toUpperCase() + raw.slice(1).replace(/_/g, " ")
    return STATE_LABEL[status] || "Unknown"
}

// the time line under the state: "for 4 min", "14:32", "~14:32" (approx.), "" when unknown
function timeLabel(status, e, now) {
    e = e || {}
    if (BUSY[status]) return e.since ? "for " + span(now - e.since) : ""
    if (status === "idle" || status === "done") return e.finishedAt ? (e.approx ? "~" : "") + when(e.finishedAt, now) : ""
    return ""
}
// the same as a sentence for the tooltip
function timeTip(status, e, now) {
    e = e || {}
    if (BUSY[status]) return e.since ? (status === "blocked" ? "Waiting for approval since " : "Working since ") + when(e.since, now)
                                     : "Start time unknown"
    if (status === "idle" || status === "done") {
        if (!e.finishedAt) return "Hasn't finished a turn yet"
        return "Finished " + when(e.finishedAt, now) + (e.approx ? " (approx., its transcript's last message)" : "")
    }
    return ""
}

// "3 sessions · 1 working"
function summary(agents) {
    const n = agents.length
    if (n === 0) return "No Claude sessions running"
    const c = s => agents.filter(a => a.status === s).length
    const parts = [n + (n === 1 ? " session" : " sessions")]
    if (c("blocked")) parts.push(c("blocked") + (c("blocked") === 1 ? " needs approval" : " need approval"))
    if (c("working")) parts.push(c("working") + " working")
    if (!c("blocked") && !c("working")) parts.push(c("done") ? c("done") + " done" : "all idle")
    return parts.join(" · ")
}

// /home/me/git/x → ~/git/x
function shortPath(p, home) {
    if (!p) return ""
    if (home && (p === home || p.startsWith(home + "/"))) return "~" + p.slice(home.length)
    return p
}
function folderName(p) {
    if (!p || p === "/") return ""
    return p.replace(/\/+$/, "").split("/").pop()
}
// the Claude app runs a session without a folder in a scratch folder of its own
function isScratch(p) { return typeof p === "string" && /\/\.config\/Claude\/scratch-workspaces\//.test(p) }
// the folder line of a row: "~/git/x", "No folder" for the app's scratch folders
function folderLabel(p, home) {
    if (isScratch(p)) return "No folder"
    return shortPath(p, home)
}

// Sessions the owner hid from the list: { "<key>": hiddenAt (ms) }. Only an idle session
// can be hidden, and it stays hidden only while it is idle and hasn't finished a turn
// since: working again, waiting, or a newer finish time brings it back.
const HIDDEN_DAYS = 30
const MAX_HIDDEN = 200
function isHidden(a, hidden) {
    const at = hidden ? hidden[a.key] : undefined
    if (!(at > 0) || a.status !== "idle") return false
    const f = (a.times || {}).finishedAt
    return !(f > at)
}
// the hidden map after a look at the sessions (a new object): entries of sessions that
// came back are dropped, so are entries of sessions gone for HIDDEN_DAYS
function keepHidden(hidden, agents, now) {
    const out = {}
    let n = 0
    for (const k of Object.keys(hidden || {})) {
        const at = hidden[k]
        const a = agents.find(x => x.key === k)
        if (a ? !isHidden(a, hidden) : now - at > HIDDEN_DAYS * 86400000) continue
        if (++n > MAX_HIDDEN) break
        out[k] = at
    }
    return out
}
// the hidden map read back from its state file (anything odd is dropped)
function loadHidden(o, now) {
    const out = {}
    if (!o || typeof o !== "object" || Array.isArray(o)) return out
    let n = 0
    for (const k of Object.keys(o)) {
        if (!/^[A-Za-z0-9_-]{1,64}$/.test(k) || !okTime(o[k], now)) continue
        if (++n > MAX_HIDDEN) break
        out[k] = o[k]
    }
    return out
}
// "2 idle sessions hidden"
function hiddenLabel(n) { return n + (n === 1 ? " idle session hidden" : " idle sessions hidden") }

// Claude Code keeps a session's transcript in <claude dir>/projects/<its folder, every
// character that isn't a letter or digit as "-">/<session id>.jsonl
function transcriptFile(cwd, sessionId, claudeDir) {
    if (!cwd || !claudeDir || typeof sessionId !== "string" || !/^[A-Za-z0-9_-]{1,64}$/.test(sessionId)) return ""
    return claudeDir + "/projects/" + cwd.replace(/[^A-Za-z0-9]/g, "-") + "/" + sessionId + ".jsonl"
}
// the end of a transcript → the time of its last message in ms, 0 when none
// (resuming a session appends lines without a timestamp, so the file's mtime isn't it)
function lastTimestamp(text, now) {
    let best = 0
    const re = /"timestamp":"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z)"/g
    let m
    while ((m = re.exec(String(text ?? ""))) !== null) {
        const t = Date.parse(m[1])
        if (isFinite(t) && t > best && t <= now + 60000) best = t
    }
    return best
}
