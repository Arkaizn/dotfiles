import QtQuick
import QtQuick.Effects
import qs.services
import "../Ease.js" as Ease

// Spider-Man (480 ms): a white line shoots across the screen (0–25 %) and the new
// look comes in along it from the left, landing with one small overshoot.
// Approved: kit/motion-themes.js → spider, demo 0. Deviation: an overlay can't move
// the live new look, so its edge sweeps in instead (the old look is cut away from
// the left on the same curve); the line and the timing are the demo's.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    // the new look's left offset in the demo: -100 % → (25 %) -100 % → (85 %) +1.5 % → 0
    readonly property real edge: Ease.keys([[0, -1], [0.25, -1], [0.85, 0.015], [1, 0]], Ease.bezier(0.3, 0.8, 0.3, 1, p))

    Item {
        x: Math.max(0, k.width * (1 + k.edge))
        width: k.width - x; height: k.height
        clip: true
        ShaderEffect { x: -parent.x; width: k.width; height: k.height; property var source: k.tex }
    }
    Rectangle {
        y: k.height * 356 / 720
        width: k.width * Ease.seg(k.p, 0, 0.25)
        height: Math.max(2, Math.round(3 * k.height / 720))
        opacity: 1 - Ease.seg(k.p, 0.8, 1)
        color: k.colors.ink ?? "#ffffff"
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: k.colors.ink ?? "#ffffff"; shadowBlur: 0.5; shadowOpacity: 0.8; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
    }
}
