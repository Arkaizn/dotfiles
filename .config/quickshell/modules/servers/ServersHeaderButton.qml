import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// A header button of the Servers window that can lose its words: the look of ActionButton
// (ButtonBackground, the same colours), but the label folds away when the header runs out
// of room, and the whole button can slide in and out.
//
//   ServersHeaderButton {
//       icon: "󰚰"; text: "Update 9 servers…"
//       shortText: "9"        // what stays beside the icon when compact ("" = the icon alone)
//       compact: narrow       // the words fold away; they move into the tooltip
//       tip: "…"              // the tooltip (Pressable's `tooltip` is built from text + tip)
//       variant: "primary"    // "default" | "primary"
//       shown: true           // false = slides shut and leaves the row
//       active: false         // keeps the hovered look (a filter is on)
//       chevron: true         // a ⌄ at the end: it opens a menu; chevronOpen turns it
//   }
// fullWidth / compactWidth: its width with and without the words, whatever it shows right now
// (ServersHeader decides from these what fits).
Pressable {
    id: root

    property string icon: ""
    property string text: ""
    property string shortText: ""
    property string tip: ""
    property string variant: "default"
    property bool compact: false
    property bool shown: true
    property bool active: false
    property bool chevron: false
    property bool chevronOpen: false
    property color textColor: Colors.ink
    property bool animate: true         // false: changes apply at once (the header's first layout)

    readonly property bool _primary: variant === "primary"
    readonly property real _gap: Tokens.space.gap
    readonly property real _pad: Tokens.space.s12
    readonly property real _iconW: Math.max(glyph.implicitWidth, Tokens.icon.md)
    readonly property real _chevW: chevron ? _gap + chev.implicitWidth : 0
    readonly property real _fullLabel: text !== "" ? _gap + label.implicitWidth : 0
    readonly property real _shortLabel: shortText !== "" ? _gap + shortLabel.implicitWidth : 0
    readonly property real fullWidth: Math.ceil(2 * _pad + _iconW + _fullLabel + _chevW)
    // the icon alone is a square, like an IconButton
    readonly property real compactWidth: shortText === "" && !chevron ? Tokens.size.control : Math.ceil(2 * _pad + _iconW + _shortLabel + _chevW)

    // 1 = there, 0 = gone (slides shut, takes its gap in the row with it)
    property real reveal: shown ? 1 : 0
    Behavior on reveal { enabled: root.animate; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
    property real bodyWidth: compact ? compactWidth : fullWidth
    Behavior on bodyWidth { enabled: root.animate; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

    implicitWidth: bodyWidth * reveal
    implicitHeight: Tokens.size.control
    visible: reveal > 0.01
    opacity: (interactive || !dimDisabled ? 1 : Tokens.alpha.disabled) * reveal
    clip: reveal < 1
    Layout.rightMargin: (reveal - 1) * Tokens.space.s8
    activeFocusOnTab: interactive && shown

    tooltip: compact && text !== "" ? (tip !== "" ? text + "  ·  " + tip : text) : tip
    accessibleName: text !== "" ? text : tip
    focusRadius: Tokens.radius.md
    showFocusRing: !bg.edged

    // the whole button answers the pointer, capped for wide buttons (as ActionButton)
    scale: !interactive || busy ? 1
         : pressed ? Properties.onPressedButtonScale
         : hovered ? 1 + Math.min((Properties.onEnteredButtonScale - 1) * 0.4, 8 / Math.max(1, width)) : 1
    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

    ButtonBackground {
        id: bg
        hovered: root.interactive && (edged ? root.hovered : (root._primary || root.active || root.hovered || root.activeFocus))
        variant: root._primary ? "primary" : "default"
        focused: root.activeFocus
        pressed: root.pressed
    }

    readonly property color _iconColor: bg.solid ? bg.contentColor(textColor)
                                      : (_primary || active) && !bg.edged ? Colors.accent
                                      : _primary ? Colors.ink : Icons.tint(icon, textColor)

    Row {
        id: row
        anchors.centerIn: parent
        height: parent.height
        spacing: 0
        Item {
            width: root._iconW
            height: parent.height
            Text {
                id: glyph
                anchors.centerIn: parent
                visible: !root.busy
                text: root.icon
                color: root._iconColor
                font.pixelSize: Tokens.font.label
                font.family: Properties.fontFamily
                Behavior on color { ColorAnimation { duration: Anim.fast } }
            }
            Spinner {
                anchors.centerIn: parent
                visible: root.busy
                running: root.busy
                glyph: root.icon || "󰑓"
                size: Tokens.font.label
                color: root._iconColor
            }
        }
        // the words (or the short form): the box folds, the texts fade over
        Item {
            id: box
            height: parent.height
            width: root.compact ? root._shortLabel : root._fullLabel
            clip: true
            Behavior on width { enabled: root.animate; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            Text {
                id: label
                x: root._gap
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                color: bg.contentColor(root.textColor)
                opacity: root.compact ? 0 : 1
                visible: opacity > 0
                font.pixelSize: Tokens.font.small
                font.bold: root._primary
                font.family: Properties.fontFamily
                font.features: Tokens.font.tnum
                Behavior on opacity { enabled: root.animate; NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
            }
            Text {
                id: shortLabel
                x: root._gap
                anchors.verticalCenter: parent.verticalCenter
                text: root.shortText
                color: bg.contentColor(root.textColor)
                opacity: root.compact ? 1 : 0
                visible: opacity > 0
                font.pixelSize: Tokens.font.small
                font.bold: root._primary
                font.family: Properties.fontFamily
                font.features: Tokens.font.tnum
                Behavior on opacity { enabled: root.animate; NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
            }
        }
        Item {
            visible: root.chevron
            width: root._chevW
            height: parent.height
            Chevron {
                id: chev
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                open: root.chevronOpen
                color: Colors.fade(0.6)
            }
        }
    }
}
