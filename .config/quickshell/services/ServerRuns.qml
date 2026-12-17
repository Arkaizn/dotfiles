pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.services
import qs.services.lib
import "lib/ServerLogic.js" as Logic

// Scans, health checks and updates of the Servers app: manage-svs.sh --json,
// started detached so a config reload or a shell restart never kills an update
// halfway (it writes its events to <dataDir>/state/runs/<time>-<mode>.jsonl;
// this follows the file with `tail --pid`, and finds a run that's still going
// again after a restart).
//
// Every start is immediate: tasks run side by side, the script keeps them apart (one
// changing task per server, waves, "other tasks wait"). There is no queue any more.
//
//   start(mode, servers, opts)   mode: "scan" | "check" | "update" | "command" | "snapshots"
//                                opts: { only: "security" | "os" | "containers" | "", reboot: "none" | "auto", snapshot: "off" | "keep" | "drop",
//                                        snapshotFail: "skip" | "update" }
//                                scan:      with the health checks, in the same run (opts.checks false: without)
//                                command:   opts { title, script } (scripts/servers/run-command.sh)
//                                snapshots: opts { ids: ["node:tool:vmid:snapshot"] } (deletes them)
//   scanAll(servers)             the one Scan: updates and health checks (the buttons and the timer)
//   stop(id)                     Ctrl-C for the script: running servers finish, nothing new starts
//   stopTask(runId, name)        that server's task: an update stops at its next safe point, a scan /
//                                check / command is cut off (a run with one server: killed)
//   abortServer(name)            the same for the task the card shows
//   abortRun(id)                 an update: every server stops at its next safe point, nothing new starts;
//                                anything else (scan, checks, command): killed
//   killRun(id)                  kill it now, whatever it does (an update can be left half done)
//   answer(id, label)            answer a question of the script (asks: roll back? …)
//   runs                         every run that is going and the last finished ones, newest first:
//                                { id, busy, mode, title, auto, servers, waves, groups, held, per: { name:
//                                { phase, status, log, seconds, problems, step, steps, wait, verifyUntil,
//                                  verifyChecks, … } }, lines, done, result, exit, report, log, error,
//                                  started, startedMs, endedMs }
//   taskOf(name) · tasksOf(name) · updating(name) · recheckUntil(name) · checkTask(name)
//                                what runs on a server right now
//   activeCount · finished · busyRuns · anyBusy · run (the one the old panel shows) · busy · progress
//   openLog(path) / closeLog(path) / logLines[path]     a server's output file, followed live
//
// Automatic (this device's own preferences, ServerStore.prefs):
//   autoScan (default true): a scan 1 min after the shell starts (unless the last one is
//   under 30 min old) and every scanHours (default 6); and one after every update, of its servers.
//   notify (default true): a notification when a scan finds something new to act on
//   (security updates, reboot needed), with Show / Update security;
//   and when an update finishes.
Singleton {
    id: root

    readonly property string script: ServerStore.script
    readonly property string runsDir: ServerStore.dataDir + "/state/runs"
    readonly property bool autoScan: ServerStore.prefs.autoScan ?? true
    readonly property bool notifyOn: ServerStore.prefs.notify ?? true
    readonly property bool askOnFailure: ServerStore.prefs.askOnFailure ?? true
    readonly property real askMinutes: Math.max(1, Math.min(720, Number(ServerStore.prefs.askMinutes) || 30))
    readonly property real scanHours: Math.max(1, Math.min(168, Number(ServerStore.prefs.scanHours) || 6))

    // Several runs can go at the same time (the script locks each server on its own).
    //   runs       every run that is going, plus the last few finished ones, newest first
    //   run        the one the window shows (curId): the newest, or the one picked in the panel
    //   busy       that one is still going · anyBusy: something is · busyRuns
    // A run: { id, busy, file, mode, title, auto, servers, waves, groups, planned, held, per,
    //          lines, done, result, exit, report, log, error, started, startedMs, endedMs, opts,
    //          ctl, asks, aborting, aborted }
    //   groups   the plan's wave groups [[wave, …], …] · held { group, because: [names] }: the
    //            groups from that one on were not started, because those servers failed
    //   per[name]  ServerLogic.blank() and what the events add (ServerLogic.reduce)
    property var runs: []
    property string curId: ""
    readonly property var run: runs.find(r => r.id === curId) ?? (runs.length ? runs[0] : null)
    readonly property bool busy: !!run && run.busy
    readonly property var busyRuns: runs.filter(r => r.busy)
    readonly property bool anyBusy: busyRuns.length > 0
    readonly property string busyMode: busy && run ? run.mode : ""
    function getR(id) { return runs.find(r => r.id === id) ?? null }
    function putR(r) { runs = runs.map(x => x.id === r.id ? r : x) }
    // a scan / check / update is going (whichever run it is)
    function running(mode) { return busyRuns.some(r => r.mode === mode) }
    function show(id) { if (getR(id)) { curId = id; dismissed = false } }
    property string lastError: ""
    // finished and everything fine: the panel may go away by itself (RunPanel)
    property bool dismissed: false

    // ── The queue is gone (2026-12) ─────────────────────────────────────────
    // Everything starts at once. What is left of it keeps old callers and the IPC working:
    // an empty list and functions that do nothing. The list an older version kept across
    // reloads is dropped at load (PersistentProperties below; `booted` is still used).
    readonly property var queue: []
    readonly property bool paused: false
    PersistentProperties {
        id: keep
        reloadableId: "serverRunsQueue"
        property string queue: "[]"
        // set once the start of this shell was handled: a config reload isn't a boot
        property bool booted: false
    }
    function qitem(mode, servers, opts, auto) {
        return { id: "q" + Date.now().toString(36) + Math.floor(Math.random() * 1e4).toString(36), mode: mode, servers: servers ?? [], opts: opts ?? {}, auto: !!auto }
    }
    function enqueue(mode, servers, opts, auto) {}
    function removeQueued(id) {}
    function clearQueue() {}
    function resume() {}
    function startNext() {}
    function describeRun(r) { return describe({ mode: r.mode, servers: r.mode === "snapshots" || r.servers.length >= ServerStore.active.length ? [] : r.servers, opts: r.opts }) }
    // "Update · security only · 3 servers"
    function describe(q) {
        const n = (q.servers ?? []).length
        const who = n === 0 ? "all servers" : n === 1 ? q.servers[0] : n + " servers"
        switch (q.mode) {
        case "scan": return "Scan · " + who
        case "check": return "Health checks · " + who
        case "update": return ({ security: "Security updates · ", os: "Packages · ", containers: "Containers · " }[q.opts?.only ?? ""] ?? "Update · ") + who
        case "command": return "“" + (q.opts?.title || "Command") + "” · " + who
        case "snapshots": return "Delete " + (q.opts?.ids ?? []).length + " snapshots"
        }
        return q.mode
    }
    // a run's name: "Update", "Scan", "Reboot" (a command's own title) …
    function titleOf(mode, opts) {
        switch (mode) {
        case "scan": return "Scan"
        case "check": return "Health checks"
        case "update": return ({ security: "Security updates", os: "Packages", containers: "Containers" })[opts?.only ?? ""] ?? "Update"
        case "command": return String(opts?.title || "Command")
        case "snapshots": return "Delete snapshots"
        }
        return String(mode)
    }

    readonly property real progress: {
        if (!run || !run.servers.length) return 0
        const n = run.servers.length
        if (run.mode !== "update") return Object.values(run.per).filter(p => p.status !== "").length / n
        const done = Object.values(run.per).filter(p => p.status !== "").length
        return Math.min(1, done / n)
    }
    // what a running run is doing on this server right now (any run), and which kind of run
    function runWith(name) { return busyRuns.find(r => r.per[name] !== undefined) ?? null }
    function per(name) { return runWith(name)?.per[name] ?? null }
    function modeOf(name) { return runWith(name)?.mode ?? "" }
    // the newest result a run has for this server
    function resultOf(name) { return runs.find(r => r.per[name] && r.per[name].status !== "")?.per[name].status ?? "" }

    // ── Next to a run that is going ─────────────────────────────────────────
    // Nothing stops a start any more. overlaps: the same server is in a running update (or
    // this is an update and something runs on it), for the confirmation's wording: the
    // script then lets the second one wait.
    function overlaps(mode, servers) {
        const mine = servers.length ? servers : ServerStore.active.map(s => s.name)
        return busyRuns.some(r => (mode === "update" || r.mode === "update") && r.servers.some(s => mine.includes(s)))
    }
    function canAlongside(mode, servers) { return true }

    // ── What runs on a server ───────────────────────────────────────────────
    // Worked out once per change of `runs` and only handed on when it really differs: a
    // card reads these, so a run's log lines don't make every card think again.
    //   _tasks[name]       [{ runId, mode, title, auto, aborting, entry }] over the running runs, newest first
    //   _checkTasks[name]  { updating, verifyUntil, verifyChecks, ended }
    property var _tasks: ({})
    property var _checkTasks: ({})
    property string _tasksKey: "{}"
    property string _checkKey: "{}"
    onRunsChanged: Qt.callLater(_derive)
    function inPlan(r, name) { return (r.waves ?? []).some(w => Array.isArray(w) && w.includes(name)) }
    function _derive() {
        const tasks = {}, checks = {}
        for (const r of runs) {                                    // newest first
            if (!r || !r.per) continue
            const upd = r.mode === "update"
            for (const name of Object.keys(r.per)) {
                const p = r.per[name]
                if (!p) continue
                const done = (p.status ?? "") !== ""
                // an update's server that is not in its plan has nothing to do
                const open = !!r.busy && !done && !(upd && r.planned === true && !inPlan(r, name))
                if (open) {
                    if (!tasks[name]) tasks[name] = []
                    tasks[name].push({ runId: r.id, mode: r.mode, title: r.title ?? titleOf(r.mode, r.opts), auto: !!r.auto,
                                       aborting: !!(p.aborting || r.aborting || r.aborted), entry: p })
                }
                if (!upd) continue
                // its checks go grey only once the update changes the server (step 3 "snapshot" on),
                // not while it still waits for another server or only looks
                const changing = (p.step?.n ?? 0) >= 3 || (p.verifyUntil ?? 0) > 0
                if (open && changing) { if (!(checks[name] && checks[name].updating)) checks[name] = { updating: true, verifyUntil: p.verifyUntil ?? 0, verifyChecks: p.verifyChecks ?? null, ended: 0 } }
                // through, with what its verify saw: that counts until a newer check is on file
                else if (!checks[name] && done && p.verifyChecks) checks[name] = { updating: false, verifyUntil: 0, verifyChecks: p.verifyChecks, ended: p.ended ?? 0 }
            }
        }
        const tk = JSON.stringify(tasks), ck = JSON.stringify(checks)
        if (tk !== _tasksKey) { _tasksKey = tk; _tasks = tasks }
        if (ck !== _checkKey) { _checkKey = ck; _checkTasks = checks }
    }
    // [{ runId, mode, title, auto, aborting, entry }]: every task that is working on this server
    // or waiting to (entry = the run's per[name])
    function tasksOf(name) { return _tasks[name] ?? [] }
    // the one a card shows (an update wins over a scan), or null:
    //   { runId, mode, title, auto, text, short, step, waiting, wait, canStop, aborting }
    //   short "5 of 8  ·  Packages" · text the same plus the script's own line when it says
    //   more; waiting: text = what it waits for ("waits for r-arch1")
    function taskOf(name) {
        const l = _tasks[name]
        if (!l || !l.length) return null
        // an update wins over a scan; of two updates, the one that works (not the one that waits for it)
        const t = l.find(x => x.mode === "update" && !x.entry?.wait) ?? l.find(x => x.mode === "update") ?? l[0]
        const p = t.entry ?? {}, st = p.step ?? null
        const short = st ? st.n + " of " + st.of + "  ·  " + st.name : ""
        const ph = String(p.phase ?? "")
        // during verify the card has its own "rechecking in m:ss": the script's countdown line would be a second clock
        const more = ph !== "" && !(p.verifyUntil > 0) && !["starting", "scanned", "running"].includes(ph) && (!st || ph.toLowerCase() !== String(st.name).toLowerCase())
        const waiting = !!p.wait
        return { runId: t.runId, mode: t.mode, title: t.title, auto: t.auto, step: st, short: short, waiting: waiting, wait: p.wait ?? null,
                 text: t.aborting ? "stopping…" : waiting ? (p.wait.text || "waiting") : short !== "" ? short + (more ? "  ·  " + ph : "") : (ph || "starting"),
                 aborting: t.aborting, canStop: !t.aborting }
    }
    // an update is working on it (any step, waiting included)
    function updating(name) { return _checkTasks[name]?.updating === true }
    // inside an update's verify: when its time is over (ms), else 0
    function recheckUntil(name) { const c = _checkTasks[name]; return c && c.updating ? (c.verifyUntil ?? 0) : 0 }
    // for ServerLogic.checkView / badges / tone: { updating, verifyUntil, verifyChecks } or null
    function checkTask(name) {
        const c = _checkTasks[name]
        if (!c) return null
        if (!c.updating && (ServerStore.info[name]?.lastCheck ?? 0) >= c.ended) return null
        return c
    }
    readonly property int activeCount: busyRuns.length
    // the finished runs that are kept (the Activity page's "Finished today"), newest first:
    // the last 12 you started and the last 4 automatic ones, until the shell restarts
    readonly property int keepFinished: 12
    readonly property int keepFinishedAuto: 4
    readonly property var finished: runs.filter(r => !r.busy)
    // the time for countdowns (ms): moves once a second, only while a server is inside its verify
    property real now: Date.now()
    readonly property bool verifying: Object.values(_checkTasks).some(c => c.updating && c.verifyUntil > 0)
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.verifying; onTriggered: root.now = Date.now() }

    // ── Starting ────────────────────────────────────────────────────────────
    readonly property string commandScript: Quickshell.shellDir + "/scripts/servers/run-command.sh"
    // the whole command line of a run
    function argvFor(mode, servers, opts) {
        // (SVS_DATA: run-command.sh finds the server locks and the policy there)
        if (mode === "command")
            return ["env", "SVS_DATA=" + ServerStore.dataDir, commandScript, opts.title || "Command", opts.script].concat(servers.map(n => {
                const s = ServerStore.get(n); return n + "|" + ServerStore.destOf(s) + "|" + s.port }))
        if (mode === "snapshots")
            return ServerStore.engine(["snapshots", "--json", "--delete", "--ids", (opts.ids ?? []).join(",")])
        return ServerStore.engine(argsFor(mode, servers, opts))
    }
    function argsFor(mode, servers, opts) {
        const a = mode === "update" ? ["update", "--auto"] : [mode]
        a.push("--json")
        if (mode !== "update") a.push("--no-notify")           // ntfy only for real updates
        // each server's health checks right after its scan, in the same run
        if (mode === "scan" && opts?.checks !== false) a.push("--checks")
        if (servers && servers.length) a.push("--servers", servers.join(","))
        if (mode === "update") {
            if (opts?.only) a.push("--only", opts.only)
            // restart containers whose image was only downloaded ("download only" servers)
            if (opts?.restartPulled) a.push("--restart-pulled")
            // of the pending containers only these: ["server:name", …]
            if (opts?.containers?.length) a.push("--containers", opts.containers.join(","))
            // Proxmox snapshots before updating (Settings → Servers, or this run's choice)
            const snap = opts?.snapshot ?? ServerStore.snapshotMode
            if (snap === "off") a.push("--no-snapshot")
            else if (snap === "drop") a.push("--drop-snapshot")
            if (snap !== "off" && (opts?.snapshotFail ?? ServerStore.snapshotFail) === "update") a.push("--snapshot-optional")
            a.push("--reboot", opts?.reboot === "auto" ? "auto" : "none")
            // questions (roll back? without a snapshot? next wave?) come here instead of the
            // svs.conf policy deciding alone; unanswered for askMinutes, the policy applies
            if (askOnFailure) a.push("--ask", "--ask-timeout", String(Math.round(askMinutes * 60)))
        }
        return a
    }

    // Starts it now, whatever else runs. Returns the run's id ("" = nothing started).
    // how: ignored (it used to choose between the queue and "alongside")
    // auto: a task this service starts itself (the scan after an update)
    function start(mode, servers, opts, how, auto) {
        if (!["scan", "check", "update", "command", "snapshots"].includes(mode)) return ""
        if (mode === "command" && !(opts?.script ?? "").trim()) return ""
        if (mode === "snapshots" && !(opts?.ids ?? []).length) return ""
        const asked = servers ?? []
        servers = asked.filter(n => ServerStore.get(n) && !ServerStore.get(n).archived)
        // asked for some servers but none is (still) here: nothing, never "all of them"
        if (asked.length > 0 && servers.length === 0) return ""
        opts = Object.assign({}, opts ?? {})
        delete opts.then                                         // (the old chaining: a scan has its checks in it now)
        if (mode === "scan") opts.checks = opts.checks !== false
        lastError = ""
        // one file per run; two starts in the same second get a number
        const stamp = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss")
        let tag = stamp, n = 1
        while (getR(tag + "-" + mode)) tag = stamp + "." + (++n)
        const file = runsDir + "/" + tag + "-" + mode + ".jsonl"
        dismissed = false
        // what it is, for a shell that finds it still running after a reload / restart
        Jobs.runInput(["sh", "-c", 'mkdir -p -- "$(dirname -- "$1")" && cat > "$1.meta"', "sh", file],
                      JSON.stringify({ mode: mode, servers: servers, opts: opts, auto: !!auto }), () => {})
        // (snapshot deletion isn't about servers: no rows)
        const id = reset(file, mode, mode === "snapshots" ? [] : servers.length ? servers : ServerStore.active.map(s => s.name), opts, auto)
        // detached: survives reloads and restarts; the pid file tells a later shell it's still running
        Jobs.run(["mkdir", "-p", runsDir], () => {
            Jobs.detached(["setsid", "bash", "-c", 'echo $$ > "$0.pid"; exec "$@" > "$0" 2> "$0.err"', file].concat(argvFor(mode, servers, opts)), null, ServerStore.dataDir)
            Jobs.later(400, () => follow(id))
        })
        if (mode === "scan") ServerStore.setPref("lastAutoScan", Date.now())
        return id
    }

    // the one Scan: looks for updates and runs the health checks, each server's right after its scan
    function scanAll(servers) {
        return start("scan", servers ?? [], { checks: true })
    }

    // (id left out = the run the window shows)
    function runOf(id) { return id ? getR(id) : run }

    function stop(id) {
        const r = runOf(id)
        if (!r || !r.busy) return
        Jobs.run(["sh", "-c", 'p=$(cat -- "$1.pid" 2>/dev/null) && kill -INT "$p"', "sh", r.file])
        _log(r.id, "warn", "Stop asked: the running servers finish, nothing new starts")
    }

    // the run's control folder ("ctl" of its start event): the script looks there for abort.<server>
    function ctlTouch(r, name) {
        if (!r || !r.ctl || !/^[A-Za-z0-9._-]+$/.test(name)) return false
        Jobs.run(["sh", "-c", ': > "$1/abort.$2"', "sh", r.ctl, name])
        return true
    }
    // One server's task. An update: it stops at its next safe point (never in the middle of a
    // package install). A scan / check / command: that server is cut off; a run with only
    // this server is killed as a whole.
    function stopTask(runId, name) {
        const r = getR(runId)
        if (!r || !r.busy || !r.per[name]) return
        if (r.mode === "snapshots") return abortRun(r.id)
        if (r.mode !== "update" && r.servers.length <= 1) return killRun(r.id)
        if (ctlTouch(r, name)) {
            _setPer(r.id, name, { aborting: true })
            _log(r.id, "warn", "Stop asked for " + name + (r.mode === "update" ? ": it stops at its next safe point" : ""), name)
        }
    }
    // the same for the task the card shows (an update first)
    function abortServer(name) {
        const t = taskOf(name), r = t ? getR(t.runId) : runWith(name)
        if (!r) return
        if (ctlTouch(r, name)) {
            _setPer(r.id, name, { aborting: true })
            _log(r.id, "warn", "Abort asked for " + name + (r.mode === "update" ? ": it stops at its next safe point" : ""), name)
        }
    }
    // the whole run. An update: every server stops at its next safe point and nothing new starts
    // (a package install that is running finishes first). Anything else is read-only: killed.
    function abortRun(id) {
        const r = runOf(id)
        if (!r || !r.busy) return
        if (r.mode === "update" || r.mode === "snapshots") {
            ctlTouch(r, "_all")
            stop(r.id)
            mark({ aborting: true }, r.id)
        } else killRun(r.id)
    }
    // now, whatever it does: its whole process group (setsid made it one)
    function killRun(id) {
        const r = runOf(id)
        if (!r || !r.busy) return
        mark({ aborted: true }, r.id)
        _log(r.id, "error", "Killed by you")
        Jobs.run(["sh", "-c", 'p=$(cat -- "$1.pid" 2>/dev/null) && kill -TERM -- "-$p"', "sh", r.file])
    }
    function mark(fields, id) { const r = runOf(id); if (r) putR(Object.assign({}, r, fields)) }

    // a question of the script (a run's asks): the chosen option's text goes into its answer file
    function answer(id, label) {
        const r = [run].concat(runs).find(x => x && (x.asks ?? []).some(a => a.id === id && !a.answered))
        const a = (r?.asks ?? []).find(x => x.id === id)
        if (!a || !a.options.includes(label)) return
        Jobs.run(["sh", "-c", 'printf "%s" "$2" > "$1.tmp" && mv -- "$1.tmp" "$1"', "sh", a.answer, label])
        mark({ asks: r.asks.map(x => x.id === id ? Object.assign({}, x, { answered: label }) : x) }, r.id)
    }
    // every open question, of whichever run (each with its runId)
    readonly property var asks: {
        const out = []
        for (const r of busyRuns) for (const a of r.asks ?? []) if (!a.answered) out.push(Object.assign({ runId: r.id }, a))
        return out
    }

    // ── Following a run ─────────────────────────────────────────────────────
    // A new run. It is the one `run` shows, unless it is a task the service started itself
    // while a run of yours is shown (the scan after an update mustn't take the update's
    // result away). Finished runs stay: your last keepFinished, the last keepFinishedAuto automatic ones.
    function reset(file, mode, servers, opts, auto) {
        const per = {}
        for (const s of servers) per[s] = Logic.blank()
        const id = file.replace(/^.*\//, "").replace(/\.jsonl$/, "")
        // (a run found again after a reload: its start is in its name)
        const m = /^(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)/.exec(id)
        const began = m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])).getTime() : Date.now()
        const started = Math.abs(Date.now() - began) < 2000 ? Date.now() : began
        const r = { id: id, busy: true, file: file, mode: mode, title: titleOf(mode, opts), servers: servers, waves: [], groups: [], planned: false, held: null,
                    per: per, lines: [], done: false, result: "",
                    exit: -1, report: "", log: "", error: "", started: started, startedMs: started, endedMs: 0, opts: opts ?? {},
                    ctl: "", asks: [], aborting: false, aborted: false, auto: !!auto }
        const shown = run
        const rest = runs.filter(x => x.id !== id), over = rest.filter(x => !x.busy)
        runs = [r].concat(rest.filter(x => x.busy)).concat(over.filter(x => !x.auto).slice(0, keepFinished)).concat(over.filter(x => x.auto).slice(0, keepFinishedAuto))
                   .sort((a, b) => b.started - a.started)
        if (!auto || !shown || shown.auto || !getR(shown.id)) curId = id
        else curId = shown.id
        return id
    }

    // true while a run is read again from its start (after a reload): no notifications for old events
    property bool replaying: false
    // one follower per run: waits for the pid file, then reads the events until the script exits
    Component {
        id: tailComp
        Process {
            id: tp
            property string file: ""
            property string rid: ""
            command: ["sh", "-c", 'for i in $(seq 50); do [ -s "$1.pid" ] && break; sleep 0.1; done\n'
                                + 'p=$(cat -- "$1.pid" 2>/dev/null) || exit 1\n'
                                + 'exec tail -n +1 -F --pid="$p" -- "$1" 2>/dev/null', "sh", file]
            stdout: SplitParser { onRead: line => root.handle(tp.rid, line) }
            onExited: { root.ended(tp.rid); tp.destroy() }
        }
    }
    function follow(id) {
        const r = getR(id)
        if (r) tailComp.createObject(root, { file: r.file, rid: id }).running = true
    }

    function log(level, text, server) { if (run) _log(run.id, level, text, server) }
    function _log(id, level, text, server) {
        const run = getR(id)
        if (!run) return
        const r = Object.assign({}, run)
        r.lines = run.lines.concat([{ level: level, text: text, server: server ?? "", time: Date.now() }]).slice(-400)
        putR(r)
    }
    function setPer(name, fields) { if (run) _setPer(run.id, name, fields) }
    // (a server's name comes out of the event file: only what a server can be called is a key)
    function nameOk(name) { return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$/.test(name) }
    function _setPer(id, name, fields) {
        const run = getR(id)
        if (!run || !nameOk(name)) return
        const r = Object.assign({}, run)
        r.per = Object.assign({}, run.per)
        const p = Object.assign(Logic.blank(), run.per[name] ?? {}, fields)
        // through (a scan's / check's / command's status comes without a result event): its
        // step that was going is done; anything else stops where it was
        if (fields.status && !run.per[name]?.status) {
            if (["ok", "healthy", "unhealthy", "up-to-date"].includes(fields.status))
                p.steps = (p.steps ?? []).map(s => s.state === "now" ? Object.assign({}, s, { state: "done" }) : s)
            else p.stoppedAt = run.per[name]?.step ?? null
            p.step = null
            p.wait = null
            p.verifyUntil = 0
            if (!p.ended) p.ended = Date.now()
        }
        r.per[name] = p
        putR(r)
    }
    // step · wait · verify · check during the verify · phase · result: ServerLogic.reduce
    function _reduce(id, e) {
        const run = getR(id)
        if (!run || !nameOk(e.server)) return
        const r = Object.assign({}, run)
        r.per = Object.assign({}, run.per)
        r.per[e.server] = Logic.reduce(run.per[e.server], e, Date.now())
        putR(r)
    }

    // One event of a run. Events this doesn't know are skipped, and a run of an older script
    // (no step / wait / verify / plan.groups) just has less to show.
    function handle(id, line) {
        let e
        try { e = JSON.parse(line) } catch (x) { return }
        const run = getR(id)
        if (!run || !e || typeof e !== "object") return
        switch (e.event) {
        case "start": {
            const r = Object.assign({}, run)
            r.log = e.log ?? ""
            r.ctl = e.ctl ?? ""
            if (Array.isArray(e.servers) && e.servers.length) {
                r.servers = e.servers.filter(nameOk)
                const per = {}
                for (const s of r.servers) per[s] = run.per[s] ?? Logic.blank()
                r.per = per
            }
            putR(r)
            break
        }
        case "plan": {
            const r = Object.assign({}, run)
            r.waves = Array.isArray(e.waves) ? e.waves : []
            r.groups = Array.isArray(e.groups) ? e.groups : r.waves.length ? [r.waves] : []
            r.planned = true
            putR(r)
            break
        }
        // a server of a group failed or was rolled back: the later groups are not started
        case "hold": {
            const because = Array.isArray(e.because) ? e.because.filter(nameOk) : []
            mark({ held: { group: Number(e.group) || 0, because: because } }, id)
            _log(id, "warn", "Group " + (Number(e.group) || "?") + " not started" + (because.length ? ": " + because.join(", ") + " failed" : ""))
            break
        }
        case "log": _log(id, e.level, e.text, e.server); break
        case "step": case "wait": case "verify": case "phase": case "result": _reduce(id, e); break
        case "scan":
            if (run.mode === "update" && e.reachable) _setPer(id, e.server, { phase: "scanned" })
            // its health checks follow in the same run: their event says how it went
            else if (run.mode === "scan" && run.opts?.checks === true && e.reachable) _setPer(id, e.server, { scanned: true })
            else _setPer(id, e.server, { phase: "", status: e.reachable ? "ok" : "unreachable", wait: null,
                                        problems: e.reachable ? [] : [e.error ?? "unreachable"] })
            break
        case "check":
            // a round of an update's verify: only the count for "rechecking", never the result
            if (e.during === "verify") { _reduce(id, e); break }
            // (an update's server ends with its result, never with a check)
            if (run.mode === "update") break
            _setPer(id, e.server, { phase: "", status: !e.reachable ? "unreachable" : (e.issues ?? []).length ? "unhealthy" : "ok", problems: e.issues ?? [], wait: null })
            break
        case "deleted": _log(id, e.ok ? "ok" : "error", (e.ok ? "deleted " : "couldn't delete ") + e.id); break
        case "snapshots": _log(id, "info", (e.snapshots ?? []).length + " update snapshots found" + ((e.unreachable ?? []).length ? ", unreachable: " + e.unreachable.join(", ") : "")); break
        case "ask": {
            // the script waits for an answer (ServerRuns.answer): show that run, and tell the
            // user if the window is closed
            const a = { id: e.id, server: e.server ?? "", question: e.question, detail: e.detail ?? "", options: e.options ?? [],
                        answer: e.answer, timeout: e.timeout ?? 0, time: Date.now(), answered: "" }
            mark({ asks: (run.asks ?? []).filter(x => x.id !== a.id).concat([a]) }, id)
            if (a.server) _setPer(id, a.server, { phase: "waiting for your answer" })
            show(id)
            if (notifyOn && !replaying) notifyDetached(["-a", "Servers", "-u", "critical", "-i", "dialog-question", "-A", "show=Answer",
                                                         (a.server || "Update") + " needs a decision", a.question], [])
            break
        }
        case "asked": mark({ asks: (run.asks ?? []).filter(x => x.id !== e.id) }, id); break
        case "aborted": _setPer(id, e.server, { phase: "", status: "aborted", problems: [], wait: null, verifyUntil: 0, step: null, ended: Date.now() }); break
        case "error": { const r = Object.assign({}, run); r.error = e.error; putR(r); _log(id, "error", e.error); break }
        case "done": {
            const r = Object.assign({}, getR(id))
            r.done = true; r.result = e.result ?? ""; r.exit = e.exit ?? -1; r.report = e.report ?? ""; r.log = e.log || r.log
            r.per = Object.assign({}, r.per)
            for (const s of r.servers) {
                const p = r.per[s]
                if (!p || p.status !== "") continue
                // an update's servers that had nothing to do never get a result: say so
                if (r.mode === "update") r.per[s] = Object.assign({}, p, { status: "up-to-date", phase: "", wait: null })
                // scanned, and its checks were left out (it is being updated by another task)
                else if (r.mode === "scan" && p.scanned) r.per[s] = Object.assign({}, p, { status: "ok", phase: "", wait: null, step: null,
                    steps: (p.steps ?? []).map(x => x.state === "now" ? Object.assign({}, x, { state: "done" }) : x) })
            }
            putR(r)
            ServerStore.reloadState()
            break
        }
        }
    }

    // the script of a run ended (or its follower did)
    function ended(id) {
        const run = getR(id)
        if (!run || !run.busy) return
        if (!run.done) {
            Jobs.run(["sh", "-c", 'tail -n 5 -- "$1.err" 2>/dev/null', "sh", run.file], (c, err) => {
                const r = Object.assign({}, getR(id) ?? run)
                r.done = true
                r.busy = false
                r.endedMs = Date.now()
                r.error = r.aborted ? "killed by you" : r.error || err.trim().split("\n").pop() || "the script ended without a result"
                putR(r)
                after(id)
            })
        } else {
            putR(Object.assign({}, run, { busy: false, endedMs: Date.now() }))
            after(id)
        }
    }

    function after(id) {
        const r = getR(id)
        if (!r) return
        const cut = r.aborted || r.aborting
        if (r.mode === "scan" && !cut) Qt.callLater(checkCritical)
        // the scan at start is through: now the summary for Settings → Notifications → at boot
        if (r.mode === "scan" && bootWaiting && !running("scan")) { bootWaiting = false; Jobs.later(1500, () => notifyBoot(false)) }
        if (r.mode === "update") {
            notifyUpdate(r)
            // every server of the run: scan again for the new state, as an automatic task (the
            // script marks them all out of date, also the skipped ones; unreachable ones get
            // their state back too). Not after a kill.
            const names = r.servers.slice()
            if (names.length && !r.aborted) Jobs.later(500, () => start("scan", names, { checks: true }, "", true))
        }
        // a scan an older version started (found again after its reload) has no checks in it,
        // and that version would have run them next: do so
        if (r.mode === "scan" && !cut && r.opts?.checks !== true && (r.opts?.then ?? []).includes("check")) {
            const same = r.servers.length >= ServerStore.active.length ? [] : r.servers.slice()
            Jobs.later(500, () => start("check", same, {}, "", true))
        }
        Jobs.run(["sh", "-c", 'rm -f -- "$1.pid" "$1.meta"; ls -1t "$2"/*.jsonl 2>/dev/null | tail -n +31 | while read -r f; do rm -f -- "$f" "$f.err" "$f.pid" "$f.meta"; done', "sh", r.file, runsDir])
        // this one fine, another still going: `run` is that one now
        if (curId === id && fine(r) && busyRuns.length) curId = busyRuns[0].id
        // everything fine and nothing running: the old panel goes away by itself after a moment
        else if (fine(r) && fine(run)) {
            const shown = curId
            Jobs.later(6000, () => { if (!anyBusy && curId === shown) dismissed = true })
        }
    }
    // how a finished run went, in words: "2 updated · 1 needs a look · 1 failed"
    function tally(r) {
        const st = r.servers.map(s => r.per[s]?.status ?? "")
        const n = keys => st.filter(x => keys.includes(x)).length
        const part = (k, one, many) => k ? [k + " " + (k === 1 ? one : (many ?? one))] : []
        if (r.mode === "check") return part(n(["ok", "healthy"]), "healthy").concat(part(n(["unhealthy"]), "not healthy")).concat(part(n(["unreachable"]), "unreachable")).join("  ·  ")
        if (r.mode !== "update") return part(n(["ok"]), "done").concat(part(n(["unhealthy"]), "not healthy")).concat(part(n(["failed"]), "failed"))
                                       .concat(part(n(["unreachable"]), "unreachable")).concat(part(n(["aborted"]), "aborted")).join("  ·  ")
        return part(n(["ok"]), "updated").concat(part(n(["up-to-date"]), "up to date")).concat(part(n(["needs-look"]), "needs a look", "need a look"))
               .concat(part(n(["rolled-back"]), "rolled back")).concat(part(n(["failed"]), "failed")).concat(part(n(["skipped"]), "skipped"))
               .concat(part(n(["unreachable"]), "unreachable")).concat(part(n(["aborted"]), "aborted")).concat(part(n(["held"]), "not started"))
               .concat(part(n(["busy"]), "busy in another run")).join("  ·  ")
    }

    // the servers of the last update that didn't go through (the panel's Retry)
    readonly property var retryable: run && !run.busy && run.mode === "update"
        ? run.servers.filter(s => ["failed", "skipped", "aborted", "unreachable"].includes(run.per[s]?.status)) : []

    // nothing in it that the user needs to look at
    function fine(r) {
        if (!r || r.error || r.aborted || r.aborting || r.result === "FAILED" || r.result === "ATTENTION") return false
        return !Object.values(r.per).some(p => ["failed", "needs-look", "unreachable", "unhealthy", "rolled-back", "aborted", "skipped", "held"].includes(p.status))
    }

    // ── Notifications ───────────────────────────────────────────────────────
    // detached, so a reload doesn't kill notify-send while it waits for a click (the
    // notification and its buttons would go with it); a click comes back over IPC:
    //   show → servers open · update → servers confirmUpdate security <servers>
    function notifyDetached(args, servers) {
        Jobs.detached(["bash", "-c", 'a=$(notify-send "${@:2}")\n'
                     + 'case "$a" in show) qs ipc call servers open ;; update) qs ipc call servers confirmUpdate security "$1" ;; esac',
                     "bash", (servers ?? []).join(",")].concat(args), null)
    }

    // security updates and "reboot needed": a critical notification (the owner's choice,
    // 2026-12-01; the app itself shows them orange / amber, not red); only what wasn't there
    // at the last scan. Routine ones (boot summary, finished updates) stay normal.
    // (The pref keeps its old name, seenCritical.)
    function checkCritical() {
        const seen = ServerStore.prefs.seenCritical ?? {}
        const now = {}, fresh = []
        for (const s of ServerStore.active) {
            const sc = ServerStore.scans[s.name]
            if (!sc || !sc.reachable) { if (seen[s.name]) now[s.name] = seen[s.name]; continue }
            const items = (sc.packages ?? []).filter(p => p.security).map(p => p.name).concat(sc.reboot ? ["(reboot)"] : [])
            now[s.name] = items
            const old = seen[s.name] ?? []
            if (items.some(i => !old.includes(i))) fresh.push({ name: s.name, sec: items.filter(i => i !== "(reboot)").length, reboot: sc.reboot })
        }
        ServerStore.setPref("seenCritical", now)
        if (!notifyOn || fresh.length === 0) return
        const body = fresh.slice(0, 6).map(f => f.name + ": " + [f.sec ? f.sec + " security" : "", f.reboot ? "reboot needed" : ""].filter(x => x).join(", ")).join("\n")
                     + (fresh.length > 6 ? "\n…" : "")
        // "Update security" never starts anything: the window opens with the confirmation
        const anySec = fresh.some(f => f.sec > 0)
        const title = anySec ? (fresh.length === 1 ? "Security updates on " + fresh[0].name : "Security updates or reboots on " + fresh.length + " servers")
                             : (fresh.length === 1 ? fresh[0].name + " needs a reboot" : fresh.length + " servers need a reboot")
        notifyDetached(["-a", "Servers", "-u", "critical", "-i", anySec ? "security-high" : "system-reboot"]
                       .concat(anySec ? ["-A", "update=Update security"] : []).concat(["-A", "show=Show", title, body]),
                       fresh.filter(f => f.sec > 0).map(f => f.name))
    }

    // "Server updates at boot" (Settings → Notifications, this device's own setting): once
    // after the shell started, what the servers have waiting — after the scan that runs at
    // start, or from the last scan when none runs. Nothing waiting: no notification
    // (always: also then, for the Settings page's "Show it now").
    readonly property bool bootNotify: ServerStore.prefs.bootNotify ?? false
    property bool bootWaiting: false
    function notifyBoot(always) {
        const rows = [], names = []
        let offline = 0, sec = 0
        for (const s of ServerStore.active) {
            const i = ServerStore.info[s.name] ?? {}
            if (i.reachable === false) { offline++; continue }
            const parts = [i.security ? i.security + " security" : "", i.normal ? i.normal + (i.normal === 1 ? " package" : " packages") : "",
                           i.containers ? i.containers + (i.containers === 1 ? " container" : " containers") : "",
                           i.restartPending ? i.restartPending + " waiting for a restart" : "", i.reboot ? "reboot needed" : ""].filter(x => x)
            if (!parts.length) continue
            rows.push(s.name + ": " + parts.join(", "))
            if (i.security) { sec += i.security; names.push(s.name) }
        }
        if (!rows.length && !offline && !always) return
        const title = rows.length ? rows.length + (rows.length === 1 ? " server has" : " servers have") + " updates waiting" : offline ? "Servers: nothing waiting" : "Servers are up to date"
        const body = rows.slice(0, 7).concat(rows.length > 7 ? ["… and " + (rows.length - 7) + " more"] : [])
                         .concat(offline ? [offline + (offline === 1 ? " server is" : " servers are") + " offline"] : []).join("  ·  ")   // (popups show a line break as a space)
        notifyDetached(["-a", "Servers", "-i", sec ? "security-high" : rows.length ? "system-software-update" : "emblem-ok-symbolic"]
                       .concat(sec ? ["-A", "update=Update security"] : []).concat(["-A", "show=Show", title, body || "Nothing to do"]), names)
    }

    function notifyUpdate(r) {
        if (!notifyOn) return
        const st = r.servers.map(s => r.per[s]?.status ?? "")
        const n = k => st.filter(x => x === k).length
        const failed = n("failed") + n("unreachable"), ok = n("ok"), rolled = n("rolled-back"), cut = n("aborted"), skipped = n("skipped"), held = n("held")
        const reboots = r.servers.filter(s => ["pending", "manual"].includes(r.per[s]?.reboot))
        const body = [ok ? ok + " updated" : "", failed ? failed + " failed" : "", rolled ? rolled + " rolled back" : "",
                      cut ? cut + " aborted" : "", skipped ? skipped + " skipped" : "", held ? held + " not started" : "",
                      reboots.length ? "reboot by hand: " + reboots.join(", ") : "", r.error].filter(x => x).join("\n")
        notifyDetached(["-a", "Servers", "-i", failed || r.error ? "dialog-warning" : "system-software-update",
                        "-A", "show=Show", (r.opts?.only === "security" ? "Security updates " : "Updates ") + (failed || r.error ? "finished with problems" : "done"),
                        body || "Nothing to do"], [])
    }

    // ── Automatic scans ─────────────────────────────────────────────────────
    function autoTick() {
        if (!autoScan || anyBusy || !ServerStore.exists || ServerStore.active.length === 0) return
        const last = Math.max(ServerStore.lastScan, Number(ServerStore.prefs.lastAutoScan) || 0)
        if (Date.now() - last >= scanHours * 3600000) scanAll()
    }
    // at shell start: unless the last scan is under 30 min old (reloads don't rescan)
    Timer {
        interval: 60000
        running: true
        onTriggered: {
            const last = Math.max(ServerStore.lastScan, Number(ServerStore.prefs.lastAutoScan) || 0)
            if (root.autoScan && !root.anyBusy && ServerStore.exists && Date.now() - last > 30 * 60000) root.scanAll()
            // once per start of the shell (login), not after a reload
            if (!keep.booted) {
                keep.booted = true
                if (root.bootNotify && ServerStore.exists) {
                    if (root.running("scan")) root.bootWaiting = true      // tell when it knows the current state
                    else root.notifyBoot(false)
                }
            }
        }
    }
    Timer { interval: 5 * 60000; repeat: true; running: true; onTriggered: root.autoTick() }

    // ── A server's output, live ─────────────────────────────────────────────
    // openLog(path) follows a server's output file of a run (per[name].log) with tail -F and
    // keeps its last 400 lines in logLines[path]; closeLog(path) when the view goes (counted:
    // the follower ends with its last user). Only files in the data folder's logs/.
    property var logLines: ({})
    readonly property int logCap: 400
    readonly property int logFollowers: 16
    property var _logs: ({})            // path → { users, lines, dirty, proc } (changed in place: not for bindings)
    function logAllowed(path) {
        return typeof path === "string" && path.startsWith(ServerStore.dataDir + "/logs/") && !/(^|\/)\.\.(\/|$)/.test(path)
               && !/[\x00-\x1f]/.test(path) && path.length < 1024
    }
    Component {
        id: logComp
        Process {
            id: lp
            property string path: ""
            command: ["sh", "-c", 'exec tail -n "$2" -F -- "$1" 2>/dev/null', "sh", path, String(root.logCap)]
            stdout: SplitParser { onRead: line => root._logLine(lp.path, line) }
        }
    }
    // true: it is followed now (refused: not a log of the data folder, or too many at once)
    function openLog(path) {
        path = String(path ?? "")
        if (!logAllowed(path)) return false
        const l = _logs[path]
        if (l) { l.users++; return true }
        if (Object.keys(_logs).length >= logFollowers) return false
        const proc = logComp.createObject(root, { path: path })
        _logs[path] = { users: 1, lines: [], dirty: true, proc: proc }
        proc.running = true
        logFlush.start()
        return true
    }
    function closeLog(path) {
        path = String(path ?? "")
        const l = _logs[path]
        if (!l || --l.users > 0) return
        delete _logs[path]
        l.proc.running = false
        l.proc.destroy()
        const m = Object.assign({}, logLines)
        delete m[path]
        logLines = m
    }
    function _logLine(path, line) {
        const l = _logs[path]
        if (!l) return
        l.lines.push(String(line).replace(/\x1b\[[0-9;]*[A-Za-z]/g, "").replace(/\r/g, ""))
        if (l.lines.length > 2 * logCap) l.lines = l.lines.slice(-logCap)
        l.dirty = true
        logFlush.start()
    }
    // (lines come in bursts: hand them on a few times a second, not one by one)
    Timer {
        id: logFlush
        interval: 150
        onTriggered: {
            const m = Object.assign({}, root.logLines)
            let any = false
            for (const path of Object.keys(root._logs)) {
                const l = root._logs[path]
                if (!l.dirty) continue
                l.dirty = false
                m[path] = l.lines.slice(-root.logCap)
                any = true
            }
            if (any) root.logLines = m
        }
    }

    // runs still going from before a reload / restart: follow them again (what each is: its
    // .meta). A queue an older version kept across the reload is dropped.
    Component.onCompleted: {
        if (keep.queue !== "[]") keep.queue = "[]"
        Jobs.run(["sh", "-c", 'for f in $(ls -1tr "$1"/*.jsonl.pid 2>/dev/null); do p=$(cat -- "$f"); kill -0 "$p" 2>/dev/null || continue\n'
                            + '  printf "%s\\t%s\\n" "${f%.pid}" "$(tr -d "\\n" < "${f%.pid}.meta" 2>/dev/null)"; done', "sh", runsDir], (code, out) => {
            const found = out.split("\n").filter(l => l.trim() !== "")
            if (!found.length) return
            replaying = true
            Jobs.later(3000, () => replaying = false)
            for (const l of found) {                       // oldest first, so the newest ends up shown
                const file = l.split("\t")[0]
                if (getR(file.replace(/^.*\//, "").replace(/\.jsonl$/, ""))) continue
                let meta = {}
                try { meta = JSON.parse(l.slice(file.length + 1)) ?? {} } catch (e) {}
                const m = /-(scan|check|update|command|snapshots)\.jsonl$/.exec(file)
                follow(reset(file, meta.mode ?? (m ? m[1] : "scan"), meta.servers?.length ? meta.servers : ServerStore.active.map(s => s.name), meta.opts ?? {}, meta.auto === true))
            }
        })
    }

    IpcHandler {
        target: "serverRuns"
        function scan(): void { root.scanAll() }
        function status(): string {
            if (!root.run) return "idle"
            return (root.busy ? "running " : "last ") + root.run.mode + ": " + root.run.servers.map(s => s + "=" + (root.run.per[s]?.status || root.run.per[s]?.phase || "…")).join(" ")
                   + (root.run.error ? " · " + root.run.error : "")
                   + (root.busyRuns.length > (root.busy ? 1 : 0) ? "  (+" + (root.busyRuns.length - (root.busy ? 1 : 0)) + " more running: serverRuns list)" : "")
        }
        // every run it knows: "id<TAB>running|done<TAB>mode<TAB>server=state …", the shown one first
        function list(): string {
            return root.runs.map(r => r.id + "\t" + (r.busy ? "running" : "done " + (r.result || r.error || "")) + "\t" + r.mode + "\t"
                                      + r.servers.map(s => s + "=" + (r.per[s]?.status || r.per[s]?.phase || "…")).join(" ")).join("\n")
        }
        // test hooks that only work inside the test rig (RIG_DIR set, fake servers): an update
        // without the confirmation (how: ignored), a scan and a command of the given servers.
        // They answer with the run's id.
        function rigUpdate(servers: string, how: string): string {
            if (!Quickshell.env("RIG_DIR")) return "only inside the test rig"
            return "started " + root.start("update", servers.split(",").filter(x => x !== ""), { reboot: "none", snapshot: "off" })
        }
        function rigScan(servers: string): string {
            if (!Quickshell.env("RIG_DIR")) return "only inside the test rig"
            return "started " + root.scanAll(servers.split(",").filter(x => x !== ""))
        }
        function rigCommand(title: string, script: string, servers: string): string {
            if (!Quickshell.env("RIG_DIR")) return "only inside the test rig"
            return "started " + root.start("command", servers.split(",").filter(x => x !== ""), { title: title, script: script })
        }
        function stop(): void { root.stop() }
        function abort(): void { root.abortRun() }
        // a shell snippet on servers (comma separated names), like the app's "Run command"
        function command(title: string, script: string, servers: string): void {
            root.start("command", servers.split(",").filter(x => x !== ""), { title: title, script: script })
        }
        // the open questions ("id<TAB>question<TAB>option | option"), and answering one with an option's text
        function asks(): string { return root.asks.map(a => a.id + "\t" + a.question + "\t" + a.options.join(" | ")).join("\n") }
        function answer(id: string, label: string): void { root.answer(id, label) }
        function abortServer(name: string): void { root.abortServer(name) }
        // (there is no queue any more: always empty)
        function queue(): string { return "" }
        // the "server updates at boot" summary, now (also when nothing is waiting)
        function bootSummary(): void { root.notifyBoot(true) }
        // notify again about every security update / reboot right now (forgets what was already seen)
        function remind(): void { ServerStore.setPref("seenCritical", {}); root.checkCritical() }
    }
}
