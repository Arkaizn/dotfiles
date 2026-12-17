import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services

// Lines of output in place, newest at the bottom: it follows until you scroll up. Used
// by the Activity page for what one server prints (plain strings from ServerRuns.logLines)
// and for a task's own log (ServerRuns run.lines: { level, text, server }).
//
//   LogWell { lines: ServerRuns.logLines[path] ?? []; emptyText: "Nothing printed yet" }
Rectangle {
    id: root

    property var lines: []
    property string emptyText: "Nothing printed yet"
    property int maxHeight: Tokens.size.row * 5
    default property alias actions: foot.data       // buttons under the lines

    readonly property int pad: Tokens.space.s8
    implicitHeight: Math.min(maxHeight, Math.max(list.contentHeight, hint.visible ? hint.implicitHeight : 0)) + 2 * pad
                    + (foot.visibleChildren.length ? foot.implicitHeight + Tokens.space.s4 : 0)
    radius: Tokens.radius.md
    color: Colors.surfaceWell
    border.width: Tokens.border.thin
    border.color: Colors.lineSubtle

    Text {
        id: hint
        visible: list.count === 0
        x: root.pad; y: root.pad
        width: parent.width - 2 * root.pad
        text: root.emptyText
        color: Colors.textMuted
        font.pixelSize: Tokens.font.caption
        font.family: Properties.fontFamily
        wrapMode: Text.Wrap
    }
    ListView {
        id: list
        anchors.fill: parent
        anchors.margins: root.pad
        anchors.bottomMargin: root.pad + (foot.visibleChildren.length ? foot.implicitHeight + Tokens.space.s4 : 0)
        clip: true
        model: root.lines ?? []
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: SlimScrollBar {}
        SmoothWheel { flick: list; step: Tokens.size.row * 2 }
        property bool follow: true
        onMovementEnded: follow = atYEnd
        onCountChanged: if (follow) Qt.callLater(() => list.positionViewAtEnd())
        onHeightChanged: if (follow) Qt.callLater(() => list.positionViewAtEnd())
        delegate: Text {
            required property var modelData
            readonly property bool plain: typeof modelData === "string"
            readonly property string level: plain ? "" : (modelData.level ?? "")
            width: list.width - Tokens.space.s14      // room for the scroll bar
            text: plain ? modelData : (modelData.server ? "[" + modelData.server + "] " : "") + (modelData.text ?? "")
            color: level === "error" ? Colors.red : level === "warn" ? Colors.orange : level === "ok" ? Colors.green
                 : level === "title" ? Colors.ink : Colors.textSecondary
            font.pixelSize: Tokens.font.caption
            font.bold: level === "title"
            font.family: Properties.fontFamily
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
        }
    }
    RowLayout {
        id: foot
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: root.pad
        spacing: Tokens.space.s6
        layoutDirection: Qt.RightToLeft
    }
}
