import QtQuick
import QtQuick.Shapes
import qs.services

// The active-workspace marker and the switch motion of a theme (Phase 5 stage 3; shape.workspaceMarker,
// motion.workspace, motion.durations.workspace → Anim.workspace). One item under the bar's workspace
// numbers (WorkspacesNiri / WorkspacesHyprland), following `target` (the active number's cell):
//   rule     a line under the number (ORV: 1.5 px in `frame`, Roman; Ghoul: 2 px red)
//   block    a filled block behind the number (Cyberpunk: yellow, dark digit; the others dim yellow)
//   disc     a round marker (SAO: orange, dark digit; Spider: gold with a dark rim)
//   diamond  a turned square in the accent with a light trim ring (Ninjago), dark digit
//   frame    a thin rounded frame around the number (AoT)
//   glow     a soft light behind the number (Re:Zero)
//   tint     no shape: the active number in the accent (Bleach)
// Motions: slide / glide / glow (move), hop (small arc up), swing (shallow arc, one overshoot), spin (the
// diamond turns once, a ring fades behind it), flicker (two hard steps, one blink), light (the new number
// lights up in `frame`), cut (a thin white slash crosses the button once). Reduce motion: jumps.
// Blur (no marker) creates nothing and leaves the numbers as they were.
Item {
    id: m

    property Item target: null          // the active cell; its parent is the numbers' Grid, a sibling of this
    property real labelWidth: 0         // the active number's text size
    property real labelHeight: 0
    property bool roman: false

    readonly property string style: (Looks.parts.shape ?? {}).workspaceMarker ?? ""
    readonly property string motion: (Looks.parts.motion ?? {}).workspace ?? ""
    readonly property bool on: ["rule", "block", "disc", "diamond", "frame", "glow", "tint"].includes(style)

    // for the cells: the active number sits on a filled marker (dark digit, bold, 2 px larger)
    readonly property bool filled: on && ["block", "disc", "diamond"].includes(style)
    readonly property int minCell: !on ? 0 : style === "disc" || style === "diamond" ? 28 : style === "block" ? 24 : 0
    readonly property color discFill: Colors.role("primary", Colors.accent)
    readonly property color discRim: Colors.role("line", "transparent")
    // `cell`: the number's cell. Under a moving filled marker the dark digit goes with the marker: the old
    // cell keeps it for the first half of the move, the new one takes it at the half.
    function labelColor(base, cell) {
        if (!on) return base
        const active = cell === target
        const under = !filled ? active : active ? t >= 0.5 : cell === prevTarget && t < 0.5
        if (under) {
            if (style === "disc") return Colors.role("onPrimary", Colors.accentText)
            if (style === "block") return Colors.role("onPrimary", Colors.accentText)
            if (style === "diamond") return Colors.background
            if (style === "tint") return Colors.accent
            if (motion === "light" && flash > 0) return Qt.tint(base, Colors.alpha(Colors.frame, flash))
            return base
        }
        return style === "block" ? Colors.alpha(Colors.accent, 0.9) : base
    }
    property real flash: 0              // light: 1 → 0 on the new number

    // where the marker is: from the old cell to the new one along `t` (eased by the motion)
    readonly property real toX: target && target.parent ? target.parent.x + target.x + target.width / 2 : 0
    readonly property real toY: target && target.parent ? target.parent.y + target.y + target.height / 2 : 0
    property real fromX: 0
    property real fromY: 0
    property real t: 1
    readonly property real cx: fromX + (toX - fromX) * t
    readonly property real cy: fromY + (toY - fromY) * t
    readonly property real arc: Math.sin(Math.PI * Math.max(0, Math.min(1, t)))
    readonly property real lift: motion === "hop" ? -4 * arc : motion === "swing" ? 3 * arc : 0
    property real blink: 1              // flicker: one dark frame
    property bool placed: false
    property Item prevTarget: null       // the cell the marker comes from
    property Item lastTarget: null
    // where the marker last was while it had a cell (a cell can be destroyed under it: Hyprland rebuilds
    // every cell on any workspace change, niri drops a removed one); `cx` without a target means nothing
    property var lastKey: undefined      // the workspace (`wsKey` of the cell) the marker is on
    property real restX: 0
    property real restY: 0
    onCxChanged: if (target) restX = cx
    onCyChanged: if (target) restY = cy

    onTargetChanged: {
        if (!target) return
        // the same workspace in a new cell (a rebuild, not a switch): no motion
        const same = target.wsKey !== undefined && target.wsKey === lastKey
        lastKey = target.wsKey
        prevTarget = lastTarget; lastTarget = target
        cut.stop(); move.stop(); flicker.stop(); lightUp.stop(); ring.stop()
        if (!placed || !on || same || Anim.workspace <= 0) {
            t = 1; placed = true; flash = 0; blink = 1
            return
        }
        fromX = restX; fromY = restY
        if (motion === "flicker") { flicker.restart(); return }
        if (motion === "light") { t = 1; lightUp.restart(); return }
        if (motion === "cut") { t = 1; cut.restart(); return }
        t = 0
        move.easing.type = motion === "swing" ? Easing.OutBack : motion === "hop" || motion === "glow" ? Easing.InOutSine
                         : motion === "spin" ? Easing.InOutCubic : Anim.standard
        move.restart()
        if (motion === "spin") ring.restart()
    }
    NumberAnimation { id: move; target: m; property: "t"; from: 0; to: 1; duration: Anim.workspace; easing.overshoot: 1.2 }
    SequentialAnimation {
        id: flicker
        PropertyAction { target: m; property: "t"; value: 0.5 }
        PauseAnimation { duration: Anim.workspace / 2 }
        PropertyAction { target: m; property: "blink"; value: 0 }
        PauseAnimation { duration: Anim.workspace / 4 }
        PropertyAction { target: m; property: "t"; value: 1 }
        PropertyAction { target: m; property: "blink"; value: 1 }
    }
    NumberAnimation { id: lightUp; target: m; property: "flash"; from: 1; to: 0; duration: Anim.workspace * 2; easing.type: Easing.InQuad }

    // ── the shapes ──
    Item {
        id: mark
        visible: m.on && m.target !== null && m.target.visible
        opacity: m.blink
        x: m.cx; y: m.cy + m.lift
        width: 0; height: 0

        // rule
        Rectangle {
            visible: m.style === "rule"
            x: -width / 2
            y: m.roman ? m.labelHeight / 2 - 2 : m.labelHeight / 2 + 3
            width: m.labelWidth + (m.roman ? 4 : 6)
            height: m.roman ? 1.5 : 2
            color: m.roman ? Colors.frame : Colors.role("frame", Colors.accent)
        }
        // block
        Rectangle {
            visible: m.style === "block"
            width: m.labelWidth + 12; height: Math.round(m.labelHeight + 2)
            x: -width / 2; y: -height / 2
            color: Colors.accent
        }
        // disc
        Rectangle {
            visible: m.style === "disc"
            width: 22; height: 22; radius: 11
            x: -11; y: -11
            color: m.discFill
            border.width: m.discRim.a > 0 ? 2 : 0
            border.color: m.discRim
        }
        // diamond (+ the spin's ring)
        Rectangle {
            visible: m.style === "diamond"
            width: 20; height: 20; radius: 3
            x: -10; y: -10
            rotation: 45 + (m.motion === "spin" && move.running ? 360 * m.t : 0)
            color: Colors.accent
            border.width: 1.5
            border.color: Qt.tint(Colors.role("trim", Colors.accent), Qt.rgba(1, 1, 1, 0.3))
        }
        Rectangle {
            id: ringShape
            visible: m.style === "diamond" && opacity > 0
            opacity: 0
            width: 30; height: 30; radius: 15
            x: -15; y: -15
            color: "transparent"
            border.width: 2
            border.color: Colors.role("gold", Colors.accent)
            NumberAnimation on scale { id: ringScale; running: false; from: 0.7; to: 1.4; duration: Anim.workspace * 1.4; easing.type: Anim.standard }
        }
        // frame
        Rectangle {
            visible: m.style === "frame"
            width: m.labelWidth + 12; height: m.labelHeight + 6; radius: 6
            x: -width / 2; y: -height / 2
            color: "transparent"
            border.width: 1.5
            border.color: Colors.accent
        }
        // glow: a soft radial light
        Shape {
            visible: m.style === "glow"
            width: 34; height: 30
            x: -17; y: -15
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: 17; centerY: 15; centerRadius: 16; focalX: 17; focalY: 15
                    GradientStop { position: 0; color: Colors.alpha(Colors.accent, 0.55) }
                    GradientStop { position: 0.55; color: Colors.alpha(Colors.accent, 0.22) }
                    GradientStop { position: 1; color: Colors.alpha(Colors.accent, 0) }
                }
                PathSvg { path: "M 1 15 A 16 14 0 1 0 33 15 A 16 14 0 1 0 1 15 Z" }
            }
        }
    }
    SequentialAnimation {
        id: ring
        PropertyAction { target: ringShape; property: "opacity"; value: 0.8 }
        ScriptAction { script: ringScale.restart() }
        NumberAnimation { target: ringShape; property: "opacity"; to: 0; duration: Anim.workspace * 1.4; easing.type: Easing.OutQuad }
    }

    // cut: a thin white slash crossing the whole button once, left to right
    Item {
        anchors.fill: parent
        clip: true
        visible: slash.opacity > 0
        Rectangle {
            id: slash
            opacity: 0
            width: 1.5; height: m.height * 1.6
            y: -m.height * 0.3
            rotation: 18
            color: Colors.ink
            property real p: 0
            x: -6 + (m.width + 12) * p
        }
    }
    SequentialAnimation {
        id: cut
        PropertyAction { target: slash; property: "p"; value: 0 }
        PropertyAction { target: slash; property: "opacity"; value: 1 }
        NumberAnimation { target: slash; property: "p"; to: 1; duration: Anim.workspace; easing.type: Easing.Linear }
        PropertyAction { target: slash; property: "opacity"; value: 0 }
    }
}
