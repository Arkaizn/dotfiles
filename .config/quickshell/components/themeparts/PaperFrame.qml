import QtQuick
import QtQuick.Shapes
import qs.services

// popups.frame / dialogs.frame = "paper" (Attack on Titan, aot/v1 → v2 "the paper notes stay as they
// were"; kit: paperNote): an old paper note. Deckled edge (a fixed set of small steps, so every note looks
// the same), paper → paperLow gradient, faint ruled lines every 22 px, one stain at the top right. The host
// goes transparent and writes in paperInk (ThemeParts.LOOKS). An urgent note carries a red wax seal at the
// bottom right (aot/v2 notifications). The drop shadow comes with the effects stage.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property color paper: Colors.role("paper", "#eadfc2")
    readonly property color paperLow: Colors.role("paperLow", "#d6c59c")
    readonly property color ink: Colors.role("paperInk", "#2e2518")
    // the kit's DECKLE: 16 steps along the top / bottom, 9 down the sides (px in from the edge)
    readonly property var steps: [0, 2, 1, 3, 0, 2, 1, 0, 3, 1, 2, 0, 1, 3, 0, 2]
    function deckle(w, h) {
        const j = steps, p = []
        for (let i = 0; i <= 15; i++) p.push([i / 15 * w, j[i]])
        for (let i = 0; i <= 8; i++) p.push([w - j[(i + 3) % 16], i / 8 * h])
        for (let i = 15; i >= 0; i--) p.push([i / 15 * w, h - j[(i + 5) % 16]])
        for (let i = 8; i >= 0; i--) p.push([j[(i + 7) % 16], i / 8 * h])
        return "M " + p.map(q => q[0].toFixed(1) + " " + q[1].toFixed(1)).join(" L ") + " Z"
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: root.width * 0.09; y2: root.height
                GradientStop { position: 0; color: root.paper }
                GradientStop { position: 0.6; color: Qt.tint(root.paper, Colors.alpha(root.paperLow, 0.55)) }
                GradientStop { position: 1; color: root.paperLow }
            }
            PathSvg { path: root.width > 0 && root.height > 0 ? root.deckle(root.width, root.height) : "" }
        }
    }
    // ruled lines and the stain, inside the deckle
    Item {
        anchors { fill: parent; margins: 3 }
        clip: true
        Repeater {
            model: Math.max(0, Math.floor(parent.height / 22))
            Rectangle { required property int index; y: (index + 1) * 22 - 1; width: parent.width; height: 1; color: Colors.alpha(root.ink, 0.05) }
        }
        Shape {
            id: stain
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: stain.width * 0.85; centerY: stain.height * 0.15; focalX: centerX; focalY: centerY
                    centerRadius: Math.max(stain.width, stain.height) * 0.55; focalRadius: 0
                    GradientStop { position: 0; color: Colors.alpha(Qt.darker(root.paperLow, 1.6), 0.16) }
                    GradientStop { position: 1; color: "transparent" }
                }
                PathSvg { path: "M 0 0 H " + stain.width + " V " + stain.height + " H 0 Z" }
            }
        }
    }
    // the wax seal of an urgent note
    Shape {
        id: seal
        visible: root.host?.critical === true
        width: 26; height: 26
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 14; bottomMargin: 10 }
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: seal.width * 0.35; centerY: seal.height * 0.35; focalX: centerX; focalY: centerY
                centerRadius: seal.width * 0.75; focalRadius: 0
                GradientStop { position: 0; color: Colors.decoration }
                GradientStop { position: 1; color: Qt.darker(Colors.decoration, 1.45) }
            }
            PathSvg { path: "M 0 13 A 13 13 0 1 0 26 13 A 13 13 0 1 0 0 13 Z" }
        }
    }
}
