import QtQuick
import QtQuick.Shapes
import Quickshell.Io
import qs.services
import qs.services.lib

// decorations.lily = true (Tokyo Ghoul, ghoul/v1 → Special; kit: lily()): a red spider lily on the bar, right
// of the middle. A bud by day; in bloom from sunset to sunrise. It opens once over 1.8 s when night starts
// (or at once when the shell starts at night), then stands still: one timer fires at the next sunrise /
// sunset, nothing animates in between. The place for the sun times is the timezone's reference city
// (SunTimes.js), never a real location. Off on a vertical bar (no room).
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool horizontal: width >= height
    property real open: 0.15                  // 0.15 = bud, 1 = in bloom
    property var coord: null
    property bool night: false

    FileView {
        id: zones
        path: "/usr/share/zoneinfo/zone1970.tab"
        onLoaded: root.locate()
    }
    // the zone's name from /etc/localtime's link (…/zoneinfo/Europe/Zurich); no link = no lily
    function locate() {
        Jobs.run(["readlink", "/etc/localtime"], (code, out) => {
            const m = /zoneinfo\/(.+)$/.exec((out ?? "").trim())
            root.coord = code === 0 && m ? SunTimes.zoneCoord(zones.text(), m[1]) : null
            root.update(false)
        })
    }
    function update(animate) {
        if (!root.coord) return
        const st = SunTimes.nightState(new Date(), root.coord.lat, root.coord.lon)
        const was = root.night
        root.night = st.night
        tick.interval = Math.max(30000, Math.min(st.next - new Date() + 2000, 6 * 3600000))
        tick.restart()
        if (animate && st.night && !was) bloom.restart()
        else { bloom.stop(); root.open = st.night ? 1 : 0.15 }
    }
    Timer { id: tick; repeat: false; onTriggered: root.update(true) }
    NumberAnimation { id: bloom; target: root; property: "open"; from: 0.15; to: 1; duration: Anim.ms(1800); easing.type: Anim.standard }

    // the kit's lily(): six petals and, once more than half open, six stamens; a closed bud below half
    function petals(o) {
        let p = ""
        for (let i = 0; i < 6; i++) {
            const a = (-150 + i * 24 + (i > 2 ? 12 : 0)) * Math.PI / 180, len = 30 + (i % 2) * 4
            const x = 50 + Math.cos(a) * len * o, y = 46 + Math.sin(a) * len * (0.55 + 0.45 * o)
            const cx = 50 + Math.cos(a) * len * 0.55, cy = 46 + Math.sin(a) * len * 1.25 * o - 10 * o
            p += "M 50 46 Q " + cx.toFixed(1) + " " + cy.toFixed(1) + " " + x.toFixed(1) + " " + y.toFixed(1) + " "
        }
        return p
    }
    function stamens(o) {
        if (o <= 0.5) return ""
        let p = ""
        for (let i = 0; i < 6; i++) {
            const a = (-150 + i * 24 + (i > 2 ? 12 : 0)) * Math.PI / 180
            const sx = 50 + Math.cos(a) * 44, sy = 40 + Math.sin(a) * 40 - 6
            p += "M 50 46 Q " + (50 + Math.cos(a) * 30).toFixed(1) + " " + (52 + Math.sin(a) * 8).toFixed(1) + " " + sx.toFixed(1) + " " + sy.toFixed(1) + " "
        }
        return p
    }

    // the small dot at each stamen's tip
    function anthers(o) {
        if (o <= 0.5) return ""
        let p = ""
        for (let i = 0; i < 6; i++) {
            const a = (-150 + i * 24 + (i > 2 ? 12 : 0)) * Math.PI / 180
            const x = 50 + Math.cos(a) * 44, y = 40 + Math.sin(a) * 40 - 6
            p += "M " + (x - 1.1).toFixed(1) + " " + y.toFixed(1) + " A 1.1 1.1 0 1 0 " + (x + 1.1).toFixed(1) + " " + y.toFixed(1) + " A 1.1 1.1 0 1 0 " + (x - 1.1).toFixed(1) + " " + y.toFixed(1) + " Z "
        }
        return p
    }

    Item {
        id: flower
        visible: root.horizontal && root.coord !== null
        width: 44; height: 44
        x: root.width / 2 + 200 - width / 2
        y: (root.height - height) / 2
        readonly property color red: Colors.role("decoration", "#d1202c")
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            transform: Scale { xScale: flower.width / 100; yScale: flower.height / 100 }
            ShapePath { strokeColor: Qt.darker(Colors.success, 2.2); strokeWidth: 2; capStyle: ShapePath.RoundCap; fillColor: "transparent"; PathSvg { path: "M 50 46 L 50 98" } }
            ShapePath { strokeColor: Colors.alpha(flower.red, 0.8); strokeWidth: 0.8; fillColor: "transparent"; PathSvg { path: root.stamens(root.open) } }
            ShapePath { strokeColor: "transparent"; fillColor: flower.red; PathSvg { path: root.anthers(root.open) } }
            ShapePath { strokeColor: flower.red; strokeWidth: 2.6 - (1 - root.open); capStyle: ShapePath.RoundCap; fillColor: "transparent"; PathSvg { path: root.petals(root.open) } }
            ShapePath { strokeColor: "transparent"; fillColor: root.open < 0.5 ? flower.red : "transparent"; PathSvg { path: "M 46 40 A 4 9 0 1 0 54 40 A 4 9 0 1 0 46 40 Z" } }
        }
    }
}
