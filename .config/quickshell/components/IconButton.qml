import QtQuick
import QtQuick.Layouts
import qs.services

// Square icon button with the same look/feel as the bar buttons
// (ButtonBackground + hover/press scale). Tab / Space / Enter, focus ring,
// tooltip and screen-reader name come from Pressable.
//
//   IconButton {
//       icon: "󰑐"
//       tooltip: "Rescan"     // also its accessible name — set it on every icon-only button
//       active: false         // keeps the hovered look, e.g. the selected mode
//       interactive: true     // false = disabled (dimmed, no clicks / hover)
//       busy: false           // true = the icon turns (Spinner), clicks are ignored
//       onClicked: doThing()
//   }
// A trash / archive / star / junk icon gets its color (Icons.tint, Shell → Icons)
// unless textColor is set.
Pressable {
    id: root

    property string icon: ""
    property bool active: false
    property int iconSize: Tokens.icon.md
    property color textColor: Icons.tint(icon, Properties.color)

    implicitWidth: Tokens.size.control
    implicitHeight: Tokens.size.control
    // in a layout: never squeezed below its size (the texts next to it give way)
    Layout.minimumWidth: implicitWidth
    focusRadius: Tokens.radius.md

    squash: false                      // the face squashes (below), not the strip lines
    showFocusRing: !iconBg.edged       // a theme's button edge shows focus itself (ORV v10)
    // inside a theme's icon strip (shape.iconStrip, ORV v10): flat, a divider on the left unless first
    property bool stripped: false
    property bool stripFirst: true
    property bool stripTop: false
    readonly property bool inStrip: stripped && (Properties.themeShape ?? {}).iconStrip === true
    Rectangle {
        visible: root.inStrip && !root.stripFirst
        z: 2
        x: 0; y: 0; width: 1; height: root.height
        color: Colors.alpha(Colors.frame, 0.16)
    }
    Rectangle {
        visible: root.inStrip && root.stripTop
        z: 2
        x: 0; y: 0; width: root.width; height: 1
        color: Colors.alpha(Colors.frame, 0.16)
    }
    ButtonBackground {
        id: iconBg
        flat: root.inStrip
        flatActive: root.active
        pressed: root.pressed
        focused: root.activeFocus
        hovered: root.active || root.hovered || (!edged && root.activeFocus)
        iconText: root.busy ? "" : root.icon
        iconSize: root.iconSize
        textColor: root.textColor
        transform: PressSquash { item: iconBg; pressed: root.pressed }
        scale: !root.interactive ? Properties.onExitedButtonScale
             : root.pressed ? Anim.pressScale
             : root.hovered ? Properties.onEnteredButtonScale
             : Properties.onExitedButtonScale
        Spinner {
            anchors.centerIn: parent
            visible: root.busy
            running: root.busy
            glyph: root.icon || "󰑓"
            size: root.iconSize
            color: root.textColor
        }
    }
}
