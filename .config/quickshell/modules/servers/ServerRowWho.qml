import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// ServerRow's first cell: dot (or the tick of Select mode), logo, name. `fill`: the name
// takes the room that is left (false: only as wide as it is).
//   ServerRowWho { row: root }
RowLayout {
    id: who
    required property ServerRow row
    property bool fill: true
    spacing: Tokens.space.s8
    Item {
        implicitWidth: who.row.dotSize; implicitHeight: mark.implicitHeight
        ServerRowDot { row: who.row; anchors.centerIn: parent; opacity: who.row.selecting ? 0 : 1; Behavior on opacity { NumberAnimation { duration: Anim.fast } } }
        SelectMark {
            id: mark
            anchors.centerIn: parent
            selected: who.row.selected
            visible: opacity > 0
            opacity: who.row.selecting ? 1 : 0
            scale: who.row.selecting ? 1 : 0.6
            Behavior on opacity { NumberAnimation { duration: Anim.fast } }
            Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.pop } }
        }
    }
    ServerLogo { name: who.row.name; size: who.row.logoSize; badge: false; opacity: who.row.dead ? 0.5 : 1 }
    Text {
        Layout.fillWidth: who.fill
        Layout.maximumWidth: who.fill ? -1 : implicitWidth
        text: who.row.name
        textFormat: Text.PlainText
        color: who.row.dead ? Colors.textSecondary : Colors.ink
        font.pixelSize: Tokens.font.body
        font.bold: true
        font.family: Properties.fontFamily
        elide: Text.ElideRight
    }
}
