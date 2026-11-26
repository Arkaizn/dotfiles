import QtQuick
import qs.services
import "../Ease.js" as Ease

// Cyberpunk (360 ms): the old look splits into shifted, tinted slices in hard
// steps (0–33 %), the screen blacks out for two frames (34–50 %) and the new look
// snaps in. Approved: kit/motion-themes.js → cyber, demo 0 (steps(6) on the slices).
// The demo's hue-rotate is a tint wash here (pink, then cyan).
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real q: Math.floor(p * 6) / 6           // steps(6, end)
    readonly property real sliceH: height / 6

    Repeater {
        model: [18, -30, 10, -14, 34, -8]
        Item {
            id: slice
            required property int index
            required property int modelData
            readonly property real off: modelData * k.width / 1280
            y: index * k.sliceH
            width: k.width; height: k.sliceH
            x: Ease.keys([[0, 0], [0.2, off], [0.33, -1.4 * off], [0.34, 0], [1, 0]], k.q)
            opacity: Ease.keys([[0, 1], [0.33, 1], [0.34, 0], [1, 0]], k.q)
            visible: opacity > 0
            clip: true
            ShaderEffect { y: -slice.y; width: k.width; height: k.height; property var source: k.tex }
            Rectangle {
                anchors.fill: parent
                color: k.q < 0.25 ? (k.colors.status ?? "#ff4fd8") : (k.colors.info ?? "#00e5ff")
                opacity: 0.32 * Ease.keys([[0, 0], [0.2, 1], [0.33, 1], [0.34, 0], [1, 0]], k.q)
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        color: k.colors.background ?? "#0b0b0d"
        opacity: Ease.keys([[0, 0], [0.33, 0], [0.34, 1], [0.5, 1], [0.52, 0], [1, 0]], k.p)
    }
}
