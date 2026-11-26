import QtQuick
import QtQuick.Shapes
import qs.services

// decorations.crystals = true (Re:Zero, rezero/v1 bar: "a small crystal on its top edge at the centre"; kit:
// crystal()): a 16 px ice-blue crystal (outline, a faint fill, inner facets) at the middle of the bar's top
// edge. The kit lets it stick out 7 px above the bar; the bar window starts at its edge, so here it sits
// just inside. Static. Top / bottom bar only.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property color ice: Colors.role("accent2", Colors.info)
    Shape {
        visible: root.width >= root.height
        width: 16; height: 16
        x: (root.width - width) / 2; y: 1
        opacity: 0.9
        preferredRendererType: Shape.CurveRenderer
        transform: Scale { xScale: 0.16; yScale: 0.16 }
        ShapePath { strokeColor: "transparent"; fillColor: Colors.alpha(root.ice, 0.28); PathSvg { path: "M 50 4 L 72 38 L 50 96 L 28 38 Z" } }
        ShapePath { strokeColor: root.ice; strokeWidth: 2.5; fillColor: "transparent"; joinStyle: ShapePath.MiterJoin; PathSvg { path: "M 50 4 L 72 38 L 50 96 L 28 38 Z" } }
        ShapePath { strokeColor: Colors.alpha(root.ice, 0.8); strokeWidth: 1.6; fillColor: "transparent"; PathSvg { path: "M 28 38 L 72 38 M 50 4 L 50 96 M 28 38 L 50 60 L 72 38" } }
    }
}
