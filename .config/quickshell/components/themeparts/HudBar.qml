import QtQuick
import qs.services

// decorations.bar = "hud-line" | "ticks" | "status-line" (Cyberpunk Edgerunners, cyber/v2 bar; kit: .bar,
// ::before, ::after). One file, three looks (`value`):
//   hud-line     the bar's bottom edge as a 1.5 px line in three colours: yellow → cyan → pink
//   ticks        5 px ticks every 20 px just under the bar, same colours, 60 %
//   status-line  "SYS//ONLINE   NET//OK   18:57:34" in small cyan caps centred under the bar; NET is the
//                real link (NetLink), the clock ticks once a second
// Ticks and status line hang below the bar: ThemeParts.LOOKS gives the bar window that overhang.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool horizontal: width >= height
    Rectangle {
        visible: root.value === "hud-line" && root.horizontal
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1.5
        // the kit's gradient: yellow 0–30 %, cyan 44–56 %, pink 70–100 %
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Colors.accent }
            GradientStop { position: 0.30; color: Colors.accent }
            GradientStop { position: 0.44; color: Colors.info }
            GradientStop { position: 0.56; color: Colors.info }
            GradientStop { position: 0.70; color: Colors.role("status", Colors.accent) }
            GradientStop { position: 1; color: Colors.role("status", Colors.accent) }
        }
    }

    // the ticks: the gradient seen through a comb of 1 px slits
    Item {
        visible: root.value === "ticks" && root.horizontal
        y: root.height + 2
        width: root.width; height: 5
        opacity: 0.6
        Repeater {
            model: Math.floor(root.width / 20) + 1
            Rectangle {
                required property int index
                readonly property real t: index * 20 / Math.max(1, root.width)
                x: index * 20; width: 1; height: 5
                color: t < 0.37 ? Colors.accent : t < 0.63 ? Colors.info : Colors.role("status", Colors.accent)
            }
        }
    }

    Text {
        visible: root.value === "status-line" && root.horizontal
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height + 9
        text: "SYS//ONLINE   NET//" + (NetLink.wiredConnected || NetLink.wifiConnected ? "OK" : "DOWN") + "   "
              + Qt.formatTime(Time.date, "HH:mm:ss")
        color: Colors.alpha(Colors.info, 0.75)
        font { family: Properties.fontFamily; pixelSize: Tokens.font.micro - 2; letterSpacing: 2.4 }
    }
}
