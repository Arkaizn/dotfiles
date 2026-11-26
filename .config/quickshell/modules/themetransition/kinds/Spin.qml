import QtQuick
import QtQuick.Shapes
import qs.services
import "../Ease.js" as Ease

// Ninjago (520 ms): a gold brush ring grows from the centre while turning once;
// inside it the new theme shows as the old look fades (0–420 ms).
// Approved: kit/motion-themes.js → ninjago, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real g: Ease.bezier(0.3, 0.1, 0.3, 1, p)

    ShaderEffect { anchors.fill: parent; property var source: k.tex; opacity: 1 - Ease.std(Ease.seg(k.p, 0, 420 / 520)) }
    Shape {
        id: ring
        readonly property real d: k.height * 600 / 720
        readonly property real w: k.height * 10 / 720
        width: d; height: d
        x: (k.width - d) / 2; y: (k.height - d) / 2
        scale: Ease.keys([[0, 0], [0.85, 2.8], [1, 3]], k.g)
        rotation: Ease.keys([[0, 0], [0.85, 360], [1, 380]], k.g)
        opacity: Ease.keys([[0, 1], [0.85, 1], [1, 0]], k.g)
        preferredRendererType: Shape.CurveRenderer
        // a three-quarter ring: the right quarter left open, like the demo's transparent right border
        ShapePath {
            strokeColor: k.colors.gold ?? "#e8b53a"
            strokeWidth: ring.w
            fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            PathAngleArc {
                centerX: ring.d / 2; centerY: ring.d / 2
                radiusX: (ring.d - ring.w) / 2; radiusY: radiusX
                startAngle: 45; sweepAngle: 270
            }
        }
    }
}
