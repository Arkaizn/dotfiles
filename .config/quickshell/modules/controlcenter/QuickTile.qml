import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// Tile for Wi-Fi / Bluetooth / tools.
// expandable: the tile opens the detail list (expandClicked), the power
//             button on the right switches it on/off (toggled) — unless
//             switchable is false (VPN: one switch per VPN in its list).
// otherwise:  the whole tile is one button (toggled), e.g. the tools.
Rectangle {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property bool active: false       // on/off look (off = greyed out)
    property bool expanded: false     // detail list open
    property bool expandable: true
    property bool switchable: true

    signal toggled()
    signal expandClicked()

    // a third of the control center: no chevron (the tile itself opens the list)
    readonly property bool narrow: width < 160

    implicitHeight: 56
    radius: Tokens.radius.xl
    border.width: cutBg.on || tileEdge.on ? 0 : 1.5
    border.color: tileGradient.solid && (mouse.containsMouse || active) && Colors.hasRole("gold") ? Colors.gold : Colors.line(mouse.containsMouse || active ? 0.28 : 0.14)
    color: "transparent"                 // under the gradient; shows only while cut (no gradient)
    gradient: tileGradient       // cleared, not set to null, while a theme draws the tile (see ButtonGradient)
    readonly property ButtonGradient tileGradient: ButtonGradient { hovered: root.active || mouse.containsMouse; clear: cutBg.on || tileEdge.on }
    readonly property ButtonGradient cutGradient: ButtonGradient { hovered: root.active || mouse.containsMouse }   // CutCard's fill

    // the theme's cut corners (TH-D12); off with Blur
    // a theme's button edge (ORV v10): tiles are buttons with a 9 px cut
    ButtonEdge { id: tileEdge; z: -1; kind: "tile"; hovered: root.active || mouse.containsMouse }
    CutCard {
        id: cutBg
        wanted: !tileEdge.on
        gradient: root.cutGradient
        stroke: root.border.color
        strokeWidth: 1.5
    }
    // an off tile on a theme's solid button fill (Spider): dimmed like the kit's (.55), the fill alone wouldn't show it
    opacity: tileGradient.solid && root.expandable && !root.active ? 0.55 : 1
    Behavior on opacity { NumberAnimation { duration: Anim.normal } }
    transform: PressSquash { item: root; pressed: mouse.pressed }
    scale: mouse.pressed ? Anim.pressScale : 1
    Behavior on scale { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
    Behavior on border.color { ColorAnimation { duration: Anim.fast } }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expandable ? root.expandClicked() : root.toggled()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.narrow ? 10 : 12
        anchors.rightMargin: root.narrow ? 6 : 8
        spacing: root.narrow ? 6 : 10

        Text {
            text: root.icon
            color: (tileEdge.solid || root.tileGradient.solid) && Colors.hasRole("onButton") ? Colors.buttonText : root.active || !root.expandable ? Colors.ink : Colors.fade(0.4)
            font.pixelSize: Tokens.font.titleLarge
            Behavior on color { ColorAnimation { duration: Anim.normal } }
            font.family: Properties.fontFamily
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                font.family: Properties.fontFamily
                Layout.fillWidth: true
                text: root.title
                color: (tileEdge.solid || root.tileGradient.solid) && Colors.hasRole("onButton") ? Colors.buttonText : root.active || !root.expandable ? Colors.ink : Colors.fade(0.4)
                Behavior on color { ColorAnimation { duration: Anim.normal } }
                font.pixelSize: root.narrow ? 12 : 13
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                font.family: Properties.fontFamily
                Layout.fillWidth: true
                text: root.subtitle
                color: (tileEdge.solid || root.tileGradient.solid) && Colors.hasRole("onButton") ? Colors.alpha(Colors.buttonText, 0.7) : Colors.fade(root.active || !root.expandable ? 0.55 : 0.3)
                Behavior on color { ColorAnimation { duration: Anim.normal } }
                font.pixelSize: Tokens.font.caption
                elide: Text.ElideRight
            }
        }

        Chevron {
            visible: root.expandable && !root.narrow
            open: root.expanded
        }

        // on/off switch
        IconButton {
            visible: root.expandable && root.switchable
            implicitWidth: root.narrow ? 24 : 28
            implicitHeight: root.narrow ? 24 : 28
            icon: "󰐥"
            active: root.active
            textColor: root.active ? Colors.ink : Colors.fade(0.4)
            tooltip: root.active ? "Turn off" : "Turn on"
            onClicked: root.toggled()
        }
    }
}
