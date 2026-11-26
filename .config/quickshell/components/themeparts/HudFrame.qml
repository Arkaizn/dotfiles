import QtQuick
import QtQuick.Shapes
import qs.services

// popups.frame / dialogs.frame = "hud" (Cyberpunk Edgerunners, cyber/v1 → v2; kit: hudFrame): a HUD frame.
// Top-left and bottom-right corners chamfered (14 px), a 1.5 px line in the accent (neon yellow), the
// background inside, a 3 px accent bar down the left side; a dialog host may name a small tag
// (`frameTag`, e.g. "KEYRING") shown at the bottom right. The host goes transparent (ThemeParts.LOOKS).
// The neon glow around it comes with the effects stage.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property color line: Colors.accent
    readonly property real cut: Math.min(14, width / 4, height / 4)
    function chamfer(w, h, c, i) {
        const ci = Math.max(0, c - i * (2 - Math.SQRT2))
        return "M " + (i + ci) + " " + i + " L " + (w - i) + " " + i + " L " + (w - i) + " " + (h - i - ci)
             + " L " + (w - i - ci) + " " + (h - i) + " L " + i + " " + (h - i) + " L " + i + " " + (i + ci) + " Z"
    }

    Shape {
        anchors.fill: parent
        visible: root.width > 0 && root.height > 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: "transparent"; fillColor: Colors.alpha(Colors.background, 1)
                    PathSvg { path: root.chamfer(root.width, root.height, root.cut, 0) } }
        ShapePath { fillColor: "transparent"; strokeColor: root.line; strokeWidth: 1.5; joinStyle: ShapePath.MiterJoin
                    PathSvg { path: root.chamfer(root.width, root.height, root.cut, 0.75) } }
    }
    Rectangle {
        x: 1.5; y: 20
        width: 3; height: Math.max(0, root.height - 30)
        color: root.line
    }
    Text {
        visible: text !== ""
        text: root.host?.frameTag ?? ""
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 20; bottomMargin: 3 }
        color: Colors.alpha(root.line, 0.7)
        font { family: Properties.fontFamily; pixelSize: Tokens.font.micro - 2; letterSpacing: 1.6 }
    }
}
