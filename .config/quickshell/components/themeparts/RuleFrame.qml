import QtQuick
import qs.services

// popups.frame / dialogs.frame = "plain" (Tokyo Ghoul, ghoul/v1 spec → Shape, Effects): the host's own square
// card, one red rule down its left edge (2 px, 14 px short of the corners, in the decoration colour), and on
// a critical notification a red gradient that bleeds in from the left once (400 ms), then stays.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool critical: host?.critical === true

    // the bleed: under the rule, over the card's fill
    Rectangle {
        id: bleed
        anchors.fill: parent
        visible: root.critical
        opacity: 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Colors.alpha(Colors.decoration, 0.55) }
            GradientStop { position: 0.6; color: "transparent" }
        }
        NumberAnimation on opacity { running: root.critical; from: 0; to: 1; duration: Anim.ms(400); easing.type: Anim.standard }
    }
    Rectangle {
        x: -1; y: 14
        width: 2; height: Math.max(0, root.height - 28)
        color: Colors.decoration
    }
}
