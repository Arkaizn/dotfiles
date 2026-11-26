import QtQuick
import QtQuick.Shapes
import qs.services
import "outline.js" as Outline

// A theme's double rail along a cut outline, with its ornaments (ORV v10, TH-D13; shape
// railOuter / railGap / railInner, decorations corners / panel / bar). Drawn in the host's
// canonical coordinates (the same EdgeMap transform as its outline), above its content.
// Creates nothing while the theme has no rail (`on` false: Blur and every other theme).
//   corners       { tl, tr, br, bl }: a number (0 = square) or { cut: n }, as Outline.shaped
//   diamond       size of the diamond in each cut (0 = none)
//   chevron       "top" / "bottom" / "": the chevron breaking the rail at that edge's centre
//   node          "top" / "bottom" / "": the ring node on that edge's centre
//   brackets      corner brackets inside these corners, e.g. ["tl", "tr"]
//   barChevronX   the bar's small chevron under the clock: its centre x on the bottom edge (< 0 = none)
Item {
    id: root
    property var corners: ({ tl: 0, tr: 0, br: 0, bl: 0 })
    property real diamond: 0
    property string chevron: ""
    property string node: ""
    property var brackets: []
    property real barChevronX: -1
    property color line: Colors.frame          // the rails' colour (a gold system window: Colors.gold)
    property color lineAlt: Colors.frameAlt

    readonly property var shape: Looks.parts.shape ?? {}
    readonly property real outer: shape.railOuter ?? 0
    readonly property real gap: shape.railGap ?? 0
    readonly property real inner: shape.railInner ?? 0
    readonly property bool on: outer > 0
    // the cut shrinks for an inset line so it stays parallel to the outer diagonal
    function at(i) {
        const k = n => { const v = corners?.[n]; return v && typeof v === "object" ? { cut: Math.max(0, v.cut - i * (2 - Math.SQRT2)) } : (v ?? 0) }
        return { tl: k("tl"), tr: k("tr"), br: k("br"), bl: k("bl") }
    }
    function cutOf(n) { const v = corners?.[n]; return v && typeof v === "object" ? v.cut : 0 }

    visible: on
    Loader {
        anchors.fill: parent
        active: root.on && root.width > 0 && root.height > 0
        sourceComponent: Item {
            // the rails: outer line, a solid gap, the inner line at half strength
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"; strokeColor: Colors.alpha(Colors.background, 1); strokeWidth: root.gap
                    PathSvg { path: Outline.shaped(root.width, root.height, root.at(root.outer + root.gap / 2), root.outer + root.gap / 2, false, 0) }
                }
                ShapePath {
                    fillColor: "transparent"; strokeColor: root.line; strokeWidth: root.outer
                    PathSvg { path: Outline.shaped(root.width, root.height, root.at(root.outer / 2), root.outer / 2, false, 0) }
                }
                ShapePath {
                    fillColor: "transparent"; strokeColor: root.lineAlt; strokeWidth: root.inner
                    PathSvg { path: Outline.shaped(root.width, root.height, root.at(root.outer + root.gap + root.inner / 2), root.outer + root.gap + root.inner / 2, false, 0) }
                }
            }
            // a diamond in each cut, on the diagonal
            Repeater {
                model: root.diamond > 0 ? ["tl", "tr", "br", "bl"].filter(n => root.cutOf(n) > 0) : []
                Rectangle {
                    required property string modelData
                    readonly property real c: root.cutOf(modelData) / 2 + 1
                    width: root.diamond; height: root.diamond; rotation: 45
                    color: Colors.frame
                    x: (modelData === "tl" || modelData === "bl" ? c : root.width - c) - width / 2
                    y: (modelData === "tl" || modelData === "tr" ? c : root.height - c) - height / 2
                }
            }
            // corner brackets inside the corners: two 12 px arms 14 px in, a 3 px square at 18
            Repeater {
                model: root.brackets
                Item {
                    required property string modelData
                    width: 30; height: 30
                    x: modelData === "tl" || modelData === "bl" ? 0 : root.width - width
                    y: modelData === "tl" || modelData === "tr" ? 0 : root.height - height
                    transform: Scale { origin.x: 15; origin.y: 15
                                       xScale: modelData === "tr" || modelData === "br" ? -1 : 1
                                       yScale: modelData === "bl" || modelData === "br" ? -1 : 1 }
                    opacity: 0.45
                    Rectangle { x: 14; y: 14; width: 12; height: 1; color: Colors.frame }
                    Rectangle { x: 14; y: 14; width: 1; height: 12; color: Colors.frame }
                    Rectangle { x: 18; y: 18; width: 3; height: 3; color: Colors.frame }
                }
            }
            // the chevron breaking the rail at the centre of an edge
            Item {
                visible: root.chevron !== ""
                width: 44; height: 15
                x: root.width / 2 - 22
                y: root.chevron === "bottom" ? root.height - height : 0
                transform: Scale { origin.y: 7.5; yScale: root.chevron === "bottom" ? -1 : 1 }
                Rectangle { x: 9; y: 0; width: 26; height: 7; color: Colors.alpha(Colors.background, 1) }
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath { fillColor: "transparent"; strokeColor: Colors.frame; strokeWidth: 1.3; capStyle: ShapePath.RoundCap
                                PathSvg { path: "M 12 1 L 22 10 L 32 1 M 16 1 L 22 6.5 L 28 1" } }
                }
                Rectangle { x: 22 - 1.6; y: 12.6 - 1.6; width: 3.2; height: 3.2; radius: 1.6; color: Colors.frame }
            }
            // the ring node on the centre of an edge
            Item {
                visible: root.node !== ""
                width: 34; height: 16
                x: root.width / 2 - 17
                y: root.node === "top" ? 0 : root.height - height
                transform: Scale { origin.y: 8; yScale: root.node === "top" ? -1 : 1 }
                Rectangle { x: 9; y: 9; width: 16; height: 7; color: Colors.alpha(Colors.background, 1) }
                Rectangle { x: 12; y: 4; width: 10; height: 10; radius: 5; color: Colors.alpha(Colors.background, 1); border.width: 1.2; border.color: Colors.frame }
                Rectangle { x: 17 - 1.7; y: 9 - 1.7; width: 3.4; height: 3.4; radius: 1.7; color: Colors.frame }
            }
            // the bar's chevron under the clock
            Item {
                visible: root.barChevronX >= 0
                width: 40; height: 9
                x: root.barChevronX - 20
                y: root.height - height
                Rectangle { x: 8; y: 3; width: 24; height: 6; color: Colors.alpha(Colors.background, 1) }
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath { fillColor: "transparent"; strokeColor: Colors.frame; strokeWidth: 1.2; capStyle: ShapePath.RoundCap
                                PathSvg { path: "M 11 1 L 20 8 L 29 1" } }
                }
                Rectangle { x: 4 - 1.2; y: 6.5 - 1.2; width: 2.4; height: 2.4; radius: 1.2; color: Colors.frame }
                Rectangle { x: 36 - 1.2; y: 6.5 - 1.2; width: 2.4; height: 2.4; radius: 1.2; color: Colors.frame }
            }
        }
    }
}
