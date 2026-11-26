import QtQuick
import qs.services

// ORV v10's lockscreen rings (lockscreen.style "orv-rings", TH-D13; geometry: design/orv/v10/HANDOFF.md →
// Lockscreen): the covers' rings drawn round the clock. Lockscreen only (the greeter has none). Drawn once
// on a Canvas (a still picture); moves and fades between idle and the password screen.
// Nothing is created for any other theme.
Item {
    id: root
    required property bool auth
    readonly property bool on: (Looks.parts.lockscreen ?? {}).style === "orv-rings"
    readonly property string variant: Looks.parts.palette?.variant ?? Looks.parts.palette?.defaultVariant ?? ""
    readonly property var ops: ({ dokja: [0.62, 0.32], joonghyuk: [0.70, 0.36], sooyoung: [0.62, 0.32], starstream: [0.66, 0.34] })
    readonly property var op: ops[variant] ?? [0.62, 0.32]
    // at 2560 × 1440: idle centre (1280, 662) scale 0.86 opacity 0.9; password screen (1280, 720) 0.92 / 0.45
    readonly property real unit: height / 1440

    anchors.fill: parent
    visible: on
    Loader {
        active: root.on && root.width > 0
        sourceComponent: Canvas {
            id: c
            width: 1400; height: 1400
            x: root.width / 2 - width / 2
            y: (root.auth ? 720 : 662) * root.unit - height / 2
            scale: (root.auth ? 0.92 : 0.86) * root.unit
            opacity: root.auth ? 0.45 : 0.9
            Behavior on y { NumberAnimation { duration: 450; easing.type: Anim.standard } }
            Behavior on scale { NumberAnimation { duration: 450; easing.type: Anim.standard } }
            Behavior on opacity { NumberAnimation { duration: 450; easing.type: Anim.standard } }
            readonly property color line: Colors.frame
            readonly property color bg: Colors.background
            onLineChanged: requestPaint()
            Connections { target: root; function onVariantChanged() { c.requestPaint() } }
            onPaint: {
                const g = getContext("2d"), cx = 700, cy = 700, op = root.op[0], dim = root.op[1]
                const col = (a) => Qt.rgba(c.line.r, c.line.g, c.line.b, a)
                const bgc = Qt.rgba(c.bg.r, c.bg.g, c.bg.b, 1)
                g.reset()
                const ring = (r, w, a, dash) => {
                    g.beginPath(); g.lineWidth = w; g.strokeStyle = col(a)
                    g.setLineDash(dash ?? []); g.lineCap = dash ? "round" : "butt"
                    g.arc(cx, cy, r, 0, Math.PI * 2); g.stroke(); g.setLineDash([])
                }
                const dot = (x, y, r, fill) => { g.beginPath(); g.fillStyle = fill; g.arc(x, y, r, 0, Math.PI * 2); g.fill() }
                ring(640, 1.6, dim * 0.9, [0.1, 10])
                ring(600, 1, dim * 0.7)
                ring(560, 1.6, dim * 0.8, [0.1, 7])
                ring(522, 2, op)
                ring(510, 1, op * 0.7)
                ring(436, 3, op)
                ring(424, 1, op * 0.7)
                // the phase band at 473: 36 positions from the top, every 9th left free for the nodes
                for (let i = 0; i < 36; i++) {
                    if (i % 9 === 0) continue
                    const a = -Math.PI / 2 + i * Math.PI * 2 / 36, x = cx + 473 * Math.cos(a), y = cy + 473 * Math.sin(a)
                    const red = root.variant === "joonghyuk" && (i === 22 || i === 23)
                    const fill = red ? "#c4253c" : col(op)
                    const k = i % 3
                    if (k === 1) dot(x, y, 9, fill)
                    else if (k === 2) { dot(x, y, 8, fill); dot(x + 4.5 * Math.cos(a + 0.5), y + 4.5 * Math.sin(a + 0.5), 7.4, bgc) }
                    else dot(x, y, 3.4, red ? fill : col(op * 0.85))
                }
                // sunburst nodes, top and bottom, at 516
                for (const s of [-1, 1]) {
                    const x = cx, y = cy + s * 516
                    dot(x, y, 50, bgc)
                    g.beginPath(); g.lineWidth = 2; g.strokeStyle = col(op); g.arc(x, y, 50, 0, Math.PI * 2); g.stroke()
                    g.beginPath(); g.lineWidth = 1; g.arc(x, y, 38, 0, Math.PI * 2); g.stroke()
                    g.beginPath(); g.arc(x, y, 9, 0, Math.PI * 2); g.stroke()
                    dot(x, y, 3.5, col(op))
                    g.lineWidth = 1; g.strokeStyle = col(op * 0.85)
                    for (let r = 0; r < 20; r++) {
                        const a = r * Math.PI * 2 / 20, e = r % 2 ? 26 : 32
                        g.beginPath(); g.moveTo(x + 13 * Math.cos(a), y + 13 * Math.sin(a)); g.lineTo(x + e * Math.cos(a), y + e * Math.sin(a)); g.stroke()
                    }
                }
                // side nodes, left and right, at 516: rays outward
                for (const s of [-1, 1]) {
                    const x = cx + s * 516, y = cy, out = s > 0 ? 0 : Math.PI
                    dot(x, y, 19, bgc)
                    g.beginPath(); g.lineWidth = 1.6; g.strokeStyle = col(op); g.arc(x, y, 19, 0, Math.PI * 2); g.stroke()
                    dot(x, y, 6, col(op))
                    g.lineWidth = 1; g.strokeStyle = col(op * 0.8)
                    for (let r = 0; r < 7; r++) {
                        const a = out - 0.6 + r * 1.2 / 6, e = r % 2 ? 46 : 58
                        g.beginPath(); g.moveTo(x + 26 * Math.cos(a), y + 26 * Math.sin(a)); g.lineTo(x + e * Math.cos(a), y + e * Math.sin(a)); g.stroke()
                    }
                }
            }
        }
    }
}
