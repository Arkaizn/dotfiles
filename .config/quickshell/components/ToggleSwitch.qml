import QtQuick
import QtQuick.Shapes
import qs.services
import "outline.js" as Outline

// On/off switch in the button style (ButtonGradient track, light knob).
// Tab / Space / Enter, focus ring and screen-reader state come from Pressable.
//
//   ToggleSwitch { checked: x; accessibleName: "Wi-Fi"; onToggled: v => x = v }
//
// It doesn't flip itself: `toggled(value)` asks, the owner sets `checked`
// (bound to the real state, so a refused change springs back).
Pressable {
    id: root

    property bool checked: false
    signal toggled(bool value)

    squash: false          // the knob stretches on its way, the track holds still
    implicitWidth: 44
    implicitHeight: 24
    accessibleRole: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    focusRadius: height / 2
    onClicked: root.toggled(!root.checked)
    // a theme's diamond toggle (ORV v10: shape.toggle "diamond"): cut track, rotated-square knob
    readonly property bool diamond: (Properties.themeShape ?? {}).toggle === "diamond"
    // rect (Cyberpunk, Ghoul) / lean (Bleach): a square-cornered or leaning track, a square knob, on = accent fill
    readonly property string shapeKind: (Properties.themeShape ?? {}).toggle ?? ""
    readonly property bool boxy: shapeKind === "rect" || shapeKind === "lean"

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        border.width: root.diamond || root.boxy ? 0 : Tokens.border.control
        border.color: Colors.line(root.checked || root.hovered ? 0.28 : 0.16)
        gradient: ButtonGradient { hovered: root.checked || root.hovered; clear: root.diamond || root.boxy }
        Loader {
            anchors.fill: parent
            active: root.boxy
            sourceComponent: Shape {
                id: tshape
                readonly property string p: root.shapeKind === "lean" ? Outline.shaped(width, height, null, 0.5, false, 5)
                                                                      : Outline.shaped(width, height, { tl: 0, tr: 0, br: 0, bl: 0 }, 0.5, false, 0)
                ShapePath {
                    fillColor: root.checked ? Colors.accent : Colors.fade(0.08)
                    strokeColor: root.checked ? Colors.accent : Colors.line(root.hovered ? 0.4 : 0.22)
                    strokeWidth: 1
                    PathSvg { path: tshape.p }
                }
            }
        }
        ThemeCut {
            key: "toggle"
            fill: root.checked ? Colors.alpha(Colors.frame, 0.26) : "#4d000000"
            stroke: root.checked ? Colors.frame : Colors.alpha(Colors.frame, root.hovered ? 0.7 : 0.45)
        }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }

        // tint when on
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Colors.accent
            opacity: root.checked && !root.diamond && !root.boxy ? 0.35 : 0
            Behavior on opacity { NumberAnimation { duration: Anim.normal } }
        }
    }

    Rectangle {
        id: knob
        width: root.diamond ? 10 : parent.height - 8
        height: width
        radius: root.diamond || root.boxy ? 0 : width / 2
        rotation: root.diamond ? 45 : 0
        anchors.verticalCenter: parent.verticalCenter
        x: root.diamond ? (root.checked ? root.width - width - 8 : 8) : root.checked ? root.width - width - 4 : 4
        color: root.boxy && root.checked ? Colors.accentText : root.checked ? Colors.ink : Colors.fade(root.diamond ? 0.42 : 0.55)
        scale: root.pressed ? 0.85 : 1
        // squash and stretch: the knob stretches on its way across and settles (not the turned diamond)
        transform: Scale { id: knobStretch; origin.x: knob.width / 2; origin.y: knob.height / 2 }
        Connections {
            target: root
            function onCheckedChanged() { if (Anim.squash > 0 && !root.diamond && root.visible) knobMove.restart() }
        }
        SequentialAnimation {
            id: knobMove
            ParallelAnimation {
                NumberAnimation { target: knobStretch; property: "xScale"; to: 1 + 0.6 * Anim.squash; duration: Anim.squashMove * 0.45; easing.type: Anim.standard }
                NumberAnimation { target: knobStretch; property: "yScale"; to: 1 - 0.3 * Anim.squash; duration: Anim.squashMove * 0.45; easing.type: Anim.standard }
            }
            ParallelAnimation {
                NumberAnimation { target: knobStretch; property: "xScale"; to: 1 - 0.1 * Anim.squash; duration: Anim.squashMove * 0.35; easing.type: Anim.loop }
                NumberAnimation { target: knobStretch; property: "yScale"; to: 1 + 0.1 * Anim.squash; duration: Anim.squashMove * 0.35; easing.type: Anim.loop }
            }
            ParallelAnimation {
                NumberAnimation { target: knobStretch; property: "xScale"; to: 1; duration: Anim.squashMove * 0.2; easing.type: Anim.loop }
                NumberAnimation { target: knobStretch; property: "yScale"; to: 1; duration: Anim.squashMove * 0.2; easing.type: Anim.loop }
            }
        }
        Behavior on x { NumberAnimation { duration: Anim.squash > 0 ? Anim.squashMove : Anim.normal; easing.type: Anim.standard } }
        Behavior on color { ColorAnimation { duration: Anim.normal } }
        Behavior on scale { NumberAnimation { duration: Anim.fast } }
    }
}
