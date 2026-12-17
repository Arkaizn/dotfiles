import QtQuick
import qs.components
import qs.services

// Notification buttons (close, actions, expand, clear): a compact label button
// in the shared button look. Keyboard, focus ring and tooltip from Pressable.
//   NotifActionButton { label: "Mark as read"; onClicked: … }
Pressable {
    id: root

    property string label: ""
    property int fontSize: Tokens.font.small
    property bool active: false      // persistent "on" look, e.g. an expanded group
    property color ink: Colors.ink   // the label (a theme's paper note writes in its own ink)
    property bool bare: false        // only the label, no button behind it (on a paper note)
    property bool tabular: false     // digits of equal width (a count that changes)

    implicitWidth: text.implicitWidth + 20
    implicitHeight: 30
    accessibleName: tooltip !== "" ? tooltip : label
    focusRadius: Tokens.radius.md
    scale: pressed ? 0.94 : hovered ? 1.04 : 1
    Behavior on scale { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }

    Rectangle {
        visible: !root.bare
        anchors.fill: parent
        radius: Tokens.radius.md
        border.width: naface1.on ? 0 : (Tokens.border.thin)
        border.color: Colors.line(root.hovered || root.active ? 0.28 : 0.14)
        gradient: ButtonGradient { hovered: root.hovered || root.active; clear: naface1.on }
        // the theme's button frame (ORV ticks, Cyberpunk chamfer, Bleach lean); nothing with Blur
        ButtonFace { id: naface1; hovered: root.hovered || root.active }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }
    }

    Text {
        id: text
        anchors.centerIn: parent
        text: root.label
        color: root.hovered || root.active ? Colors.onFill(true, root.ink) : Colors.onFill(false, Colors.alpha(root.ink, 0.87))
        font.pixelSize: root.fontSize
        font.family: Properties.fontFamily
        font.features: root.tabular ? Tokens.font.tnum : ({})
    }
}
