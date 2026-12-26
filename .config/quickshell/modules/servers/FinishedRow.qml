import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// One finished task under "Finished today" on the Activity page: when, what, how it went
// in a sentence, and the ways on (Retry, Report, the logs). Opened, it lists every server
// with its result (ResultRow), a held group, and the task's own log. A task that needs a
// look starts open.
//
//   FinishedRow { runId: id; open: page.opened[id]; onToggled: … }
ColumnLayout {
    id: root

    property string runId: ""
    property var open: undefined             // undefined = by itself: open when something needs a look
    signal toggled(bool open)
    signal retryRequested(var names)
    signal updateRequested(var names)
    signal logRequested(string title, string path)
    signal containerLogRequested(string name, string container)
    signal detailsRequested(string name)

    readonly property var run: (ServerRuns.finished ?? []).find(r => r.id === runId) ?? null
    readonly property string mode: run?.mode ?? ""
    readonly property var servers: run?.servers ?? []
    readonly property bool fine: !!run && ServerRuns.fine(run)
    readonly property bool bad: !!run && (!!run.error || run.result === "FAILED")
    readonly property color tone: bad ? Colors.red : fine ? Colors.green : Colors.orange
    readonly property bool expanded: open === undefined ? !fine : !!open
    readonly property var retryable: mode === "update" ? servers.filter(s => ["failed", "skipped", "aborted", "unreachable"].includes(run.per?.[s]?.status)) : []
    readonly property real startedMs: run?.startedMs ?? run?.started ?? 0
    readonly property real endedMs: run?.endedMs ?? run?.ended ?? 0
    readonly property bool today: new Date(startedMs).toDateString() === new Date().toDateString()
    readonly property var glyphs: ({ update: "\u{F06B0}", scan: "\u{F0453}", check: "\u{F04D9}", command: "\u{F018D}", snapshots: "\u{F0193}" })
    readonly property string title: (run?.title ?? "") !== "" ? run.title
        : ({ update: "Update", scan: "Scan", check: "Health checks", command: run?.opts?.title || "Command", snapshots: "Delete snapshots" })[mode] ?? mode
    readonly property string who: mode === "snapshots" ? (run?.opts?.ids ?? []).length + " snapshots"
        : servers.length === 1 ? servers[0] : servers.length >= ServerStore.active.length && servers.length > 1 ? "all servers" : servers.length + " servers"
    function clock(ms) { const s = Math.max(0, Math.round(ms / 1000)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    readonly property string sentence: !run ? "" : (run.error ? "stopped: " + run.error
        : (ServerRuns.tally(run) || (run.result === "OK" ? "all good" : run.result === "FAILED" ? "problems found" : mode === "update" ? "nothing to do" : "done")))
        + (endedMs > startedMs ? "  ·  took " + clock(endedMs - startedMs) : "")
    property bool showLines: false

    spacing: Tokens.space.s4
    opacity: 0
    Component.onCompleted: opacity = 1
    Behavior on opacity { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.space.s8
        Text {
            text: root.bad ? "\u{F0156}" : root.fine ? "\u{F012C}" : "\u{F0026}"
            color: root.tone; font.pixelSize: Tokens.font.label; font.family: Properties.fontFamily
        }
        Text {
            text: (root.today ? "" : Qt.formatDate(new Date(root.startedMs), "d MMM") + " ") + Format.hm(root.startedMs)
            color: Colors.textMuted; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
        }
        Text { text: root.glyphs[root.mode] ?? "\u{F09AA}"; color: Colors.textSecondary; font.pixelSize: Tokens.font.label; font.family: Properties.fontFamily }
        Text {
            Layout.maximumWidth: Math.max(Tokens.size.row * 2, root.width * 0.34)
            text: root.title + "  ·  " + root.who
            textFormat: Text.PlainText
            color: Colors.ink; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; elide: Text.ElideRight
        }
        ServerBadge {
            visible: on
            text: root.run?.auto ? "automatic" : ""
            tone: Colors.textMuted; small: true
            tip: "Started by the app itself (the scan after an update, the regular scan)"
        }
        Text {
            id: said
            Layout.fillWidth: true
            text: root.sentence
            textFormat: Text.PlainText
            color: root.fine ? Colors.textSecondary : root.tone
            font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily; font.features: Tokens.font.tnum; elide: Text.ElideRight
            HoverHandler { id: saidHover }
            HoverTip { text: root.sentence; shown: saidHover.hovered && said.truncated }
        }
        ActionButton {
            visible: root.retryable.length > 0
            implicitHeight: Tokens.size.controlSmall
            icon: "\u{F0453}"; text: "Retry " + root.retryable.length
            tooltip: "The update confirmation again, for: " + root.retryable.join(", ")
            onClicked: root.retryRequested(root.retryable)
        }
        ActionButton {
            visible: (root.run?.report ?? "") !== ""
            implicitHeight: Tokens.size.controlSmall
            icon: "\u{F0219}"; text: "Report"
            tooltip: "The report of this update, in the text editor"
            onClicked: Qt.openUrlExternally("file://" + root.run.report.replace(/\.json$/, ".md"))
        }
        IconButton {
            visible: (root.run?.log ?? "") !== ""
            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
            icon: "\u{F09AA}"; tooltip: "The whole log (text editor)"
            onClicked: Qt.openUrlExternally("file://" + root.run.log)
        }
        IconButton {
            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
            icon: root.expanded ? "\u{F0143}" : "\u{F0140}"
            active: root.expanded
            tooltip: root.expanded ? "Hide the servers of this task" : "Show every server of this task and what it logged"
            onClicked: root.toggled(!root.expanded)
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s14 + Tokens.space.s8
        visible: implicitHeight > 0.5
        implicitHeight: root.expanded ? more.implicitHeight + Tokens.space.s6 : 0
        opacity: root.expanded ? 1 : 0
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
        ColumnLayout {
            id: more
            width: parent.width
            spacing: Tokens.space.s4
            HeldNote { Layout.fillWidth: true; run: root.run; onUpdateRequested: names => root.updateRequested(names) }
            Repeater {
                model: root.expanded ? root.servers.length : 0
                ColumnLayout {
                    id: srow
                    required property int index
                    readonly property string name: root.servers[index] ?? ""
                    readonly property var p: root.run?.per?.[name] ?? ({})
                    readonly property string st: p.status ?? ""
                    readonly property bool good: ["ok", "up-to-date", "healthy"].includes(st)
                    readonly property color c: st === "" || st === "held" ? Colors.textMuted : good ? Colors.green
                        : ["rolled-back", "skipped", "pending", "aborted", "needs-look", "busy"].includes(st) ? Colors.orange : Colors.red
                    // an update: the sentence the engine wrote about it and the ways to the place to look
                    // (a held server: the note above says why, once)
                    readonly property bool told: st !== "" && st !== "held" && root.mode === "update" && (!["ok", "up-to-date"].includes(st) || (p.summary ?? "") !== "")
                    Layout.fillWidth: true
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s8
                        Text {
                            Layout.preferredWidth: Tokens.space.s16
                            horizontalAlignment: Text.AlignHCenter
                            text: srow.st === "" ? "·" : srow.good ? "\u{F012C}" : srow.st === "aborted" ? "\u{F073A}" : srow.st === "needs-look" ? "\u{F0026}"
                                : srow.st === "held" ? "\u{F03E4}" : ["rolled-back", "skipped", "pending"].includes(srow.st) ? "\u{F0709}" : "\u{F0156}"
                            color: srow.c; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily
                        }
                        Pressable {
                            id: pressFace
                            Layout.preferredWidth: Tokens.size.row * 3
                            implicitHeight: Tokens.size.controlSmall
                            tooltip: "Details of " + srow.name
                            onClicked: root.detailsRequested(srow.name)
                            transform: PressSquash { item: pressFace; pressed: pressFace.pressed }
                            scale: pressed ? Anim.pressScale : 1
                            Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: srow.name
                                textFormat: Text.PlainText
                                color: parent.hovered ? Colors.accent : Colors.ink
                                font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily; elide: Text.ElideRight
                                Behavior on color { ColorAnimation { duration: Anim.fast } }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: srow.told ? srow.st.replace("needs-look", "needs a look").replace("rolled-back", "rolled back").replace("up-to-date", "up to date").replace("held", "not started")
                                : srow.st.replace("up-to-date", "up to date").replace("held", "not started (the note above)") + ((srow.p.problems ?? []).length ? ": " + srow.p.problems[0] : "")
                                  + (srow.p.reboot === "pending" || srow.p.reboot === "manual" ? "  ·  reboot by hand" : "")
                            color: srow.c; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; elide: Text.ElideRight
                        }
                        Text {
                            visible: (srow.p.seconds ?? 0) > 0
                            text: root.clock((srow.p.seconds ?? 0) * 1000)
                            color: Colors.textMuted; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
                        }
                        IconButton {
                            opacity: (srow.p.log ?? "") !== "" && (!srow.told || ["ok", "up-to-date"].includes(srow.st)) ? 1 : 0
                            interactive: opacity > 0
                            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
                            icon: "\u{F09AA}"; tooltip: "What " + srow.name + " printed in this task"
                            onClicked: root.logRequested(srow.name, srow.p.log)
                        }
                    }
                    ResultRow {
                        visible: srow.told
                        Layout.fillWidth: true
                        Layout.leftMargin: Tokens.space.s16 + Tokens.space.s8
                        Layout.bottomMargin: Tokens.space.s4
                        name: srow.name
                        result: srow.p
                        logPath: srow.p.log ?? ""
                        quietWhenGood: true
                        onLogRequested: (t, f) => root.logRequested(t, f)
                        onCheckRequested: n => ServerRuns.scanAll([n])
                        onContainerLogRequested: (n, c) => root.containerLogRequested(n, c)
                        onDetailsRequested: n => root.detailsRequested(n)
                    }
                }
            }
            ActionButton {
                visible: (root.run?.lines ?? []).length > 0
                implicitHeight: Tokens.size.controlSmall; variant: "ghost"
                icon: root.showLines ? "\u{F0143}" : "\u{F0140}"
                text: root.showLines ? "Hide the task's log" : "The task's log"
                onClicked: root.showLines = !root.showLines
            }
            LogWell {
                Layout.fillWidth: true
                visible: root.showLines
                lines: root.showLines ? (root.run?.lines ?? []) : []
            }
        }
    }
}
