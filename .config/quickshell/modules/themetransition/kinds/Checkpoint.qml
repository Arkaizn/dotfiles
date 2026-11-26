import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.services
import "../Ease.js" as Ease

// Re:Zero (900 ms): return to the checkpoint. Approved: kit/motion-rezero.js (v3).
//   0–240 ms   the old look drains of colour and darkens; a violet-black shadow
//              closes in from every edge, its rim reaching inward in fingers
//   240–460    black: the rewind mark turns back and collapses into a point
//   460        hard cut: the new look is simply there; a lilac-white flash fades
// Deviation: the demo also settles the new look from 103.5 % and slides a blue and
// a pink after-image of the bar back into it; an overlay can't move or copy the
// live new look, so those two are left out.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real b: 240 / 900               // black
    readonly property real c: 460 / 900               // the cut
    readonly property real drain: Ease.bezier(0.4, 0, 0.6, 1, Ease.seg(p, 0, b))
    // the shadow's clear centre, as a fraction of the ellipse (62 % × 70 % of the screen)
    readonly property real rbd: p < 0.04 ? Ease.mix(0.70, 0.62, p / 0.04)
                              : Ease.mix(0.62, -0.30, Ease.bezier(0.55, 0, 0.8, 0.4, Ease.seg(p, 0.04, b + 0.02)))
    readonly property real shade: p < c ? Math.min(1, p / 0.04) : 0
    readonly property color dark: k.colors.background ? Qt.darker(k.colors.background, 3) : "#04020b"
    readonly property color mark: k.colors.accent ?? "#c9bbff"

    // the old look, drained and darkened (brightness .45 = a 55 % black wash)
    Item {
        anchors.fill: parent
        visible: k.p < k.c
        MultiEffect { anchors.fill: parent; source: k.tex; saturation: -k.drain }
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.55 * k.drain }
    }
    // the shadow closing in: a radial gradient, drawn as a circle and squashed to the ellipse
    Item {
        id: shadowBox
        anchors.fill: parent
        visible: k.shade > 0
        opacity: k.shade
        readonly property real rx: width * 0.62
        readonly property real squash: height * 0.70 / rx
        Shape {
            width: shadowBox.width
            height: shadowBox.height / shadowBox.squash + 2
            y: (shadowBox.height - height) / 2
            transform: Scale { origin.y: shadowBox.height / shadowBox.squash / 2; yScale: shadowBox.squash }
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: shadowBox.width / 2; centerY: shadowBox.height / shadowBox.squash / 2
                    focalX: centerX; focalY: centerY
                    centerRadius: shadowBox.rx
                    GradientStop { position: Math.max(0, Math.min(0.97, k.rbd)); color: "transparent" }
                    GradientStop { position: Math.max(0.01, Math.min(0.98, k.rbd + 0.14)); color: Colors.alpha(k.dark, 0.92) }
                    GradientStop { position: Math.max(0.02, Math.min(1, k.rbd + 0.30)); color: k.dark }
                }
                PathRectangle { width: shadowBox.width; height: shadowBox.height / shadowBox.squash + 2 }
            }
            // the fingers: dark spikes reaching inward from the rim
            ShapePath {
                strokeColor: "transparent"
                fillColor: Colors.alpha(k.dark, 0.9)
                PathSvg { path: fingers.d }
            }
        }
        QtObject {
            id: fingers
            // 44 spikes around the rim, turning back 6° on the way in
            readonly property string d: {
                const r = shadowBox.rx, cx = shadowBox.width / 2, cy = shadowBox.height / shadowBox.squash / 2
                const rim = Math.max(0.05, k.rbd + 0.12), turn = -6 * Ease.seg(k.p, 0.04, k.b + 0.02)
                let s = ""
                for (let i = 0; i < 44; i++) {
                    const a = (i * 360 / 44 + 7 + turn + (i % 3) * 2.3) * Math.PI / 180
                    const len = 0.06 + 0.05 * ((i * 7) % 5) / 4, w = 0.035
                    const p0 = [cx + Math.cos(a - w) * r * rim, cy + Math.sin(a - w) * r * rim]
                    const p1 = [cx + Math.cos(a) * r * (rim - len), cy + Math.sin(a) * r * (rim - len)]
                    const p2 = [cx + Math.cos(a + w) * r * rim, cy + Math.sin(a + w) * r * rim]
                    s += "M" + p0[0] + " " + p0[1] + " L" + p1[0] + " " + p1[1] + " L" + p2[0] + " " + p2[1] + " Z "
                }
                return s
            }
        }
    }
    // black from 23 % to the cut
    Rectangle {
        anchors.fill: parent
        color: k.dark
        opacity: k.p < k.c ? Ease.seg(k.p, k.b - 0.04, k.b + 0.02) : 0
    }
    // the rewind mark: turns back and collapses into a point at the cut
    Shape {
        id: markShape
        readonly property real s: k.height * 150 / 720 / 100      // the demo's 150 px mark, in a 100 unit box
        width: 100; height: 100
        x: (k.width - width) / 2; y: (k.height - height) / 2
        visible: k.p > k.b && k.p < k.c
        opacity: Ease.seg(k.p, k.b, k.b + 0.05) * (k.p < k.c - 0.06 ? 1 : 1 - Ease.seg(k.p, k.c - 0.06, k.c))
        rotation: k.p < k.b + 0.05 ? -40 * Ease.bezier(0.3, 0.1, 0.2, 1, Ease.seg(k.p, k.b, k.b + 0.05))
                : k.p < k.c - 0.06 ? Ease.mix(-40, -300, Ease.bezier(0.6, 0, 0.9, 0.5, Ease.seg(k.p, k.b + 0.05, k.c - 0.06)))
                : Ease.mix(-300, -330, Ease.seg(k.p, k.c - 0.06, k.c))
        scale: s * (k.p < k.b + 0.05 ? Ease.mix(0.8, 1, Ease.seg(k.p, k.b, k.b + 0.05)) : 1 - Ease.seg(k.p, k.c - 0.06, k.c))
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Colors.alpha(Qt.color(k.mark), 0.25); strokeWidth: 1.5; fillColor: "transparent"
            PathAngleArc { centerX: 50; centerY: 50; radiusX: 46; radiusY: 46; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeColor: k.mark; strokeWidth: 5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M50 14 A36 36 0 1 1 18 34 M6 22 L20 36 L30 18" }
        }
        ShapePath {
            strokeColor: k.mark; strokeWidth: 4; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathSvg { path: "M50 30 L50 52 L64 60" }
        }
    }
    // after the cut: a lilac-white flash (radial, white in the middle) fades over the new look
    Shape {
        anchors.fill: parent
        readonly property real o: k.p < k.c ? 0 : 0.62 * (1 - Ease.bezier(0.2, 0.6, 0.3, 1, Ease.seg(k.p, k.c, 0.86)))
        visible: o > 0
        opacity: o
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: k.width / 2; centerY: k.height / 2; focalX: centerX; focalY: centerY
                centerRadius: Math.hypot(k.width, k.height) * 0.5
                GradientStop { position: 0; color: k.colors.ink ?? "#fbf8ff" }
                GradientStop { position: 0.6; color: Qt.lighter(k.mark, 1.15) }
                GradientStop { position: 1; color: k.mark }
            }
            PathRectangle { width: k.width; height: k.height }
        }
    }
}
