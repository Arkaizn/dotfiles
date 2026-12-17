import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// One server in the update confirmation's "which server when": ticked = it is updated.
// Its name, what the update would do there, and the things to know before pressing
// Update (reboots, snapshot, what waits). A click anywhere on it ticks it.
//
//   UpdateCell { name: "r-arch1"; summary: "11 packages  ·  1 container"; notes: "reboots if needed"; checked: true; onClicked: … }
Pressable {
    id: root

    property string name: ""
    property string summary: ""
    property string notes: ""
    property bool checked: false

    readonly property bool warn: notes.includes("⚠")
    implicitHeight: col.implicitHeight + 2 * Tokens.space.s8
    implicitWidth: Tokens.size.row * 4
    accessibleName: name + ": " + summary
    accessibleRole: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    tooltip: notesText.truncated || summaryText.truncated ? name + "\n" + summary + (notes ? "\n" + notes : "") : ""
    scale: pressed ? Properties.onPressedButtonScale : 1
    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.md
        color: root.checked ? Colors.tint(Colors.accent, root.hovered ? 0.12 : 0.07) : root.hovered ? Colors.fillHover : Colors.fillSubtle
        border.width: Tokens.border.thin
        border.color: root.checked ? Colors.alpha(Colors.accent, 0.35) : Colors.lineSubtle
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }
    }
    Text {
        id: box
        x: Tokens.space.s10
        y: Tokens.space.s8
        text: root.checked ? "\u{F0135}" : "\u{F0131}"
        color: root.checked ? Colors.accent : Colors.textMuted
        font.pixelSize: Tokens.font.label
        font.family: Properties.fontFamily
    }
    ColumnLayout {
        id: col
        anchors.left: box.right; anchors.right: parent.right; anchors.top: parent.top
        anchors.leftMargin: Tokens.space.s8; anchors.rightMargin: Tokens.space.s10; anchors.topMargin: Tokens.space.s8
        spacing: Tokens.space.s1
        Text {
            Layout.fillWidth: true
            text: root.name
            textFormat: Text.PlainText
            color: root.checked ? Colors.ink : Colors.textSecondary
            font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; elide: Text.ElideRight
        }
        Text {
            id: summaryText
            Layout.fillWidth: true
            text: root.summary
            textFormat: Text.PlainText
            color: Colors.textSecondary
            font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum; elide: Text.ElideRight
        }
        Text {
            id: notesText
            Layout.fillWidth: true
            visible: text !== ""
            text: root.notes
            textFormat: Text.PlainText
            color: root.warn ? Colors.orange : Colors.textMuted
            font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily
            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
        }
    }
}
