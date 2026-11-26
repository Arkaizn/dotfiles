import QtQuick
import QtQuick.Layouts
import qs.services

// Button with icon + text in the ButtonBackground style. Tab / Space /
// Enter, focus ring, tooltip and screen-reader name come from Pressable.
//
//   ActionButton {
//       icon: "󰆴"; text: "Delete"
//       variant: "danger"     // "default" | "primary" (the main action) | "danger" | "ghost" (no frame)
//       interactive: ok       // false = disabled (dimmed)
//       busy: saving          // spinner instead of the icon, clicks ignored
//       tooltip: "…"          // optional
//       onClicked: …
//   }
// `primary: true` is the older way to say variant "primary" (still works).
// A trash / archive / star / junk icon gets its color (Icons.tint).
Pressable {
    id: root

    property string icon: ""
    property string text: ""
    property string variant: primary ? "primary" : "default"
    property bool primary: false
    property color textColor: variant === "danger" ? Colors.danger : Colors.ink
    // on a theme's paper (AoT dialogs): a 1.5 px outline in this ink, the primary one filled with it and
    // written in `inkOn`; transparent = the normal button
    property color ink: "transparent"
    property color inkOn: Colors.background
    readonly property bool inked: ink.a > 0

    readonly property bool _primary: variant === "primary"
    readonly property bool _ghost: variant === "ghost"

    implicitWidth: row.implicitWidth + 26
    implicitHeight: Tokens.size.control
    // in a layout: never squeezed below its size (the texts next to it give way)
    Layout.minimumWidth: implicitWidth
    accessibleName: text !== "" ? text : tooltip
    focusRadius: Tokens.radius.md

    // the whole button scales (background and text together); wide buttons
    // grow at most 4px per side, so they stay inside the edges around them
    scale: !interactive || busy ? 1
         : pressed ? Properties.onPressedButtonScale
         : hovered ? 1 + Math.min((Properties.onEnteredButtonScale - 1) * 0.4, 8 / Math.max(1, width)) : 1
    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

    Rectangle {
        visible: root.inked
        anchors.fill: parent
        radius: 2
        color: root._primary ? (root.hovered ? Qt.darker(root.ink, 1.2) : root.ink) : root.hovered ? Colors.alpha(root.ink, 0.1) : "transparent"
        border { width: 1.5; color: root.ink }
        opacity: root.interactive ? 1 : 0.5
        Behavior on color { ColorAnimation { duration: Anim.fast } }
    }
    ButtonBackground {
        id: actionBg
        visible: !root.inked && (!root._ghost || root.hovered || root.activeFocus)
        hovered: root.interactive && (edged ? root.hovered : (root._primary || root.hovered || root.activeFocus))
        variant: root.variant === "danger" || root._primary ? root.variant : "default"
        focused: root.activeFocus
        pressed: root.pressed
    }
    // a theme's button edge shows focus on the button itself (ORV v10): no separate ring
    showFocusRing: !actionBg.edged

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Text {
            visible: root.icon !== "" && !root.busy
            text: root.icon
            color: root.inked ? (root._primary ? root.inkOn : root.ink) : actionBg.solid ? actionBg.contentColor(root.textColor) : root._primary && !actionBg.edged ? Colors.accent : root._primary ? Colors.ink : Icons.tint(root.icon, root.textColor)
            font.pixelSize: Tokens.font.label
            font.family: Properties.fontFamily
        }
        Spinner {
            visible: root.busy
            running: root.busy
            glyph: root.icon || "󰑓"
            size: Tokens.font.label
            color: actionBg.solid ? actionBg.contentColor(root.textColor) : root._primary && !actionBg.edged ? Colors.accent : root._primary ? Colors.ink : root.textColor
        }
        Text {
            text: root.text
            color: root.inked ? (root._primary ? root.inkOn : root.ink) : actionBg.contentColor(root.textColor)
            font.pixelSize: Tokens.font.small
            font.bold: root._primary
            font.family: Properties.fontFamily
        }
    }
}
