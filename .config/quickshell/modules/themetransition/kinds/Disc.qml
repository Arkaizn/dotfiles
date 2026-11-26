import QtQuick
import qs.services
import "../Ease.js" as Ease

// Sword Art Online (480 ms): a white disc opens from the centre like a menu
// (0–54 %), the old look is gone under it, and it fades to the new desktop.
// Approved: kit/motion-themes.js → sao, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real g: Ease.std(p)

    ShaderEffect { anchors.fill: parent; property var source: k.tex; visible: k.p < 260 / 480 }
    Rectangle {
        readonly property real d: k.height * 600 / 720
        width: d; height: d; radius: d / 2
        x: (k.width - d) / 2; y: (k.height - d) / 2
        scale: Ease.keys([[0, 0], [0.54, 2.6], [1, 2.6]], k.g)
        opacity: Ease.keys([[0, 1], [0.54, 1], [1, 0]], k.g)
        color: k.colors.background ?? "#ffffff"
    }
}
