import Quickshell
import QtQuick
import QtQuick.Shapes
import qs.services
import qs.components

BarButton {
    id: notifBtn

    // bell with a slash while do-not-disturb is on
    text: Notifs.dnd ? Icons.get("dnd") : Icons.get("notifications")

    // Optional unread badge (on the button itself, so it doesn't scale with the background)
    Rectangle {
        Component.onCompleted: parent = notifBtn
        visible: Notifs.count > 0
        anchors { top: parent.top; right: parent.right; margins: Tokens.space.s4 }
        // a theme's sparkle (ORV v10: decorations.dot "sparkle"): a four-point star in the decoration colour
        readonly property bool sparkle: (Looks.parts.decorations ?? {}).dot === "sparkle"
        width: sparkle ? 12 : 8; height: width
        radius: sparkle ? 0 : Tokens.radius.sm
        color: sparkle ? "transparent" : Colors.danger
        Shape {
            visible: parent.sparkle
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"; fillColor: Colors.decoration
                PathSvg { path: "M 6 0 L 6.96 5.04 L 12 6 L 6.96 6.96 L 6 12 L 5.04 6.96 L 0 6 L 5.04 5.04 Z" }
            }
        }
    }

    buttons: Qt.LeftButton | Qt.RightButton
    // right click: do not disturb on / off
    onClicked: mouse => mouse.button === Qt.RightButton ? Notifs.setDnd(!Notifs.dndManual) : Panels.toggle("controlCenter", (QsWindow.window as QsWindow)?.screen)
}
