.pragma library

// Pure logic of the agent overview (services/Agents.qml, the bar's agents chip):
// reading `herdr agent list`, keeping when each agent changed state, ordering
// and the labels. No QML, no I/O; tested in tests/lib.test.mjs.
//
// herdr (what the agent bridge wraps) has no timestamps, so the times are ours:
// times = { "<key>": { status, since, finishedAt, approx, guess } } (ms since epoch)
//   since       when it entered its current status (null = it already was in it when first seen)
//   finishedAt  when its last turn ended (working / blocked → idle / done); null = unknown
//   approx      finishedAt is a guess (newest transcript of its folder)
//   guess       still to be guessed (first seen idle / done, or it finished while nobody looked)
//   seen        when it was last seen (a change seen after a gap — shell off, chip removed —
//               happened at some unknown time in between, so it is not stamped)

// the states herdr reports; anything else is "unknown"
const STATES = ["working", "blocked", "done", "idle", "unknown"]
const BUSY = { working: true, blocked: true }
const MAX_AGENTS = 100
// longer than this between two looks = we don't know when a change happened
const GAP_MS = 30000

// herdr text is outside data: plain text, no control characters, capped
function clean(s, max) {
    if (typeof s !== "string") return ""
    s = s.replace(/[\u0000-\u001f\u007f-\u009f​-‏‪-‮⁦-⁩]/g, " ").replace(/\s+/g, " ").trim()
    return s.length > max ? s.slice(0, max - 1) + "…" : s
}
function cleanPath(s) {
    if (typeof s !== "string" || !s.startsWith("/") || s.length > 4096 || /[\u0000-\u001f\u007f]/.test(s)) return ""
    return s
}

// stdout of `herdr agent list` → { ok, agents: [{ key, id, name, kind, status, cwd, title }], error }
function parseList(stdout) {
    let d
    try { d = JSON.parse(stdout) } catch (e) { return { ok: false, agents: [], error: "herdr answered with something other than JSON" } }
    if (d && d.error) return { ok: false, agents: [], error: errorText(d) }
    const list = d && d.result && Array.isArray(d.result.agents) ? d.result.agents : null
    if (!list) return { ok: false, agents: [], error: "herdr's agent list had no agents field" }
    const out = [], seen = {}
    for (const a of list.slice(0, MAX_AGENTS)) {
        if (!a || typeof a !== "object") continue
        const id = clean(a.pane_id, 64)
        if (id === "") continue
        const key = clean(a.terminal_id, 64) || id
        if (seen[key]) continue
        seen[key] = true
        const st = typeof a.agent_status === "string" ? a.agent_status : ""
        out.push({
            key: key, id: id,
            name: clean(a.name, 64) || id,
            kind: clean(a.agent, 32),
            status: STATES.indexOf(st) >= 0 ? st : "unknown",
            cwd: cleanPath(a.cwd),
            title: clean(a.terminal_title_stripped, 200)
        })
    }
    return { ok: true, agents: out, error: "" }
}

// herdr's error envelope ({"error": {"code", "message"}}, on stderr) → one line
function errorText(textOrObj) {
    let d = textOrObj
    if (typeof d === "string") { try { d = JSON.parse(d) } catch (e) { return clean(d, 200) } }
    const m = d && d.error ? (typeof d.error === "string" ? d.error : d.error.message) : ""
    return clean(m, 200)
}

// the times after one look at the list (a new object; the old one is not changed).
// Agents that are gone are dropped.
function merge(times, agents, now) {
    const out = {}
    for (const a of agents) {
        const p = times && times[a.key]
        const done = a.status === "idle" || a.status === "done"
        if (!p) {
            out[a.key] = { status: a.status, since: null, finishedAt: null, approx: false, guess: done, seen: now }
            continue
        }
        const e = { status: a.status, since: p.since, finishedAt: p.finishedAt, approx: p.approx, guess: p.guess, seen: now }
        if (p.status !== a.status) {
            const gap = !(p.seen > 0) || now - p.seen > GAP_MS
            e.since = gap ? null : now
            // a turn ended: working / blocked / unknown → idle / done. done → idle (seen) keeps the time.
            if (done && p.status !== "idle" && p.status !== "done") {
                if (gap) { e.finishedAt = null; e.approx = false; e.guess = true }
                else { e.finishedAt = now; e.approx = false; e.guess = false }
            }
            if (BUSY[a.status]) e.guess = false
        }
        out[a.key] = e
    }
    return out
}

// a valid times object read back from the state file (anything odd is dropped)
function loadTimes(o, now) {
    const out = {}
    if (!o || typeof o !== "object" || Array.isArray(o)) return out
    const okT = t => t === null || (typeof t === "number" && isFinite(t) && t > 0 && t <= now + 60000)
    let n = 0
    for (const k of Object.keys(o)) {
        if (++n > MAX_AGENTS || k.length > 64) break
        const e = o[k]
        if (!e || STATES.indexOf(e.status) < 0 || !okT(e.since ?? null) || !okT(e.finishedAt ?? null) || !okT(e.seen ?? null)) continue
        out[k] = { status: e.status, since: e.since ?? null, finishedAt: e.finishedAt ?? null, approx: e.approx === true, guess: e.guess === true, seen: e.seen ?? null }
    }
    return out
}

// display order: needs you (blocked), working, done (unseen), idle, unknown; newest change first
function order(agents, times) {
    const rank = { blocked: 0, working: 1, done: 2, idle: 3, unknown: 4 }
    const t = a => { const e = times[a.key] || {}; return (BUSY[a.status] ? e.since : e.finishedAt) || 0 }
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
function stateLabel(status) { return STATE_LABEL[status] || "Unknown" }

// the time line under the state: "for 4 min", "14:32 (approx.)", "" when unknown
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
                                     : "Was already " + (status === "blocked" ? "waiting" : "working") + " when the shell started"
    if (status === "idle" || status === "done") {
        if (!e.finishedAt) return "Finish time unknown"
        return "Finished " + when(e.finishedAt, now) + (e.approx ? " (approx., from its last transcript write)" : "")
    }
    return ""
}

// "2 agents · 1 working · 1 needs approval"
function summary(agents) {
    const n = agents.length
    if (n === 0) return "No agents running"
    const c = s => agents.filter(a => a.status === s).length
    const parts = [n + (n === 1 ? " agent" : " agents")]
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

// Claude Code keeps a folder's transcripts in ~/.claude/projects/<the path, every
// character that isn't a letter or digit as "-">
function transcriptDir(cwd, home) {
    if (!cwd || !home) return ""
    return home + "/.claude/projects/" + cwd.replace(/[^A-Za-z0-9]/g, "-")
}
// `find … -printf '%T@\n'` → newest mtime in ms, 0 when none
function newestMtime(stdout, now) {
    let best = 0
    for (const l of String(stdout).split("\n")) {
        const t = Math.round(parseFloat(l) * 1000)
        if (isFinite(t) && t > best && t <= now + 60000) best = t
    }
    return best
}
