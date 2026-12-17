.pragma library

// The Servers app's rules as plain functions (services/ServerStore.qml and ServerRuns.qml
// call them; tests/lib.test.mjs loads this file as it is).
//   info    one entry of ServerStore.info        server   one entry of ServerStore.servers
// Colours are tone names, mapped to Colors.* in ServerStore.toneColor:
//   "grey" | "red" | "warning" | "orange" | "green" | "purple" | "accent"
// Nothing here changes what it is given.

function _n(x) { return Number(x) || 0 }
function _list(x) { return Array.isArray(x) ? x : [] }
function _plural(n, one, many) { return n + " " + (n === 1 ? one : many) }

// ── Time ────────────────────────────────────────────────────────────────────
// "3 min ago" / "5 h ago" / "2 d ago" ("" when there is no time)
function ago(ms, now) {
    const t = _n(ms)
    if (t <= 0) return ""
    const s = Math.max(0, Math.floor((_n(now) - t) / 1000))
    if (s < 60) return "just now"
    if (s < 3600) return Math.floor(s / 60) + " min ago"
    if (s < 86400) return Math.floor(s / 3600) + " h ago"
    if (s < 21 * 86400) return Math.floor(s / 86400) + " d ago"
    return Math.floor(s / (7 * 86400)) + " weeks ago"
}
// what is left until a time: "1:20", from an hour on "1:02:05"; "0:00" when it is over
function countdown(untilMs, now) {
    const s = Math.max(0, Math.ceil((_n(untilMs) - _n(now)) / 1000))
    const two = x => (x < 10 ? "0" : "") + x
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
    return h > 0 ? h + ":" + two(m) + ":" + two(s % 60) : m + ":" + two(s % 60)
}

// ── Health checks around an update ──────────────────────────────────────────
// check = ServerRuns.checkTask(name): { updating, verifyUntil (ms), verifyChecks } or null
//   updating: an update is working on the server; its checks do not count until its verify
//   verifyChecks { ok, total, failed: [names], bad }: what the update's verify saw last
// → { hide, failed: [names], ok, total, bad }
function _checks(info, check) {
    const i = info ?? {}
    const vc = check && check.verifyChecks ? check.verifyChecks : null
    if (vc) return { hide: !!check.updating, failed: _list(vc.failed), ok: _n(vc.ok), total: _n(vc.total), bad: _n(vc.bad) }
    const all = _list(i.checks)
    const failed = Array.isArray(i.failedChecks) ? i.failedChecks : all.filter(c => c && !c.ok).map(c => String(c.name))
    const total = i.checksTotal !== undefined ? _n(i.checksTotal) : all.length
    return { hide: !!(check && check.updating), failed: failed, ok: Math.max(0, total - failed.length), total: total, bad: _n(i.containersBad) }
}

// the checks line: { state: "updating" | "rechecking" | "ok" | "failed" | "none", ok, total, until }
//   updating    an update runs on it and its verify has not started (grey)
//   rechecking  inside the verify: grey with the countdown to `until`; never red in there,
//               "ok" at once when every check passes
//   after it    the verify's last word counts until a newer check is on file
function checkView(info, task) {
    const c = _checks(info, task)
    const until = task ? _n(task.verifyUntil) : 0
    if (task && task.updating) {
        if (until <= 0) return { state: "updating", ok: c.ok, total: c.total, until: 0 }
        if (task.verifyChecks && c.total > 0 && c.failed.length === 0 && c.bad === 0) return { state: "ok", ok: c.ok, total: c.total, until: until }
        return { state: "rechecking", ok: c.ok, total: c.total, until: until }
    }
    if (c.total === 0) return { state: "none", ok: 0, total: 0, until: 0 }
    return { state: c.failed.length > 0 ? "failed" : "ok", ok: c.ok, total: c.total, until: 0 }
}

// ── State of a server ───────────────────────────────────────────────────────
function _known(i) { return !!i && i.scanOk === true && i.reachable !== false && i.reachable !== null && i.reachable !== undefined }
function _waiting(i) { return _n(i.packages) + _n(i.containers) + _n(i.aioNew) }
function _broken(i, check) {
    const c = _checks(i, check)
    return !c.hide && (c.failed.length > 0 || c.bad > 0)
}

// one colour per state, everywhere in the app:
//   grey     offline / nothing known yet / the last scan failed
//   red      important: failing health checks, unhealthy containers, security updates
//   warning  a reboot is needed
//   orange   updates waiting, containers waiting for a restart
//   green    nothing to do
// (check: optional, ServerRuns.checkTask(name); checks do not count while it updates)
function tone(info, check) {
    const i = info
    if (!_known(i)) return "grey"
    if (_broken(i, check) || _n(i.security) > 0) return "red"
    if (i.reboot) return "warning"
    if (_waiting(i) + _n(i.restartPending) > 0) return "orange"
    return "green"
}
// worst first: 4 offline · 3 red · 2 reboot needed · 1 updates · 0
function severity(info, check) {
    const i = info
    if (!i) return 0
    if (i.reachable === false) return 4
    if (_broken(i, check) || _n(i.security) > 0) return 3
    if (i.reboot) return 2
    if (_waiting(i) + _n(i.restartPending) > 0) return 1
    return 0
}

// ── Badges (the card's corner, the list's State) ────────────────────────────
// [{ key, text, tone, tip }], worst first. Package and container counts are the tiles,
// never badges. opts: { now (ms), oldScanHours: 12, check: ServerRuns.checkTask(name) }
function badges(info, server, opts) {
    const i = info ?? {}, s = server ?? {}, o = opts ?? {}
    const now = o.now !== undefined ? _n(o.now) : Date.now()
    const oldHours = _n(o.oldScanHours) > 0 ? _n(o.oldScanHours) : 12
    const out = []
    const add = (key, text, tone, tip) => out.push({ key: key, text: text, tone: tone, tip: tip ?? "" })
    const noSsh = e => String(e ?? "").replace(/^ssh: /, "")
    const offline = i.reachable === false

    if (offline) add("offline", "offline", "grey", "offline" + (i.error ? ": " + noSsh(i.error) : ""))

    const c = _checks(i, o.check)
    if (!c.hide && !offline && c.failed.length > 0) {
        const details = _list(i.checks).filter(x => x && !x.ok && c.failed.includes(String(x.name)))
                                       .map(x => x.name + (x.detail ? ": " + x.detail : ""))
        add("checks", c.failed.length === 1 ? c.failed[0] + " failed" : c.failed.length + " services failed", "red",
            details.length === c.failed.length ? details.join("\n") : c.failed.join("\n"))
    }
    if (!c.hide && !offline && c.bad > 0)
        add("unhealthy", c.bad + " unhealthy", "red", _plural(c.bad, "container is", "containers are") + " restarting or unhealthy")
    if (_n(i.security) > 0)
        add("security", i.security + " security", "red", "Security updates: most don't need a reboot; if one does, the card says so after the update")
    if (i.scanned === true && i.scanOk !== true && !offline)
        add("scanFailed", "scan failed", "grey", noSsh(i.scanError) || "the scan couldn't get in")
    if (i.reboot === true && !offline)
        add("reboot", "reboot needed", "warning", s.noReboot || i.proxmox ? "Needs a reboot (never rebooted automatically: do it by hand)" : "Needs a reboot")
    if (i.stale === true) add("rescan", "rescan", "grey", "Updated since the last scan: scan again for the current state")
    if (i.scanned !== true && !offline && i.apiOnly !== true) add("notScanned", "not scanned", "grey", "Never scanned: Scan looks for updates and runs its health checks")
    const last = _n(i.lastScan)
    if (i.scanned === true && last > 0 && now - last > oldHours * 3600000)
        add("oldScan", "scanned " + ago(last, now), "grey", "The last scan is older than " + oldHours + " hours")
    if (_n(i.aioWaiting) > 0)
        add("aio", "Nextcloud AIO", _n(i.aioNew) > 0 ? "orange" : "grey",
            _plural(_n(i.aioWaiting), "Nextcloud AIO container has", "Nextcloud AIO containers have") + " a newer image"
            + (_n(i.aioNew) > 0 ? ": updated through AIO's own script" : " (left alone: turn it on in Edit → Nextcloud AIO)"))
    if (_n(i.plainNew) > 0)
        add("plain", i.plainNew + " plain", s.plainContainers ? "orange" : "grey",
            _plural(_n(i.plainNew), "container", "containers") + " started with docker run " + (_n(i.plainNew) === 1 ? "has" : "have") + " a newer image"
            + (s.plainContainers ? "" : " (not updated: turn it on in Edit)"))
    if (i.apiOnly === true)
        add("apiOnly", "API only", "grey", "Reached only through its API, for snapshots of its guests. The tool doesn't log in over SSH, so it doesn't scan or update the host itself")
    // not while a task changes the server (an update or its recheck): "up to date" would be a guess then
    const busy = !!(o.check && (o.check.updating || o.check.verifyChecks))
    if (out.length === 0 && !busy && _known(i) && _waiting(i) + _n(i.restartPending) === 0 && !i.reboot)
        add("upToDate", "up to date", "green", "Nothing to update at the last scan")
    return out
}

// the list's State column: { text, tone, more, tip }
//   task: ServerRuns.taskOf(name) or null (its line comes first)
//   then the worst badge as words (a failing check reads "gitlab fails"), `more` = how many
//   further badges there are, `tip` = all of them; else "Updates wait" / "up to date"
function stateWords(info, server, task, opts) {
    if (task) {
        const line = task.waiting ? task.text : (task.short || task.text || "")
        return { text: (task.title ? task.title + (line ? "  ·  " : "") : "") + line, tone: task.waiting ? "grey" : "accent", more: 0, tip: task.text ?? "" }
    }
    const i = info ?? {}
    const list = badges(i, server, opts)
    if (list.length > 0) {
        const b = list[0]
        let text = b.text
        if (b.key === "checks") {
            const c = _checks(i, (opts ?? {}).check)
            text = c.failed.length === 1 ? c.failed[0] + " fails" : c.failed.length + " services fail"
        }
        return { text: text, tone: b.tone, more: list.length - 1, tip: list.map(x => x.text).join("  ·  ") }
    }
    if (_known(i) && _waiting(i) > 0) return { text: "Updates wait", tone: "orange", more: 0, tip: "" }
    if (_known(i) && _n(i.restartPending) > 0) return { text: "Restart waits", tone: "orange", more: 0, tip: "" }
    if (_known(i)) return { text: "up to date", tone: "green", more: 0, tip: "" }
    return { text: "unknown", tone: "grey", more: 0, tip: "" }
}

// ── Sorting the list ────────────────────────────────────────────────────────
// keys: name | os | packages | security | containers | restart | checks | state
// The natural order of a key: names and systems A → Z, numbers the largest first, checks
// the most failing first, state the worst first. desc turns it round. Same value: by name.
// infoOf: a function (name → info) or the info map itself. Returns a sorted copy.
function sortServers(list, infoOf, key, desc) {
    const src = _list(list).slice()
    const get = typeof infoOf === "function" ? infoOf : (n => (infoOf ?? {})[n])
    const inf = s => get(s.name) ?? {}
    const text = (a, b) => String(a).toLowerCase() < String(b).toLowerCase() ? -1 : String(a).toLowerCase() > String(b).toLowerCase() ? 1 : 0
    const num = f => (a, b) => f(inf(b)) - f(inf(a))
    const by = {
        name: (a, b) => text(a.name, b.name),
        os: (a, b) => text(inf(a).osName || inf(a).os || "￿", inf(b).osName || inf(b).os || "￿"),
        packages: num(i => _n(i.packages)),
        security: num(i => _n(i.security)),
        containers: num(i => _n(i.containers)),
        restart: num(i => _n(i.restartPending)),
        checks: num(i => _n(i.checksFailed) * 1000 + _n(i.containersBad)),
        state: num(i => severity(i))
    }[key]
    if (!by) return src
    const sign = desc ? -1 : 1
    return src.map((s, k) => ({ s: s, k: k }))
              .sort((a, b) => sign * by(a.s, b.s) || text(a.s.name, b.s.name) || a.k - b.k)
              .map(x => x.s)
}

// ── Wave groups ─────────────────────────────────────────────────────────────
// waveGroups = how many consecutive waves each group has. Missing or not fitting (not
// whole numbers above 0, or their sum is not the number of waves): one group with every wave.
function groupCounts(waves, waveGroups) {
    const n = _list(waves).length
    if (n === 0) return []
    const g = _list(waveGroups)
    const ok = g.length > 0 && g.every(x => typeof x === "number" && Math.floor(x) === x && x > 0) && g.reduce((a, b) => a + b, 0) === n
    return ok ? g.slice() : [n]
}
// → [[wave, …], …] (a wave is [names])
function groupsOfWaves(waves, waveGroups) {
    const w = _list(waves), out = []
    let at = 0
    for (const c of groupCounts(w, waveGroups)) { out.push(w.slice(at, at + c)); at += c }
    return out
}
// 1-based number of the group a server is updated in (0 = in no wave)
function groupOf(groups, name) {
    const g = _list(groups)
    for (let k = 0; k < g.length; k++) if (_list(g[k]).some(w => _list(w).includes(name))) return k + 1
    return 0
}
// the counts after the waves changed: `waves` is the new list in the old positions (emptied
// waves still in it, new waves at the end: they join the last group); empty waves leave
// their group, an emptied group goes. counts: groupCounts of the list before.
function countsAfter(waves, counts) {
    const w = _list(waves), c = _list(counts).slice()
    if (c.length === 0) return []
    const old = c.reduce((a, b) => a + b, 0)
    if (w.length > old) c[c.length - 1] += w.length - old
    const out = []
    let at = 0
    for (const n of c) {
        const kept = w.slice(at, at + n).filter(x => _list(x).length > 0).length
        if (kept > 0) out.push(kept)
        at += n
    }
    return out
}

// ── A run's steps and its per-server entry ──────────────────────────────────
// same keys and names as the engine (scripts/servers): change the wording there
var _steps = {
    update: [["look", "Look"], ["checks", "Checks before"], ["snapshot", "Snapshot"], ["images", "Images"],
             ["containers", "Containers"], ["packages", "Packages"], ["reboot", "Reboot"], ["verify", "Verify"]],
    scan: [["connect", "Connect"], ["packages", "Packages"], ["reboot", "Reboot needed?"], ["containers", "Containers"], ["checks", "Health checks"]],
    check: [["checks", "Health checks"]]
}
// [{ key, name }] for a mode ("update" | "scan" | "check"; a scan without checks has four)
function steps(mode, withChecks) {
    const l = _steps[mode] ?? []
    return (mode === "scan" && !withChecks ? l.slice(0, 4) : l).map(x => ({ key: x[0], name: x[1] }))
}
function _stepsFor(count) {
    const l = count === 8 ? steps("update") : count === 5 ? steps("scan", true) : count === 4 ? steps("scan", false) : count === 1 ? steps("check") : []
    const out = []
    for (let k = 0; k < count; k++) out.push({ key: l[k] ? l[k].key : "", name: l[k] ? l[k].name : "", state: "later" })
    return out
}

// what a run knows about one server
function blank() {
    return { phase: "", status: "", log: "", seconds: 0, problems: [], step: null, steps: [], wait: null, verifyUntil: 0, verifyChecks: null }
}
var _fine = ["ok", "up-to-date", "needs-look", "healthy", "unhealthy"]

// the entry after an event: step · wait · verify · check (during the verify) · phase · result.
// Any other event, or one without what it needs: the entry as it was (a copy with every field).
//   step    steps[n-1] takes the event's state; a step that was "now" is done; ends a wait
//   result  the step it stopped in stays "now" and is named in stoppedAt unless it went through
// now (ms, optional): when the event was read; a result keeps it as `ended`
function reduce(per, event, now) {
    const p = Object.assign(blank(), per ?? {})
    const e = event ?? {}
    switch (e.event) {
    case "step": {
        const n = Math.floor(_n(e.n)), count = Math.floor(_n(e.of))
        if (n < 1 || count < 1 || n > count || count > 64) return p
        let list = _list(p.steps).length === count ? p.steps.map(s => Object.assign({}, s)) : _stepsFor(count)
        const skip = e.state === "skip"
        if (!skip) list = list.map(s => s.state === "now" ? Object.assign(s, { state: "done" }) : s)
        list[n - 1] = { key: String(e.key ?? list[n - 1].key), name: String(e.name ?? list[n - 1].name), state: skip ? "skip" : "now" }
        p.steps = list
        if (!skip) p.step = { n: n, of: count, key: list[n - 1].key, name: list[n - 1].name }
        p.wait = null
        if (e.log) p.log = String(e.log)
        return p
    }
    case "wait":
        p.wait = { reason: String(e.reason ?? ""), "for": _list(e["for"]).map(String), text: String(e.text ?? "") }
        return p
    case "verify":
        p.verifyUntil = _n(e.until) * 1000
        p.verifyTimeout = _n(e.timeout)
        return p
    case "check": {
        if (e.during !== "verify") return p
        const all = _list(e.checks)
        const failed = all.filter(c => c && !c.ok).map(c => String(c.name))
        const bad = _list(e.containers).filter(c => c && (c.status === "restarting" || c.health === "unhealthy")).length
        p.verifyChecks = { ok: all.length - failed.length, total: all.length, failed: failed, bad: bad }
        return p
    }
    case "phase":
        p.phase = String(e.text ?? "")
        if (e.log) p.log = String(e.log)
        return p
    case "result": {
        p.phase = ""
        p.status = String(e.status ?? "")
        p.seconds = _n(e.seconds)
        p.problems = _list(e.problems)
        if (e.log) p.log = String(e.log)
        p.summary = String(e.summary ?? "")
        p.look = _list(e.look)
        p.notes = _list(e.notes)
        p.reboot = e.reboot
        p.packages = _list(e.packages).length
        p.containers = _list(e.containers).length
        p.wait = null
        p.verifyUntil = 0
        p.ended = _n(now)
        if (_fine.includes(p.status)) {
            p.steps = _list(p.steps).map(s => s.state === "now" ? Object.assign({}, s, { state: "done" }) : s)
            p.stoppedAt = null
        } else p.stoppedAt = p.step
        p.step = null
        return p
    }
    }
    return p
}
