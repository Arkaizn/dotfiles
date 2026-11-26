import QtQuick
import qs.services

// The well of every text input (single-line SearchField, multi-line notes,
// signatures, templates): darker fill, soft card border that brightens on
// focus, a thin line growing from the centre while focused, red on error.
//   TextArea { id: notes; background: FieldBackground { focused: notes.activeFocus } }
//   FieldBackground { focused: area.activeFocus; TextArea { id: area; background: null … } }
Rectangle {
    id: bg
    property bool focused: false
    property bool hovered: false
    property bool error: false
    // on a theme's paper (AoT dialogs): only a 1.5 px underline in this ink; transparent = the normal well
    property color ink: "transparent"
    readonly property bool inked: ink.a > 0

    radius: Tokens.radius.field
    // a theme's cut field (ORV v10): ThemeCut draws it, no glowing underline
    readonly property bool themed: cutFrame.on
    // focus only nudges things: fill a touch lighter, border a touch brighter
    color: themed || inked ? "transparent" : Colors.light ? (focused ? Colors.neutral(1, 0.9) : Colors.neutral(1, 0.65))
                        : (focused ? Colors.shade(0.23) : Colors.shade(0.27))
    border.width: themed || inked ? 0 : Properties.panelBorderWidth
    border.color: error ? Colors.danger
                : focused ? Colors.fade(0.16)
                : hovered ? Colors.fade(0.13)
                : Properties.cardBorder
    Behavior on color { ColorAnimation { duration: Anim.normal } }
    Behavior on border.color { ColorAnimation { duration: Anim.normal } }

    // thin highlight that grows from the centre when focused
    ThemeCut {
        id: cutFrame
        visible: !bg.inked
        key: "field"
        fill: Colors.surfaceWell
        stroke: bg.error ? Colors.danger : Colors.alpha(Colors.frame, bg.focused ? 0.75 : bg.hovered ? 0.45 : 0.32)
    }

    Rectangle {
        visible: bg.inked
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1.5
        color: bg.error ? Colors.danger : Colors.alpha(bg.ink, bg.focused ? 1 : 0.8)
    }
    Rectangle {
        visible: !bg.themed && !bg.inked
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.space.s1
        anchors.horizontalCenter: parent.horizontalCenter
        height: 1.5
        radius: 1
        width: bg.focused ? parent.width - parent.radius * 2 : 0
        color: bg.error ? Colors.danger : Colors.fade(0.14)
        Behavior on width { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    }
}
