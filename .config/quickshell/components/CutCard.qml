import QtQuick
import QtQuick.Shapes
import qs.services
import "outline.js" as Outline

// An inner card's background with the theme's cut corners (TH-D12): the panel's
// corner style carried onto the rectangles inside it (dashboard cards, control-center
// sections and tiles, launcher rows). Put it inside the card's Rectangle; while `on`
// the Rectangle drops its own fill, gradient and border, e.g.
//   Rectangle { id: c; color: cut.on ? "transparent" : Colors.card
//               border.width: cut.on ? 0 : Properties.panelBorderWidth
//               CutCard { id: cut; fill: Colors.card; strokeWidth: Properties.panelBorderWidth; … } }
// Off (Blur, the rounded themes: Tokens.radius.cardCut 0) it creates nothing, so the
// Rectangle draws exactly as before. Buttons don't use it.
//   fill / gradient   the card's colour, or a ButtonGradient (its top / bottom colours)
//   stroke / strokeWidth   the card's border
//   behind            false: draw on top of the card's content (an outline over album art)
Item {
    id: root
    property color fill: "transparent"
    property ButtonGradient gradient: null
    property color stroke: "transparent"
    property real strokeWidth: 0
    property bool behind: true
    property bool wanted: true        // a host that only cuts in some places (Card: `cut`)
    readonly property bool on: wanted && Tokens.radius.cardCut > 0
    readonly property var corners: Outline.cardCorners(width, height, Tokens.radius.cardCut, Tokens.radius.cardCutCorners)

    anchors.fill: parent
    z: behind ? -1 : 1

    Loader {
        anchors.fill: parent
        active: root.on && root.width > 0 && root.height > 0
                && (root.fill.a > 0 || root.gradient !== null || (root.strokeWidth > 0 && root.stroke.a > 0))
        sourceComponent: Shape {
            id: shape
            preferredRendererType: Shape.CurveRenderer
            readonly property string outline: Outline.shaped(root.width, root.height, root.corners, root.strokeWidth / 2, false, 0)

            ShapePath {
                strokeColor: "transparent"
                fillColor: root.fill
                fillGradient: root.gradient ? shape.grad : null
                PathSvg { path: shape.outline }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.strokeWidth > 0 ? root.stroke : "transparent"
                strokeWidth: root.strokeWidth
                PathSvg { path: shape.outline }
            }
            readonly property LinearGradient grad: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.height
                GradientStop { position: 0; color: root.gradient?.top ?? "transparent" }
                GradientStop { position: 1; color: root.gradient?.bottom ?? "transparent" }
            }
        }
    }
}
