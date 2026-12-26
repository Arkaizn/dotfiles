import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// One server of a running task on the Activity page: where it is (StepStrip), what it
// does right now or what it waits for, and its output in place (the engine's per-server
// file, followed through ServerRuns.openLog while it is open).
//
//   TaskServerRow { run: r; name: "r-arch1"; stripWidth: w; now: page.now }
ColumnLayout {
    id: root

    property var run: null
    property string name: ""
    property real stripWidth: 0             // the lane's column for the steps (the same in every row)
    property var fallbackSteps: []          // the task's steps, all "later", until the server reports its own
    property string hint: ""                // what it waits for when the engine has not said so ("waits for group 1")
    property bool narrow: false             // the live line goes under the name
    property real now: Date.now()
    property bool expanded: false
    signal detailsRequested(string name)
    signal logRequested(string title, string path)

    readonly property var p: run?.per?.[name] ?? ({})
    readonly property string mode: run?.mode ?? ""
    readonly property bool busy: run?.busy ?? false
    readonly property string st: p.status ?? ""
    readonly property bool good: ["ok", "up-to-date", "healthy"].includes(st)
    readonly property color tone: st === "" || st === "held" ? Colors.textMuted : good ? Colors.green
        : ["rolled-back", "skipped", "pending", "aborted", "needs-look", "busy"].includes(st) ? Colors.orange : Colors.red
    readonly property var steps: (p.steps ?? []).length ? p.steps : fallbackSteps
    readonly property bool verifying: st === "" && (p.verifyUntil ?? 0) > 0
    // not past the update's own look yet: it has no worker of its own
    readonly property bool early: mode === "update" && (!p.step || p.step.key === "look") && ["", "scanned"].includes(p.phase ?? "")
                                  && (!p.step || (p.steps ?? [])[0]?.state !== "now")
    readonly property bool waiting: st === "" && busy && (!!p.wait || early)
    readonly property bool working: st === "" && busy && !waiting

    function clock(ms) { const s = Math.max(0, Math.round(ms / 1000)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    readonly property string line: {
        if (st !== "") return st.replace("needs-look", "needs a look").replace("rolled-back", "rolled back").replace("up-to-date", "up to date").replace("held", "not started")
                              + ((p.summary ?? "") !== "" ? ": " + p.summary : (p.problems ?? []).length ? ": " + p.problems[0] : "")
                              + (p.reboot === "pending" || p.reboot === "manual" ? "  ·  reboot by hand" : "")
        const pre = p.aborting ? "stopping  ·  " : ""
        if (p.wait) return pre + (p.wait.text || "waits")
        if (verifying) {
            const c = p.verifyChecks
            return pre + "rechecking in " + clock(p.verifyUntil - now)
                   + (c ? "  ·  " + c.ok + " of " + c.total + (c.total === 1 ? " check" : " checks") + " ok"
                          + ((c.failed ?? []).length ? ", waiting for " + c.failed.join(", ") : "") : "")
        }
        if (!busy) return ""
        if (early) return pre + (hint || "waits for its turn")
        return pre + ((p.phase ?? "") || (p.step?.name ?? "") || (mode === "update" ? "waiting" : "running"))
    }

    // its output file: followed only while the well is open
    readonly property string wantLog: expanded ? (p.log ?? "") : ""
    property string openLog: ""
    onWantLogChanged: {
        if (wantLog === openLog) return
        if (openLog !== "") ServerRuns.closeLog(openLog)
        openLog = wantLog
        if (openLog !== "") ServerRuns.openLog(openLog)
    }
    Component.onDestruction: if (openLog !== "") ServerRuns.closeLog(openLog)

    spacing: Tokens.space.s4

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.space.s8
        Item {
            implicitWidth: Tokens.space.s16; implicitHeight: Tokens.space.s16
            Spinner { anchors.centerIn: parent; visible: root.working; running: visible; size: Tokens.font.small }
            Text {
                id: mark
                anchors.centerIn: parent
                visible: !root.working
                text: root.st === "" ? (root.waiting ? "\u{F051F}" : "·") : root.good ? "\u{F012C}" : root.st === "aborted" ? "\u{F073A}"
                    : root.st === "needs-look" ? "\u{F0026}" : root.st === "held" ? "\u{F03E4}" : root.st === "busy" ? "\u{F051F}"
                    : ["rolled-back", "skipped", "pending"].includes(root.st) ? "\u{F0709}" : "\u{F0156}"
                color: root.tone
                font.pixelSize: Tokens.font.small
                font.family: Properties.fontFamily
                // pops in with the result
                onTextChanged: if (root.st !== "") pop.restart()
                SequentialAnimation {
                    id: pop
                    NumberAnimation { target: mark; property: "scale"; from: 0.4; to: 1.25; duration: Anim.fast; easing.type: Anim.standard }
                    NumberAnimation { target: mark; property: "scale"; to: 1; duration: Anim.normal; easing.type: Anim.pop }
                }
            }
        }
        Pressable {
            id: pressFace
            Layout.preferredWidth: root.narrow ? -1 : Tokens.size.row * 3
            Layout.fillWidth: root.narrow
            implicitHeight: Tokens.size.controlSmall
            tooltip: "Details of " + root.name
            onClicked: root.detailsRequested(root.name)
            transform: PressSquash { item: pressFace; pressed: pressFace.pressed }
            scale: pressed ? Anim.pressScale : 1
            Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: root.name
                textFormat: Text.PlainText
                color: parent.hovered ? Colors.accent : root.waiting || root.st === "held" ? Colors.textSecondary : Colors.ink
                font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; elide: Text.ElideRight
                Behavior on color { ColorAnimation { duration: Anim.fast } }
            }
        }
        StepStrip {
            visible: root.stripWidth > 0
            Layout.preferredWidth: root.stripWidth
            steps: root.steps
            quiet: root.waiting || !root.busy
        }
        Text {
            id: live
            visible: !root.narrow
            Layout.fillWidth: true
            text: root.line
            textFormat: Text.PlainText
            color: root.st !== "" ? (root.good ? Colors.textSecondary : root.tone) : root.waiting || root.verifying ? Colors.textMuted : Colors.textSecondary
            font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
            elide: Text.ElideRight
            HoverHandler { id: liveHover }
            HoverTip { text: root.line; shown: liveHover.hovered && live.truncated }
        }
        Text {
            visible: root.st !== "" && (root.p.seconds ?? 0) > 0
            text: root.clock((root.p.seconds ?? 0) * 1000)
            color: Colors.textMuted
            font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
        }
        IconButton {
            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
            icon: root.expanded ? "\u{F0143}" : "\u{F0140}"
            active: root.expanded
            tooltip: (root.expanded ? "Hide" : "Show") + " what " + root.name + " prints"
            onClicked: root.expanded = !root.expanded
        }
        IconButton {
            // only this server: a stuck verification, a scan that hangs
            opacity: root.busy && root.st === "" && !(root.p.aborting ?? false) && root.mode !== "snapshots"
                     && (root.mode !== "update" || !!root.p.step || !!root.p.wait || (root.p.phase ?? "") !== "") ? 1 : 0
            interactive: opacity > 0
            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
            icon: "\u{F073A}"
            tooltip: root.mode === "update" ? "Stop " + root.name + ": it stops at its next safe point (a wait ends right away; a running install finishes first)"
                                            : "Stop " + root.name
            onClicked: ServerRuns.stopTask(root.run.id, root.name)
            Behavior on opacity { NumberAnimation { duration: Anim.fast } }
        }
    }
    Text {
        visible: root.narrow && text !== ""
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s16 + Tokens.space.s8
        text: root.line
        textFormat: Text.PlainText
        color: live.color
        font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
    // what it prints, in place
    Item {
        id: out
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s16 + Tokens.space.s8
        visible: implicitHeight > 0.5
        implicitHeight: root.expanded ? well.implicitHeight : 0
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
        opacity: root.expanded ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
        LogWell {
            id: well
            width: parent.width
            lines: root.openLog !== "" ? (ServerRuns.logLines[root.openLog] ?? []) : []
            emptyText: (root.p.log ?? "") === "" ? (root.waiting ? root.name + " has not started: nothing printed yet" : "No output file for " + root.name + " yet")
                                                 : "Nothing printed yet"
            ActionButton {
                visible: (root.p.log ?? "") !== ""
                implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F09AA}"; text: "Whole log"
                tooltip: "Everything " + root.name + " printed in this task, in the log window"
                onClicked: root.logRequested(root.name, root.p.log)
            }
        }
    }
}
