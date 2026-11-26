import QtQuick
import qs.services

// popups.frame / dialogs.frame = "system" (Sword Art Online, sao/v1 + v4 notifications; kit: saoWin,
// notifHtml): a floating game-menu window. Near-white (dark variant: charcoal) at 97 %, the popup radius,
// a 1 px edge; a notification gets a 6 px strip down its left side in the accent (danger when critical)
// and its content moves right by the strip (ThemeParts.LOOKS pad). The host goes transparent. The soft
// drop shadow comes with the effects stage.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool notification: host?.urgency !== undefined
    readonly property real radius: Properties.popupRadius
    // the kit's --sao-win / --sao-edge, light and dark
    readonly property color fill: Colors.role("window", Colors.light ? Qt.rgba(0.988, 0.992, 1, 0.97) : Qt.rgba(0.125, 0.141, 0.173, 0.97))
    readonly property color edge: Colors.light ? Qt.rgba(1, 1, 1, 0.9) : Qt.rgba(1, 1, 1, 0.12)

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.fill
        border { width: 1; color: root.edge }
    }
    // the strip: the window's own rounded shape, cut to its first 6 px (so its left corners follow the radius)
    Item {
        visible: root.notification
        width: 6; height: parent.height
        clip: true
        Rectangle {
            width: root.width; height: root.height
            radius: root.radius
            color: root.host?.critical === true ? Colors.danger : Colors.accent
        }
    }
}
