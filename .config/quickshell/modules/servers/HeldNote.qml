import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// An update whose later group was not started because a server of the group before it
// failed or was rolled back (ServerRuns run.held: { group, because }). Says who it was
// and offers to start the held servers.
//
//   HeldNote { run: r; onUpdateRequested: names => … }
Rectangle {
    id: root

    property var run: null
    signal updateRequested(var names)

    readonly property var held: run?.held ?? null
    readonly property int group: held?.group ?? 0
    readonly property var because: held?.because ?? []
    // the servers that were left alone: the ones the engine marked, else every later group's
    readonly property var names: {
        if (!run || !held) return []
        const marked = (run.servers ?? []).filter(s => run.per?.[s]?.status === "held")
        if (marked.length) return marked
        return (run.groups ?? []).slice(Math.max(0, group - 1)).reduce((a, g) => a.concat(g.reduce((b, w) => b.concat(w), [])), [])
    }
    // the last group that has servers in this run (the engine also sends empty ones as [])
    readonly property int groupCount: (run?.groups ?? []).reduce((last, g, i) => (g ?? []).some(w => (w ?? []).length) ? i + 1 : last, 0)
    function list(a) { return a.length <= 1 ? a.join("") : a.slice(0, -1).join(", ") + " and " + a[a.length - 1] }
    readonly property string why: {
        const back = because.filter(n => run?.per?.[n]?.status === "rolled-back")
        const failed = because.filter(n => !back.includes(n))
        const parts = []
        if (failed.length) parts.push(list(failed) + " failed")
        if (back.length) parts.push(list(back) + (back.length === 1 ? " was rolled back" : " were rolled back"))
        return parts.join(", ") || "a server of the group before it failed"
    }
    readonly property string what: groupCount > group ? "Groups " + group + " to " + groupCount : "Group " + group

    visible: held !== null
    implicitHeight: row.implicitHeight + 2 * Tokens.space.s10
    radius: Tokens.radius.md
    color: Colors.tint(Colors.warning, 0.10)
    border.width: Tokens.border.thin
    border.color: Colors.alpha(Colors.warning, 0.4)

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: Tokens.space.s10
        spacing: Tokens.space.s10
        Text { text: "\u{F03E4}"; color: Colors.warning; font.pixelSize: Tokens.font.subtitle; font.family: Properties.fontFamily }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s1
            Text {
                Layout.fillWidth: true
                text: root.what + " not started: " + root.why
                textFormat: Text.PlainText
                color: Colors.ink; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                text: root.names.join(", ") + (root.names.length === 1 ? " was" : " were") + " left alone. Look at what went wrong first."
                textFormat: Text.PlainText
                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
            }
        }
        ActionButton {
            visible: root.names.length > 0
            icon: "\u{F06B0}"
            text: "Update " + root.what.toLowerCase() + " now"
            tooltip: "The update confirmation for " + root.names.join(", ")
            onClicked: root.updateRequested(root.names)
        }
    }
}
