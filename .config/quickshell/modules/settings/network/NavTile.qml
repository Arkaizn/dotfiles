import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// A big button for a grid of places to go (the Network Overview's "Go to"):
// icon on top, the name, one short line under it. The whole tile is the button.
//   NavTile { icon: "󰖩"; title: "Wi-Fi"; desc: "Join a network"; onClicked: … }
Pressable {
    id: root

    property string icon: ""
    property string title: ""
    property string desc: ""

    accessibleName: title
    implicitHeight: col.implicitHeight + Tokens.space.s14 * 2
    focusRadius: Tokens.radius.card
    showFocusRing: !bg.edged

    scale: pressed ? Anim.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

    ButtonBackground {
        id: bg
        kind: "tile"
        cornerRadius: Tokens.radius.card
        hovered: root.hovered || root.activeFocus
        focused: root.activeFocus
        pressed: root.pressed
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.space.s14
        spacing: 4
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.icon
            color: bg.contentColor(Colors.accent)
            font.family: Properties.fontFamily
            font.pixelSize: Tokens.icon.xl
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 2
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.title
            color: bg.contentColor(Colors.ink)
            font.family: Properties.fontFamily
            font.pixelSize: Tokens.font.label
            font.bold: true
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: root.desc
            color: bg.solid ? bg.contentColor(Colors.textMuted) : Colors.textMuted
            font.family: Properties.fontFamily
            font.pixelSize: Tokens.font.caption
        }
    }
}
