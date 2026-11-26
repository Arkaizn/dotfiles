import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import qs.services
import qs.services.lib
import "outline.js" as Outline

// The theme's shadow / glow under a surface (Phase 5 stage 4; kind, offsets and room from
// ThemeParts.shadowSpec, which the surface's window also reads for the room it leaves). Put it right
// before the surface's fill, filling the surface's own box; `path` is the surface's closed outline (SVG)
// in that box's coordinates.
//   hard  a solid copy of the outline in Colors "shadow", offset right / down; follows every frame (no
//         effect pass) and isn't cut out under the surface (the themes with it are near-opaque: Spider)
//   soft  the outline blurred and moved down in Colors "shadow" × shadowAlpha, the surface's own area cut
//         out (translucent panels stay clean); glow: the same all round in Colors.glow
// soft / glow are one static MultiEffect pass, drawn only while `settled` (not during an unroll / a
// theme's open animation: no blur per frame) and faded in after. Blur: kind "", nothing is created.
Item {
    id: root

    property string path: ""
    property real boxRadius: -1          // no `path`: the item's own rounded box with this radius
    property string surface: "panel"     // "bar" | "panel" | "popup" | "dialog"
    property bool settled: true

    readonly property var spec: ThemeParts.shadowSpec(Looks.parts.effects, Looks.parts.shape, surface)
    readonly property string outline: spec.kind === "" ? "" : path !== "" ? path
        : boxRadius >= 0 && width > 0 && height > 0 ? Outline.rounded(width, height, Math.min(boxRadius, height / 2), 0) : ""
    readonly property string kind: outline === "" ? "" : spec.kind
    readonly property int room: kind === "" ? 0 : spec.room
    readonly property color tone: kind === "glow" ? Colors.glow : Colors.role("shadow", "#000000")

    // hard: the outline again, offset
    Loader {
        active: root.kind === "hard"
        x: root.spec.dx; y: root.spec.dy
        width: root.width; height: root.height
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tone
                strokeColor: "transparent"
                PathSvg { path: root.outline }
            }
        }
    }

    // soft / glow: blurred, moved, the surface's area cut out
    Loader {
        id: softLoader
        active: root.kind === "soft" || root.kind === "glow"
        x: -root.room; y: -root.room
        width: root.width + root.room * 2; height: root.height + root.room * 2
        opacity: root.settled ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: root.settled ? Anim.fast : 0 } }
        sourceComponent: Item {
            id: holder
            // the cut-out: everything the surface itself covers
            layer.enabled: root.settled
            layer.effect: MultiEffect {
                maskEnabled: true
                maskInverted: true
                maskSource: cut
                maskThresholdMin: 0.5
                maskSpreadAtMin: 0.0
            }
            // (a layer holds an item's content without its own transform: the offsets sit on the children)
            Item {
                id: blob
                visible: false
                anchors.fill: parent
                layer.enabled: true
                Shape {
                    x: root.room + root.spec.dx; y: root.room + root.spec.dy
                    width: root.width; height: root.height
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Qt.rgba(root.tone.r, root.tone.g, root.tone.b, root.tone.a * root.spec.alpha)
                        strokeColor: "transparent"
                        PathSvg { path: root.outline }
                    }
                }
            }
            MultiEffect {
                anchors.fill: parent
                source: blob
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: Math.max(1, Math.round(root.spec.blur))
                blur: 1.0
            }
            Item {
                id: cut
                visible: false
                anchors.fill: parent
                layer.enabled: true
                Shape {
                    x: root.room; y: root.room
                    width: root.width; height: root.height
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "white"
                        strokeColor: "transparent"
                        PathSvg { path: root.outline }
                    }
                }
            }
        }
    }
}
