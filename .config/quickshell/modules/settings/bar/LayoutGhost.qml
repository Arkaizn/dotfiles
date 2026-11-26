import QtQuick
import qs.services

// Follows the pointer while a chip is dragged on a layout page.
// `info` = { icon, name } of the dragged item.
Rectangle {
    id: ghost
    property string modId: ""
    property var info: ({ icon: "", name: "" })
    property bool active: false
    z: 100
    visible: active
    width: gRow.implicitWidth + 20
    height: 34
    radius: 9
    color: Colors.alpha(Colors.accent, 0.30)
    border.width: Tokens.border.thin
    border.color: Colors.accent
    Drag.active: active
    Drag.keys: ["barmod"]
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2
    Row {
        id: gRow
        anchors.centerIn: parent
        spacing: 7
        Text { text: ghost.info.icon; color: Colors.ink; font.pixelSize: Tokens.font.label; font.family: Properties.fontFamily }
        Text { text: ghost.info.name; color: Colors.ink; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
    }
}
