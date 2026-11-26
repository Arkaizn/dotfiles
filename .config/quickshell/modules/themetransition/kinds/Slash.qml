import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.services
import "../Ease.js" as Ease

// Bleach (420 ms): a white line cuts the screen along the slash angle (0–33 %),
// the two halves of the old look slide apart along it (38–90 %) and the new theme
// is underneath. Approved: kit/motion-themes.js → bleach, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    // the cut: from 62 % along the top to 38 % along the bottom
    readonly property real tx: width * 0.62
    readonly property real bx: width * 0.38
    readonly property real apart: Ease.bezier(0.7, 0, 0.9, 0.4, Ease.seg(p, 160 / 420, 380 / 420))

    Repeater {
        model: [-1, 1]
        Item {
            id: halfItem
            required property int modelData
            width: k.width; height: k.height
            x: modelData * 0.7 * k.width * k.apart
            y: -modelData * 0.23 * k.height * k.apart
            visible: k.apart < 1
            ShaderEffect { id: half; anchors.fill: parent; property var source: k.tex; visible: false; layer.enabled: true }
            Item {
                id: halfMask
                anchors.fill: parent; visible: false; layer.enabled: true
                Shape {
                    anchors.fill: parent
                    ShapePath {
                        fillColor: "#ffffff"; strokeColor: "transparent"
                        startX: halfItem.modelData < 0 ? 0 : k.tx; startY: 0
                        PathLine { x: halfItem.modelData < 0 ? k.tx : k.width; y: 0 }
                        PathLine { x: halfItem.modelData < 0 ? k.bx : k.width; y: k.height }
                        PathLine { x: halfItem.modelData < 0 ? 0 : k.bx; y: k.height }
                    }
                }
            }
            MultiEffect { anchors.fill: parent; source: half; maskEnabled: true; maskSource: halfMask }
        }
    }
    // the line, with a glow, drawn down along the cut
    Rectangle {
        readonly property real len: Math.hypot(k.tx - k.bx, k.height)
        x: k.tx - width / 2; y: 0
        width: Math.max(3, Math.round(5 * k.height / 720))
        height: len * Ease.seg(k.p, 0, 0.33)
        transformOrigin: Item.Top
        rotation: Math.atan2(k.tx - k.bx, k.height) * 180 / Math.PI
        opacity: 1 - Ease.seg(k.p, 0.33, 1)
        color: k.colors.ink ?? "#ffffff"
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: k.colors.ink ?? "#ffffff"; shadowBlur: 1; shadowOpacity: 0.7; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
    }
}
