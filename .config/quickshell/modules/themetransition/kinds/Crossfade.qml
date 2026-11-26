import QtQuick
import "../Ease.js" as Ease

// Blur's theme switch and every theme's fallback: the old look fades out over the
// new one (600 ms, ease-in-out). Approved: kit/motion-themes.js → blur, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0

    ShaderEffect { anchors.fill: parent; property var source: k.tex; opacity: 1 - Ease.inOut(k.p) }
}
