import QtQuick
import qs.services

// decorations.bar = "rule-bottom" (Tokyo Ghoul, ghoul/v1: "the bar is flush with the screen edge and square;
// panels butt against it under a red rule"): a 2 px rule in the decoration red along the bar's inner edge.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    Rectangle {
        visible: root.width >= root.height
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 2
        color: Colors.decoration
    }
}
