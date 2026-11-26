import QtQuick
import QtQuick.Shapes
import qs.services
import "outline.js" as Outline

// A theme's button shape (shape.buttonEdge; values through Properties.themeShape, so the greeter can share it):
//   ticks    ORV v10: a cut outline drawn dim, the cut plus a tick beside it bright, a faint gradient;
//            keyboard focus turns the edge gold (no separate ring)
//   chamfer  Cyberpunk: top-left and bottom-right cut, a 1 px line in the accent, the theme's button colours
//   lean     Bleach: a parallelogram in the theme's button colours, a line only on keyboard focus
// Hosts (ButtonBackground, QuickTile) draw their own look while `on` is false (Blur, every other theme).
//   kind      "button" / "small" / "tile" / "strip" (a strip: the one frame round a row of flat icon buttons)
//   variant   "default" / "primary" / "danger"
//   wanted    false: off even with the theme (a flat button inside a strip)
Item {
    id: root
    property string kind: "button"
    property string variant: "default"
    property bool hovered: false
    property bool pressed: false
    property bool focused: false
    property bool wanted: true

    readonly property var shape: Properties.themeShape ?? {}
    readonly property string style: shape.buttonEdge ?? ""
    readonly property bool on: wanted && (style === "ticks" || style === "chamfer" || style === "lean")
    readonly property real cut: Math.max(0, Math.min((shape.buttonCuts ?? {})[kind] ?? 6, width / 3, height / 3))
    readonly property real tick: (shape.buttonTicks ?? {})[kind] ?? 6
    readonly property real lean: Math.min(shape.buttonLean ?? 6, width / 4)
    readonly property bool primary: variant === "primary"
    // ticks
    readonly property real lineA: primary ? 0.80 : hovered ? 0.70 : 0.38
    readonly property color line: focused ? Colors.gold : Colors.alpha(Colors.frame, lineA)
    readonly property color bright: focused ? Colors.gold
                                  : variant === "danger" ? Colors.alpha(Colors.danger, 0.80)
                                  : primary || hovered ? Colors.ink : Colors.alpha(Colors.frame, 0.95)
    readonly property real topA: kind === "strip" ? 0 : primary ? 0.24 : hovered ? 0.20 : 0.11
    readonly property real botA: kind === "strip" ? 0 : primary ? 0.10 : hovered ? 0.07 : 0.03
    // chamfer / lean: the theme's button colours; `solid` = a state whose text takes onButton / onPrimary
    readonly property bool solid: style !== "ticks" && kind !== "strip" && (pressed || hovered || primary)
    readonly property color fill: kind === "strip" ? "#47000000"
                                : pressed && Colors.hasRole("buttonPressed") ? Colors.buttonPressed
                                : primary ? Colors.primary
                                : hovered ? Colors.buttonHover : Colors.button
    readonly property color edgeLine: style === "lean" ? (focused ? Colors.accent : "transparent")
                                    : variant === "danger" && !solid ? Colors.danger : Colors.accent

    anchors.fill: parent
    Loader {
        anchors.fill: parent
        active: root.on && root.width > 0 && root.height > 0
        sourceComponent: Shape {
            id: s
            // default renderer: crisp 1 px lines on small buttons
            readonly property real i: 0.5
            readonly property var corners: {
                const k = { cut: root.cut }
                return root.style === "chamfer" && root.kind !== "strip" ? { tl: k, tr: 0, br: k, bl: 0 } : { tl: k, tr: k, br: k, bl: k }
            }
            readonly property string outline: root.style === "lean" ? Outline.shaped(root.width, root.height, null, i, false, root.lean)
                                                                   : Outline.shaped(root.width, root.height, corners, i, false, 0)
            // the bright cut and the ticks next to it, at every corner (ticks only)
            readonly property string ticks: {
                if (root.style !== "ticks") return ""
                const w = root.width, h = root.height, c = root.cut, t = root.tick, a = i, b = w - i, e = h - i
                const seg = (x0, y0, x1, y1) => `M ${x0} ${y0} L ${x1} ${y1} `
                return seg(a, c + t, a, c) + seg(a, c, c, a) + seg(c, a, c + t, a)
                     + seg(w - c - t, a, w - c, a) + seg(w - c, a, b, c) + seg(b, c, b, c + t)
                     + seg(b, h - c - t, b, h - c) + seg(b, h - c, w - c, e) + seg(w - c, e, w - c - t, e)
                     + seg(c + t, e, c, e) + seg(c, e, a, h - c) + seg(a, h - c, a, h - c - t)
            }
            ShapePath { strokeColor: "transparent"; fillColor: root.style === "ticks" ? (root.kind === "strip" ? "#47000000" : "#40000000") : root.fill; PathSvg { path: s.outline } }
            ShapePath {
                strokeColor: "transparent"
                fillColor: "transparent"
                fillGradient: root.style === "ticks" ? s.grad : null
                PathSvg { path: s.outline }
            }
            readonly property LinearGradient grad: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.height
                GradientStop { position: 0; color: Colors.alpha(Colors.frame, root.topA) }
                GradientStop { position: 1; color: Colors.alpha(Colors.frame, root.botA) }
            }
            ShapePath { fillColor: "transparent"; strokeColor: root.style === "ticks" ? root.line : root.edgeLine; strokeWidth: 1; PathSvg { path: s.outline } }
            ShapePath { fillColor: "transparent"; strokeColor: root.bright; strokeWidth: 1; capStyle: ShapePath.FlatCap; PathSvg { path: s.ticks } }
        }
    }
}
