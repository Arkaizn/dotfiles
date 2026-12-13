import QtQuick
import qs.services
import QtQuick.Controls

// Slim scrollbar: hidden until scrolling / hovered, draggable; not there at all
// when everything fits (nothing under it loses its hover).
//   Flickable { ScrollBar.vertical: SlimScrollBar {} }
// stayScrolled: stays shown whenever the view isn't at the very top.
ScrollBar {
    id: bar
    policy: ScrollBar.AsNeeded
    implicitWidth: 12
    padding: 3
    minimumSize: 0.08
    visible: size < 1
    property bool stayScrolled: false

    // the wheel scrolls by moving contentY (SmoothWheel), which doesn't make the bar
    // "active": any change of the position shows it for a moment
    property bool moved: false
    onPositionChanged: { moved = true; hideTimer.restart() }
    Timer { id: hideTimer; interval: 900; onTriggered: bar.moved = false }

    contentItem: Rectangle {
        implicitWidth: 6
        radius: 3
        color: Colors.fade(bar.pressed ? 0.5 : bar.hovered ? 0.35 : 0.2)
        opacity: bar.size < 1 ? (bar.active || bar.moved || bar.hovered || bar.pressed || (bar.stayScrolled && bar.position > 0.0005) ? 1 : 0) : 0
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on opacity { NumberAnimation { duration: Anim.normal } }
    }
    background: Item {}
}
