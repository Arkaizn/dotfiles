import QtQuick
import qs.services
import "../Ease.js" as Ease

// Tokyo Ghoul (520 ms): a black sheet with a thin red lower edge drops over the
// screen (0–50 %, fast in), the old look is gone behind it, and it thins out to
// nothing (50–100 %). Approved: kit/motion-themes.js → ghoul, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real edge: Math.max(2, Math.round(3 * height / 720))

    ShaderEffect { anchors.fill: parent; property var source: k.tex; visible: k.p < 0.5 }
    Rectangle {
        width: k.width; height: k.height + k.edge
        y: k.p < 0.5 ? -height * (1 - Ease.bezier(0.7, 0, 0.84, 0, Ease.seg(k.p, 0, 0.5))) : 0
        opacity: k.p < 0.5 ? 1 : 1 - Ease.easeOut(Ease.seg(k.p, 0.5, 1))
        color: k.colors.background ?? "#050505"
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: k.edge; color: k.colors.decoration ?? "#c1121f" }
    }
}
