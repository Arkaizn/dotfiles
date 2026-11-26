import QtQuick
import qs.services
import "../Ease.js" as Ease

// Attack on Titan (560 ms): a parchment sheet is drawn across from the left, the
// old look is gone behind it (from 300 ms), and it fades like settling dust.
// Approved: kit/motion-themes.js → aot, demo 0 (one easing over the whole run).
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real g: Ease.bezier(0.3, 0.6, 0.3, 1, p)
    readonly property real sheetW: width * 1400 / 1280

    ShaderEffect { anchors.fill: parent; property var source: k.tex; visible: k.p < 300 / 560 }
    Rectangle {
        width: k.sheetW; height: k.height
        x: Ease.keys([[0, -k.sheetW], [0.54, -k.width * 60 / 1280], [1, 0]], k.g)
        opacity: Ease.keys([[0, 1], [0.54, 1], [1, 0]], k.g)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: k.colors.paperLow ?? "#d6c59c" }
            GradientStop { position: 0.7; color: k.colors.paper ?? "#eadfc2" }
            GradientStop { position: 1; color: Colors.alpha(Qt.color(k.colors.paper ?? "#eadfc2"), 0) }
        }
    }
}
