import QtQuick
import QtQuick.Shapes
import qs.services
import "outline.js" as Outline

// A control's cut frame from the theme (ORV v10, TH-D13: shape.cuts.field / tooltip / menu / toggle …):
// fill, a 1 px line, optionally an inner hairline. Put it inside the control's Rectangle; while `on` the
// Rectangle drops its own fill and border. Values come through Properties.themeShape (shapeLayer), so the
// greeter can share it; creates nothing without a cut for `key` (Blur, every theme but ORV).
Item {
    id: root
    property string key: "field"
    property color fill: "transparent"
    property color stroke: "transparent"
    property real strokeWidth: 1
    property color hairline: "transparent"     // 1 px, 3 px inside the line (menus)
    readonly property var shape: Properties.themeShape ?? {}
    readonly property real cut: Math.max(0, Math.min((shape.cuts ?? {})[key] ?? 0, width / 3, height / 3))
    readonly property bool on: ((shape.cuts ?? {})[key] ?? 0) > 0

    anchors.fill: parent
    z: -1
    Loader {
        anchors.fill: parent
        active: root.on && root.width > 0 && root.height > 0
        sourceComponent: Shape {
            id: s
            // the theme's corner set (all / far / br / tl; ORV all, Bleach br), or this control's own (cutCornersFor)
            readonly property string corners: (root.shape.cutCornersFor ?? {})[root.key] ?? root.shape.cutCorners ?? "all"
            function path(i) { return Outline.shaped(root.width, root.height, Outline.cardCorners(root.width * 4, root.height * 4, Math.max(0, root.cut - i * (2 - Math.SQRT2)), s.corners), i, false, 0) }
            ShapePath { strokeColor: "transparent"; fillColor: root.fill; PathSvg { path: s.path(0) } }
            ShapePath { fillColor: "transparent"; strokeColor: root.stroke; strokeWidth: root.strokeWidth; PathSvg { path: s.path(root.strokeWidth / 2) } }
            ShapePath { fillColor: "transparent"; strokeColor: root.hairline; strokeWidth: 1; PathSvg { path: root.hairline.a > 0 ? s.path(root.strokeWidth + 3.5) : "" } }
        }
    }
}
