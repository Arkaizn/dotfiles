import QtQuick
import QtQuick.Shapes
import qs.components
import qs.services
import "../outline.js" as Outline

// popups.frame / dialogs.frame = "rails" (ORV v10, TH-D13): a system window. Cut outline (shape.cuts.window)
// with the window fill (windowTop → windowBottom), the double rail in the line colour (gold on a host
// with `systemGold: true`, e.g. the polkit dialog), and its ornaments outside the frame: a diamond off each
// corner, a chevron across the top rail, a ring node on the bottom rail. The host drops its own fill and
// border while this frame is on. Not drawn (listed in ORV_V10.md): the halo, the inner glow, the title divider.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property real cut: Math.min((Looks.parts.shape?.cuts ?? {}).window ?? 14, width / 4, height / 4)
    readonly property var corners: { const k = { cut: root.cut }; return { tl: k, tr: k, br: k, bl: k } }
    readonly property bool gold: host?.systemGold === true
    readonly property color line: gold ? Colors.gold : Colors.frame

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.height
                GradientStop { position: 0; color: Colors.windowTop }
                GradientStop { position: 1; color: Colors.windowBottom }
            }
            PathSvg { path: Outline.shaped(root.width, root.height, root.corners, 0, false, 0) }
        }
    }
    RailFrame { anchors.fill: parent; corners: root.corners; line: root.line; lineAlt: Colors.alpha(root.line, 0.5) }

    // ornaments outside the frame
    Repeater {
        model: ["tl", "tr", "br", "bl"]
        Rectangle {
            required property string modelData
            width: 7; height: 7; rotation: 45
            color: root.line
            x: (modelData === "tl" || modelData === "bl" ? -3 : root.width + 3) - width / 2
            y: (modelData === "tl" || modelData === "tr" ? -3 : root.height + 3) - height / 2
        }
    }
    Item {
        width: 44; height: 16
        x: root.width / 2 - 22; y: -7
        Rectangle { x: 9; y: 4; width: 26; height: 8; color: Colors.alpha(Colors.background, 1) }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath { fillColor: "transparent"; strokeColor: root.line; strokeWidth: 1.3; capStyle: ShapePath.RoundCap
                        PathSvg { path: "M 12 2 L 22 11 L 32 2 M 16 2 L 22 7.5 L 28 2" } }
        }
        Rectangle { x: 22 - 1.6; y: 13.4 - 1.6; width: 3.2; height: 3.2; radius: 1.6; color: root.line }
    }
    Item {
        width: 30; height: 14
        x: root.width / 2 - 15; y: root.height - 14 + 6
        Rectangle { x: 7; y: 2; width: 16; height: 8; color: Colors.alpha(Colors.background, 1) }
        Rectangle { x: 10; y: 2; width: 10; height: 10; radius: 5; color: Colors.alpha(Colors.background, 1); border.width: 1.2; border.color: root.line }
        Rectangle { x: 15 - 1.7; y: 7 - 1.7; width: 3.4; height: 3.4; radius: 1.7; color: root.line }
    }
}
