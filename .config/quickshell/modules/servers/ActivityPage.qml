import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services

// The Activity page of the Servers app: everything that runs right now, one lane per
// task (TaskLane: its servers by group and wave, each with its steps, its live line and
// its output in place), the questions a task asks, and what finished (FinishedRow).
// It reads ServerRuns; the window does what needs a dialog.
//
//   ActivityPage {
//       onAbortRequested: id => …          // the window confirms an update's stop
//       onRetryRequested: names => …       // the update confirmation again
//       onUpdateRequested: names => …      // "Update group 2 now" of a held update
//       onLogRequested: (title, path) => …; onContainerLogRequested: (name, container) => …
//       onDetailsRequested: name => …; onHistoryRequested: …
//   }
Item {
    id: root

    signal abortRequested(string runId)
    signal retryRequested(var names)
    signal logRequested(string title, string path)
    signal containerLogRequested(string name, string container)
    signal detailsRequested(string name)
    signal historyRequested()
    signal updateRequested(var names)

    // one clock for every elapsed time and countdown on the page
    property real now: Date.now()
    Timer { interval: 1000; repeat: true; running: root.visible && (lanes.count > 0 || root.asks.length > 0); triggeredOnStart: true; onTriggered: root.now = Date.now() }

    // the lanes: ids in the order the tasks started. A lane folds away by itself when
    // its task is over and is taken out then.
    ListModel { id: lanes }
    readonly property string busyKey: ServerRuns.busyRuns.map(r => r.id).join("\n")
    onBusyKeyChanged: sync()
    Component.onCompleted: sync()
    function sync() {
        const have = []
        for (let i = 0; i < lanes.count; i++) have.push(lanes.get(i).rid)
        const add = ServerRuns.busyRuns.filter(r => !have.includes(r.id)).sort((a, b) => (a.startedMs ?? a.started ?? 0) - (b.startedMs ?? b.started ?? 0))
        for (const r of add) lanes.append({ rid: r.id })
    }
    function drop(id) { for (let i = 0; i < lanes.count; i++) if (lanes.get(i).rid === id) { lanes.remove(i); return } }

    // open questions of every running task, oldest first (kept by id, so a card stays
    // while events come in)
    property var asks: []
    readonly property string askKey: ServerRuns.busyRuns.map(r => (r.asks ?? []).filter(a => !a.answered).map(a => r.id + "/" + a.id).join("\n")).join("\n")
    onAskKeyChanged: asks = ServerRuns.busyRuns.reduce((all, r) => all.concat((r.asks ?? []).filter(a => !a.answered).map(a => ({ runId: r.id, id: a.id }))), [])
    function askOf(runId, id) { return (ServerRuns.runs.find(r => r.id === runId)?.asks ?? []).find(a => a.id === id) ?? ({}) }
    function taskName(runId, ask) {
        const r = ServerRuns.runs.find(x => x.id === runId)
        return r ? ((r.title ?? "") !== "" ? r.title : ServerRuns.describeRun(r)) + (ask.server ? "  ·  " + ask.server : "") : ""
    }

    // finished tasks, newest first (by id as well)
    property var finishedIds: []
    readonly property string finishedKey: (ServerRuns.finished ?? []).map(r => r.id).join("\n")
    onFinishedKeyChanged: finishedIds = (ServerRuns.finished ?? []).map(r => r.id)
    readonly property bool allToday: (ServerRuns.finished ?? []).every(r => new Date(r.startedMs ?? r.started ?? 0).toDateString() === new Date(root.now).toDateString())
    property var opened: ({})               // rows opened / closed by hand: { id: bool }

    readonly property bool empty: lanes.count === 0 && finishedIds.length === 0

    EmptyState {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Tokens.space.s24, Tokens.size.row * 10)
        visible: opacity > 0
        opacity: root.empty ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
        icon: "\u{F09AA}"
        text: "Nothing is running"
        hint: "A scan, an update or a command shows up here the moment it starts, with every server's steps and output. What finished stays below it."
        actionText: "Past updates"
        onAction: root.historyRequested()
    }

    Flickable {
        id: flick
        anchors.fill: parent
        visible: !root.empty
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: SlimScrollBar {}
        SmoothWheel { flick: flick }

        ColumnLayout {
            id: col
            width: flick.width - Tokens.space.s14       // room for the scroll bar
            spacing: 0

            // questions first: they run on a clock
            Repeater {
                model: root.asks
                AskCard {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.bottomMargin: Tokens.space.s12
                    ask: root.askOf(modelData.runId, modelData.id)
                    task: root.taskName(modelData.runId, ask)
                    now: root.now
                }
            }

            // how to read a server's steps
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.space.s6
                Layout.bottomMargin: Tokens.space.s10
                visible: lanes.count > 0
                spacing: Tokens.space.s10
                Text { text: lanes.count === 1 ? "1 task running" : lanes.count + " tasks running"
                       color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; font.features: Tokens.font.tnum }
                StepStrip { steps: [{ name: "", state: "done" }, { name: "", state: "skip" }, { name: "Step", state: "now" }, { name: "", state: "later" }] }
                Text {
                    Layout.fillWidth: true
                    text: "green = done  ·  ring = left out  ·  the pill = the step it is on  ·  grey = still to come"
                    color: Colors.textMuted; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; elide: Text.ElideRight
                }
            }

            Repeater {
                model: lanes
                TaskLane {
                    // (role "rid": a delegate property named runId would hide the lane's own)
                    required property string rid
                    runId: rid
                    Layout.fillWidth: true
                    now: root.now
                    onAbortRequested: id => root.abortRequested(id)
                    onUpdateRequested: names => root.updateRequested(names)
                    onDetailsRequested: n => root.detailsRequested(n)
                    onLogRequested: (t, f) => root.logRequested(t, f)
                    onGone: id => root.drop(id)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.space.s6
                Layout.topMargin: lanes.count > 0 ? Tokens.space.s4 : 0
                visible: root.finishedIds.length > 0 || lanes.count > 0
                spacing: Tokens.space.s8
                Text {
                    text: root.finishedIds.length === 0 ? "Nothing finished yet" : root.allToday ? "Finished today" : "Finished"
                    color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily
                }
                Text {
                    visible: lanes.count === 0
                    text: "Nothing is running right now"
                    color: Colors.textMuted; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily
                }
                Rectangle { Layout.fillWidth: true; implicitHeight: Tokens.border.thin; color: Colors.divider }
                ActionButton {
                    implicitHeight: Tokens.size.controlSmall; variant: "ghost"
                    icon: "\u{F02DA}"; text: "Past updates"
                    tooltip: "Every update so far, with its report"
                    onClicked: root.historyRequested()
                }
            }
            Card {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.space.s8
                Layout.bottomMargin: Tokens.space.s8
                visible: root.finishedIds.length > 0
                implicitHeight: fin.implicitHeight + 2 * Tokens.space.s10
                Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
                ColumnLayout {
                    id: fin
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    anchors.margins: Tokens.space.s10
                    anchors.leftMargin: Tokens.space.s12
                    spacing: Tokens.space.s4
                    Repeater {
                        model: root.finishedIds
                        FinishedRow {
                            required property string modelData
                            Layout.fillWidth: true
                            runId: modelData
                            open: root.opened[modelData]
                            onToggled: on => { const o = Object.assign({}, root.opened); o[modelData] = on; root.opened = o }
                            onRetryRequested: names => root.retryRequested(names)
                            onUpdateRequested: names => root.updateRequested(names)
                            onLogRequested: (t, f) => root.logRequested(t, f)
                            onContainerLogRequested: (n, c) => root.containerLogRequested(n, c)
                            onDetailsRequested: n => root.detailsRequested(n)
                        }
                    }
                }
            }
        }
    }
}
