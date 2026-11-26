import QtQuick
import QtQuick.Shapes
import Quickshell.Services.UPower
import qs.services

// extras.hpBar = true (Sword Art Online, sao/v1 "HP bar"; kit: hpBar()): the battery as an HP bar.
//   on the bar's battery button (host: Battery): "HP", a 96 px bar, the number; the button's own text is off
//   on the low-battery notification (host: a card with `hpCard`): a 200 px bar under the text, in the room
//   the card leaves for it (`hpFoot`)
// The bar: a dark frame (hpFrame) with an angled right end, the fill inside in green above 50 %, yellow
// down to 20 %, red below (hpGood / hpWarn / hpLow), a light-to-dark gradient. Changes move the fill
// (300 ms); plugging the charger in sweeps a lighter band across once (600 ms). Nothing runs while idle.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool onCard: host?.hpCard !== undefined
    readonly property bool shown: onCard ? host.hpCard === true : true
    // the level: the bar's own battery, or the number in the notification's title ("Battery low — 10%")
    readonly property int level: {
        if (!onCard) return host?.batteryLevel ?? 0
        const m = /(\d+)\s*%/.exec(host?.summary ?? "")
        return m ? Number(m[1]) : Math.round((UPower.displayDevice?.percentage ?? 0.1) * 100)
    }
    readonly property bool charging: !onCard && (host?.isCharging ?? false)
    readonly property color fillColor: level > 50 ? Colors.role("hpGood", "#7ed321") : level > 20 ? Colors.role("hpWarn", "#f5c518") : Colors.role("hpLow", "#e5484d")
    readonly property real barW: onCard ? 200 : 96

    onChargingChanged: if (charging && Anim.scale > 0) sweep.restart()

    Row {
        visible: root.shown
        spacing: 7
        x: root.onCard ? (root.host?.hpX ?? 16) : (parent.width - width) / 2
        y: root.onCard ? parent.height - (root.host?.hpFoot ?? 24) + 2 : (parent.height - height) / 2

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "HP"
            color: Colors.textMuted
            font { family: Properties.fontFamily; pixelSize: 10; weight: Font.Bold; letterSpacing: 0.8 }
        }
        Item {
            id: bar
            anchors.verticalCenter: parent.verticalCenter
            width: root.barW; height: 13
            // the frame: angled right end (9 px)
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Colors.role("hpFrame", "#3d434d")
                    strokeColor: "transparent"
                    PathSvg { path: "M 0 0 L " + bar.width + " 0 L " + (bar.width - 9) + " 13 L 0 13 Z" }
                }
            }
            // the fill: inset 1.5 px, its own angled end (7 px)
            Item {
                id: fill
                x: 1.5; y: 1.5; height: 10
                width: Math.max(0, (bar.width - 3) * Math.max(0, Math.min(100, root.level)) / 100)
                Behavior on width { NumberAnimation { duration: Anim.ms(300); easing.type: Anim.standard } }
                clip: true
                Shape {
                    width: fill.width; height: 10
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: 10
                            GradientStop { position: 0; color: root.fillColor }
                            GradientStop { position: 1; color: Qt.darker(root.fillColor, 1.28) }
                        }
                        PathSvg { path: "M 0 0 L " + fill.width + " 0 L " + Math.max(0, fill.width - 7) + " 10 L 0 10 Z" }
                    }
                }
                // the charging sweep: a lighter band once across
                Rectangle {
                    id: band
                    visible: sweep.running
                    width: 18; height: 10
                    x: -width
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.45) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                    NumberAnimation on x { id: sweep; running: false; from: -18; to: fill.width; duration: Anim.ms(600); easing.type: Easing.InOutSine }
                }
            }
        }
        Text {
            visible: !root.onCard
            anchors.verticalCenter: parent.verticalCenter
            text: root.level + "%"
            color: Colors.ink
            font { family: Properties.fontFamily; pixelSize: 11; weight: Font.Bold }
        }
    }
}
