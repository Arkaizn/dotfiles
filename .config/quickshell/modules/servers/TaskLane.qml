import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "../../services/lib/ServerLogic.js" as ServerLogic

// One running task on the Activity page: what it is, how far it is, and its servers in
// the order they are worked on (by group and wave for an update), each with its steps
// and its live line. "Finish these, start no more" and Stop act on the whole task.
//
//   TaskLane { runId: r.id; now: page.now; onAbortRequested: id => … }
// It looks its run up by id (ServerRuns.runs is replaced on every event), comes in when
// it is created and folds away when its task is over; `gone()` then tells the page.
Item {
    id: root

    property string runId: ""
    property real now: Date.now()
    signal abortRequested(string runId)
    signal updateRequested(var names)
    signal detailsRequested(string name)
    signal logRequested(string title, string path)
    signal gone(string runId)

    // the last state stays on screen while it folds away
    property var run: null
    readonly property var liveRun: ServerRuns.runs.find(r => r.id === runId) ?? null
    onLiveRunChanged: if (liveRun) run = liveRun
    readonly property bool busy: liveRun?.busy ?? false
    readonly property string mode: run?.mode ?? ""
    readonly property var servers: run?.servers ?? []
    readonly property int total: servers.length
    readonly property int done: servers.filter(s => (run.per?.[s]?.status ?? "") !== "").length
    readonly property var asks: (run?.asks ?? []).filter(a => !a.answered)
    readonly property bool aborting: run?.aborting ?? false
    readonly property color tone: asks.length ? Colors.orange : Colors.accent

    readonly property var glyphs: ({ update: "\u{F06B0}", scan: "\u{F0453}", check: "\u{F04D9}", command: "\u{F018D}", snapshots: "\u{F0193}" })
    readonly property string title: (run?.title ?? "") !== "" ? run.title
        : ({ update: "Update", scan: "Scan", check: "Health checks", command: run?.opts?.title || "Command", snapshots: "Delete snapshots" })[mode] ?? mode
    readonly property string who: mode === "snapshots" ? (run?.opts?.ids ?? []).length + " snapshots"
        : total === 1 ? servers[0] : total >= ServerStore.active.length && total > 1 ? "all servers" : total + " servers"
    readonly property string only: mode !== "update" ? "" : ({ security: "security only", os: "packages only", containers: "containers only" })[run?.opts?.only ?? ""] ?? ""
    function clock(ms) { const s = Math.max(0, Math.round(ms / 1000)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    readonly property real startedMs: run?.startedMs ?? run?.started ?? 0

    readonly property var fallbackSteps: ServerLogic.steps(mode, !!run?.opts?.checks).map(s => ({ key: s.key, name: s.name, state: "later" }))
    property bool showLines: false          // the task's own log, in place

    // the rows: group / wave headings, the held note, the servers. Rebuilt only when the
    // plan changes, so a row keeps its open output while events come in.
    property var rows: []
    readonly property string planKey: JSON.stringify([servers, run?.groups ?? [], run?.waves ?? [], run?.held ?? null])
    onPlanKeyChanged: rows = plan()
    function plan() {
        if (!run) return []
        const out = [], listed = []
        // the engine sends one entry per configured group, an empty one ([]) when this run has none of
        // its servers: those are left out, the others keep their configured number (nums)
        const all = ((run.groups ?? []).length ? run.groups : (run.waves ?? []).length ? [run.waves] : [])
                        .map((g, i) => ({ g: (g ?? []).filter(w => Array.isArray(w) && w.length), n: i + 1 }))
                        .filter(x => x.g.length)
        const groups = all.map(x => x.g), nums = all.map(x => x.n)
        const held = run.held?.group ?? 0
        const waves = groups.reduce((a, g) => a + g.length, 0)
        const flat = g => g.reduce((a, w) => a.concat(w), [])
        const one = a => a.length === 1 ? a[0] : ""
        if (mode === "update" && (groups.length > 1 || waves > 1)) {
            let wn = 0
            groups.forEach((g, gi) => {
                const many = groups.length > 1
                const serial = g.length > 1 && g.every(w => w.length === 1)
                const before = gi > 0 ? "group " + nums[gi - 1] : ""
                if (many) {
                    if (held > 0 && nums[gi] === held) out.push({ kind: "held" })
                    out.push({ kind: "head", title: "Group " + nums[gi], how: g.length > 1 ? (serial ? "one after another" : g.length + " waves") : flat(g).length > 1 ? "together" : "",
                               names: flat(g), before: before, held: held > 0 && nums[gi] >= held })
                }
                g.forEach((w, wi) => {
                    wn++
                    const prev = wi > 0 ? g[wi - 1] : gi > 0 ? flat(groups[gi - 1]) : []
                    const wait = wi > 0 ? (one(prev) || (many ? "the wave before it" : "wave " + (wn - 1))) : before
                    if (!many || (g.length > 1 && !serial))
                        out.push({ kind: "head", sub: many, title: "Wave " + (many ? wi + 1 : wn), how: w.length > 1 ? "together" : "", names: w, before: wait, held: false })
                    for (const s of w) { listed.push(s); out.push({ kind: "server", name: s, hint: wait ? "waits for " + wait : "" }) }
                })
            })
        }
        for (const s of servers) if (!listed.includes(s)) out.push({ kind: "server", name: s, hint: "" })
        return out
    }
    // how a group / wave stands, from its servers
    function standing(row) {
        const per = n => run?.per?.[n] ?? {}
        const st = row.names.map(n => per(n).status ?? "")
        if (st.length && st.every(x => x === "held")) return "not started"
        if (st.length && st.every(x => x !== "")) return "done"
        if (row.names.some(n => (per(n).status ?? "") === "" && (per(n).step?.n ?? 0) > 1 && per(n).wait?.reason !== "wave")) return "running"
        if (st.some(x => x !== "")) return "running"
        return row.before ? "waits for " + row.before : busy ? "starting" : ""
    }

    // comes in, folds away
    property real reveal: 0
    property bool leaving: false
    Component.onCompleted: { if (liveRun) run = liveRun; rows = plan(); reveal = 1 }
    onBusyChanged: if (!busy && !leaving) { leaving = true; reveal = 0 }
    Behavior on reveal {
        NumberAnimation {
            duration: root.leaving ? Anim.medium : Anim.slow
            easing.type: root.leaving ? Anim.exit : Anim.emphasized
            onRunningChanged: if (!running && root.leaving) root.gone(root.runId)
        }
    }
    implicitHeight: Math.round((card.implicitHeight + Tokens.space.s12) * reveal)
    opacity: reveal
    clip: reveal < 1

    Card {
        id: card
        width: parent.width
        implicitHeight: col.implicitHeight + 2 * Tokens.space.s12
        border.color: root.asks.length ? Colors.alpha(Colors.orange, 0.45) : Colors.lineSubtle
        Behavior on border.color { ColorAnimation { duration: Anim.medium } }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Tokens.space.s12
            spacing: Tokens.space.s6

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s8
                Spinner { running: root.busy; size: Tokens.font.label }
                Text { text: root.glyphs[root.mode] ?? "\u{F09AA}"; color: root.tone; font.pixelSize: Tokens.font.label; font.family: Properties.fontFamily }
                Text {
                    Layout.maximumWidth: Math.max(Tokens.size.row * 2, col.width * 0.4)
                    text: root.title + "  ·  " + root.who
                    color: Colors.ink; font.pixelSize: Tokens.font.body; font.bold: true; font.family: Properties.fontFamily; elide: Text.ElideRight
                }
                ServerBadge {
                    visible: on
                    text: root.run?.auto ? "automatic" : ""
                    tone: Colors.textMuted; small: true
                    tip: "Started by the app itself (the scan after an update, the regular scan). It holds nothing up"
                }
                Text {
                    Layout.fillWidth: true
                    text: (root.aborting ? "stopping  ·  " : "") + (root.only ? root.only + "  ·  " : "")
                          + (root.total ? root.done + " of " + root.total + " done  ·  " : "")
                          + "started " + Format.hm(root.startedMs) + "  ·  " + root.clock(root.now - root.startedMs)
                    color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
                    elide: Text.ElideRight
                }
                ActionButton {
                    visible: root.mode === "update"
                    implicitHeight: Tokens.size.controlSmall
                    icon: "\u{F04DB}"; text: col.width < Tokens.size.row * 24 ? "" : "Finish these, start no more"
                    tooltip: "Finish these, start no more: the servers being updated right now finish normally, the waiting ones are not started"
                    interactive: root.busy && !root.aborting
                    onClicked: ServerRuns.stop(root.runId)
                }
                ActionButton {
                    implicitHeight: Tokens.size.controlSmall
                    icon: "\u{F073A}"; text: root.aborting ? "Kill now…" : "Stop"
                    variant: "danger"
                    interactive: root.busy
                    tooltip: root.aborting ? "It is stopping at the next safe point; this cuts it off right now (asks first)"
                           : root.mode === "update" ? "Stop every server at its next safe point (asks first)" : "Stop this task now"
                    onClicked: root.abortRequested(root.runId)
                }
                IconButton {
                    implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
                    icon: "\u{F09AA}"
                    active: root.showLines || root.total === 0
                    visible: root.total > 0
                    tooltip: (root.showLines ? "Hide" : "Show") + " the task's own log"
                    onClicked: root.showLines = !root.showLines
                }
            }

            // progress: eases to each new value
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Tokens.space.s4
                radius: Tokens.radius.xs
                color: Colors.fade(0.08)
                Rectangle {
                    width: parent.width * (root.total ? Math.max(0.03, root.done / root.total) : 0.03)
                    height: parent.height
                    radius: Tokens.radius.xs
                    color: root.tone
                    Behavior on width { NumberAnimation { duration: Anim.slow; easing.type: Anim.standard } }
                    Behavior on color { ColorAnimation { duration: Anim.medium } }
                }
            }

            // the task's own log (always open for a task without servers)
            Item {
                Layout.fillWidth: true
                readonly property bool open: root.showLines || root.total === 0
                visible: implicitHeight > 0.5
                implicitHeight: open ? lines.implicitHeight : 0
                opacity: open ? 1 : 0
                clip: true
                Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
                Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                LogWell {
                    id: lines
                    width: parent.width
                    lines: parent.open ? (root.run?.lines ?? []) : []
                    emptyText: "The task has logged nothing yet"
                    ActionButton {
                        visible: (root.run?.log ?? "") !== ""
                        implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F09AA}"; text: "Whole log"
                        tooltip: "The whole log of this task, in the text editor"
                        onClicked: Qt.openUrlExternally("file://" + root.run.log)
                    }
                }
            }

            Repeater {
                model: root.rows
                Loader {
                    id: slot
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.topMargin: modelData.kind === "head" && !modelData.sub ? Tokens.space.s4 : 0
                    sourceComponent: modelData.kind === "server" ? serverRow : modelData.kind === "held" ? heldRow : headRow
                    Component {
                        id: headRow
                        RowLayout {
                            readonly property string standing: root.standing(slot.modelData)
                            spacing: Tokens.space.s8
                            Text {
                                text: slot.modelData.title
                                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.bold: true; font.family: Properties.fontFamily
                            }
                            Text {
                                text: [slot.modelData.how, parent.standing].filter(x => x !== "").join("  ·  ")
                                color: parent.standing === "running" ? Colors.accent : Colors.textMuted
                                font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily
                                Behavior on color { ColorAnimation { duration: Anim.normal } }
                            }
                            Rectangle { Layout.fillWidth: true; implicitHeight: Tokens.border.thin; color: Colors.divider }
                        }
                    }
                    Component {
                        id: heldRow
                        HeldNote { run: root.run; onUpdateRequested: names => root.updateRequested(names) }
                    }
                    Component {
                        id: serverRow
                        TaskServerRow {
                            run: root.run
                            name: slot.modelData.name
                            hint: slot.modelData.hint
                            now: root.now
                            narrow: col.width < Tokens.size.row * 15
                            fallbackSteps: root.fallbackSteps
                            stripWidth: strip.fullWidth
                            onDetailsRequested: n => root.detailsRequested(n)
                            onLogRequested: (t, f) => root.logRequested(t, f)
                        }
                    }
                }
            }
        }
    }
    // measures the steps column once for the whole lane
    StepStrip { id: strip; visible: false; steps: root.fallbackSteps }
}
