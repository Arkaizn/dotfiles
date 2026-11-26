import QtQuick
import QtQuick.Shapes
import qs.services

// decorations.bar = "corner-webs" | "half-webs" (Spider-Man inspired, spider/v2 bar; kit: barDecor, web()):
//   corner-webs  a web of spokes and sagging arcs out of each top corner of the bar (46 px, white 55 %)
//   half-webs    four small half-webs along the bar (at 25 %, 38 %, 61 %, 74 % of its length) and loose
//                threads sagging between the webs (white, 42 %)
// Static lines, drawn once (WebShape). Top / bottom bar only.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent
    clip: true

    // one web: `path` in a 100 × 100 box, drawn at `size` px, mirrored with `flip` (an inline component:
    // Quickshell doesn't resolve sibling files in themeparts/ as types)
    component WebShape: Shape {
        id: shape
        property real size: 46
        property bool flip: false
        property color col: "white"
        property string path: ""
        width: size; height: size
        preferredRendererType: Shape.CurveRenderer
        transform: [Scale { xScale: (shape.flip ? -1 : 1) * shape.size / 100; yScale: shape.size / 100 }, Translate { x: shape.flip ? shape.size : 0 }]
        ShapePath { strokeColor: shape.col; strokeWidth: 0.9 * 100 / Math.max(1, shape.size); fillColor: "transparent"; PathSvg { path: shape.path } }
    }

    readonly property bool horizontal: width >= height
    readonly property color line: Colors.alpha(Colors.ink, 0.55)

    // the kit's web(): spokes every 15° and arcs every 18 px of radius, in a 100 × 100 box
    function web() {
        let p = ""
        const n = 6
        for (let i = 0; i <= n; i++) {
            const a = i / n * Math.PI / 2
            p += "M 0 0 L " + (Math.cos(a) * 100).toFixed(1) + " " + (Math.sin(a) * 100).toFixed(1) + " "
        }
        for (let r = 22; r <= 96; r += 18) for (let i = 0; i < n; i++) {
            const a1 = i / n * Math.PI / 2, a2 = (i + 1) / n * Math.PI / 2, am = (a1 + a2) / 2, q = r * 0.86
            p += "M " + (Math.cos(a1) * r).toFixed(1) + " " + (Math.sin(a1) * r).toFixed(1)
               + " Q " + (Math.cos(am) * q).toFixed(1) + " " + (Math.sin(am) * q).toFixed(1)
               + " " + (Math.cos(a2) * r).toFixed(1) + " " + (Math.sin(a2) * r).toFixed(1) + " "
        }
        return p
    }
    readonly property string webPath: web()

    // threads sagging between the webs, as fractions of the kit's 2540 px bar
    readonly property var spans: [[46, 600], [680, 930], [990, 1530], [1590, 1840], [1920, 2494]]
    function threads(w) {
        let p = ""
        for (let i = 0; i < spans.length; i++) {
            const a = spans[i][0] / 2540 * w, b = spans[i][1] / 2540 * w, m = (a + b) / 2, sag = i === 2 ? 15 : 20
            p += "M " + a.toFixed(1) + " 0 Q " + m.toFixed(1) + " " + sag + " " + b.toFixed(1) + " 0 "
            p += "M " + (a + 30).toFixed(1) + " 0 Q " + m.toFixed(1) + " " + (sag / 2) + " " + (b - 30).toFixed(1) + " 0 "
        }
        return p
    }

    Item {
        anchors.fill: parent
        visible: root.horizontal && root.value === "corner-webs"
        opacity: 0.9
        WebShape { x: 0; y: 0; path: root.webPath; col: root.line }
        WebShape { x: root.width - 46; y: 0; flip: true; path: root.webPath; col: root.line }
    }
    Item {
        anchors.fill: parent
        visible: root.horizontal && root.value === "half-webs"
        Repeater {
            model: [[640, 40], [960, 30], [1560, 30], [1880, 40]]
            Item {
                required property var modelData
                readonly property real s: modelData[1]
                x: modelData[0] / 2540 * root.width - s; y: 0
                opacity: 0.7
                WebShape { x: 0; size: parent.s; flip: true; path: root.webPath; col: Colors.alpha(Colors.ink, 0.5) }
                WebShape { x: parent.s; size: parent.s; path: root.webPath; col: Colors.alpha(Colors.ink, 0.5) }
            }
        }
        Shape {
            anchors.fill: parent
            opacity: 0.42
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: Colors.ink; strokeWidth: 0.8; fillColor: "transparent"; PathSvg { path: root.threads(root.width) } }
        }
    }
}
