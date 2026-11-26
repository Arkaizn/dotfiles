import QtQuick
import QtQuick.Effects
import qs.services
import "../Ease.js" as Ease

// Omniscient Reader (600 ms): a system window draws open from a line (0–20 %),
// holds while a blue scan line wipes the old look away top-down (20–80 %), and
// closes back to a line (80–100 %). Approved: kit/motion-themes.js → orv, demo 0.
Item {
    id: k
    property var host
    property var tex
    readonly property real p: host ? host.p : 0
    readonly property var colors: Looks.parts.palette?.colors ?? {}
    readonly property real reveal: Ease.std(Ease.seg(p, 0.2, 0.8))      // how far the scan has come
    readonly property real u: height / 720                              // the demo's screen height

    // the old look below the scan line
    Item {
        y: k.height * k.reveal
        width: k.width; height: k.height - y
        clip: true
        ShaderEffect { y: -parent.y; width: k.width; height: k.height; property var source: k.tex }
    }
    Rectangle {
        visible: k.p > 0.2 && k.p < 0.8
        y: k.height * k.reveal - 1
        width: k.width; height: 2
        color: k.colors.info ?? "#8fd0ff"
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: k.colors.accent ?? "#4db8ff"; shadowBlur: 1; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
    }
    // the window: "[The scenario '<old>' has ended.]" / "[A new scenario begins: <new>]"
    Rectangle {
        id: sysw
        readonly property real open: k.p < 0.2 ? Ease.seg(k.p, 0, 0.2) : k.p < 0.8 ? 1 : 1 - Ease.seg(k.p, 0.8, 1)
        width: k.width * 600 / 1280
        height: col.implicitHeight
        x: (k.width - width) / 2
        y: k.u * 270
        opacity: open
        transform: Scale { origin.y: sysw.height / 2; yScale: 0.02 + 0.98 * sysw.open }
        color: Colors.alpha(Qt.color(k.colors.background ?? "#050a18"), 0.94)
        border.width: 1
        border.color: k.colors.info ?? "#8fd0ff"
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: k.colors.accent ?? "#4db8ff"; shadowBlur: 1; shadowOpacity: 0.6; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        Column {
            id: col
            width: parent.width
            Text {
                width: parent.width
                padding: Tokens.space.s14 * k.u
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "[The scenario '" + (k.host?.run?.from ?? "") + "' has ended.]"
                color: k.colors.ink ?? "#f0fefe"
                font.family: Properties.fontFamily
                font.pixelSize: Math.round(15 * k.u)
            }
            Rectangle { width: parent.width; height: 1; color: Colors.alpha(Qt.color(k.colors.info ?? "#8fd0ff"), 0.4) }
            Text {
                width: parent.width
                padding: Tokens.space.s14 * k.u
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "[A new scenario begins: " + (k.host?.run?.to ?? "") + "]"
                color: k.colors.ink ?? "#f0fefe"
                font.family: Properties.fontFamily
                font.pixelSize: Math.round(20 * k.u)
                font.bold: true
            }
        }
    }
}
