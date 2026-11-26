import QtQuick
import QtQuick.Shapes
import qs.services

// decorations.spider = true (Spider-Man inspired, spider/v1 → Special; kit: spider()): a small original
// cartoon spider (round body, big eyes, eight bent legs; not the character) hanging from the bar on a
// thread, 34 px wide. It swings once when a notification pops up (700 ms, three damped half-swings) and
// otherwise hangs still; a click makes it climb 20 px and come back. With Reduce motion it never moves.
// It hangs below the bar (ThemeParts.LOOKS overhang) and is the one spot there that takes clicks
// (the bar's `decoInput`). Top bar only.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool shown: width >= height
    onHostChanged: if (host && host.decoInput !== undefined) host.decoInput = spider
    Component.onDestruction: if (host && host.decoInput === spider) host.decoInput = null

    Connections {
        target: Notifs
        function onArrived() { if (Anim.scale > 0 && root.shown) swing.restart() }
    }

    Item {
        id: spider
        visible: root.shown
        width: 34; height: 51
        x: root.width * 1560 / 2540 - width / 2
        y: root.height - 4
        transformOrigin: Item.Top
        property real climb: 0

        SequentialAnimation {
            id: swing
            NumberAnimation { target: spider; property: "rotation"; to: -16; duration: Anim.ms(160); easing.type: Easing.OutSine }
            NumberAnimation { target: spider; property: "rotation"; to: 14; duration: Anim.ms(220); easing.type: Easing.InOutSine }
            NumberAnimation { target: spider; property: "rotation"; to: -6; duration: Anim.ms(180); easing.type: Easing.InOutSine }
            NumberAnimation { target: spider; property: "rotation"; to: 0; duration: Anim.ms(140); easing.type: Easing.InOutSine }
        }
        SequentialAnimation {
            id: climbUp
            NumberAnimation { target: spider; property: "climb"; to: 20; duration: Anim.ms(260); easing.type: Anim.standard }
            PauseAnimation { duration: Anim.ms(400) }
            NumberAnimation { target: spider; property: "climb"; to: 0; duration: Anim.ms(420); easing.type: Easing.OutBack }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: if (Anim.scale > 0 && !climbUp.running) climbUp.restart()
        }

        // the thread, shortened while it climbs
        Rectangle { x: spider.width / 2 - 0.7; y: 0; width: 1.4; height: Math.max(2, 58 * spider.width / 100 - spider.climb); color: Colors.alpha(Colors.ink, 0.75) }
        Shape {
            width: 100; height: 100
            y: 52 * spider.width / 100 - spider.climb
            preferredRendererType: Shape.CurveRenderer
            transform: Scale { xScale: spider.width / 100; yScale: spider.width / 100 }
            // legs: four a side, bent at the knee
            ShapePath {
                strokeColor: "#14161d"; strokeWidth: 3.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathSvg {
                    path: {
                        let p = ""
                        for (const side of [-1, 1]) for (let i = 0; i < 4; i++) {
                            const y = 44 + i * 7, kx = 50 + side * (24 + i * 2), ky = y - 12 + i * 7, ex = 50 + side * (34 - i), ey = y + 8 + i * 8
                            p += "M " + (50 + side * 12) + " " + y + " Q " + kx + " " + ky + " " + ex + " " + ey + " "
                        }
                        return p
                    }
                }
            }
            ShapePath { strokeColor: "#0b0c11"; strokeWidth: 2; fillColor: "#1c1f29"; PathSvg { path: "M 31 52 A 19 21 0 1 0 69 52 A 19 21 0 1 0 31 52 Z" } }
            ShapePath { strokeColor: "#0b0c11"; strokeWidth: 2; fillColor: "#232733"; PathSvg { path: "M 36 32 A 14 14 0 1 0 64 32 A 14 14 0 1 0 36 32 Z" } }
            ShapePath { strokeColor: "transparent"; fillColor: "#ffffff"; PathSvg { path: "M 39 31 A 5 6.5 0 1 0 49 31 A 5 6.5 0 1 0 39 31 Z M 51 31 A 5 6.5 0 1 0 61 31 A 5 6.5 0 1 0 51 31 Z" } }
            ShapePath { strokeColor: "transparent"; fillColor: "#0b0c11"; PathSvg { path: "M 42.8 33 A 2.2 2.2 0 1 0 47.2 33 A 2.2 2.2 0 1 0 42.8 33 Z M 54.8 33 A 2.2 2.2 0 1 0 59.2 33 A 2.2 2.2 0 1 0 54.8 33 Z" } }
            ShapePath { strokeColor: "#ffffff"; strokeWidth: 1.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathSvg { path: "M 45 40 Q 50 44 55 40" } }
            ShapePath { strokeColor: Colors.accent; strokeWidth: 2.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathSvg { path: "M 42 56 L 58 56 M 44 64 L 56 64" } }
        }
    }
}
