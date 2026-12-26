import QtQuick
import qs.services

// The media player module (MusicBody), turned by 90° on a left / right bar
// when it's wider than the bar. Shown by the body's own `shown` (reading its
// `visible` here would stay false once this is hidden).
Item {
    id: root
    readonly property bool turned: PanelGeometry.barVertical && body.implicitWidth > PanelGeometry.barButtonHeight + 6
    // It doesn't just appear when music starts (owner, 2026-12-26): the bar makes room for it
    // (`appear`) while it pops in (`pop`, with a little overshoot when Anim.squash is on); the same
    // back when the last player goes. No animation when it is already there at start-up.
    property real appear: body.shown ? 1 : 0
    property real pop: body.shown ? 1 : 0
    Behavior on appear { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on pop {
        NumberAnimation {
            duration: Anim.squash > 0 && body.shown ? Anim.squashRelease : Anim.medium
            easing.type: Anim.squash > 0 && body.shown ? Anim.pop : Anim.standard
        }
    }
    visible: appear > 0
    opacity: Math.min(1, appear * 1.5)
    readonly property real _w: turned ? body.implicitHeight : body.implicitWidth
    readonly property real _h: turned ? body.implicitWidth : body.implicitHeight
    implicitWidth: PanelGeometry.barVertical ? _w : _w * appear
    implicitHeight: PanelGeometry.barVertical ? _h * appear : _h
    transform: Scale {
        origin.x: root.width / 2; origin.y: root.height / 2
        // (never wider than the room the bar has made for it so far)
        readonly property real s: 0.3 + 0.7 * root.pop
        xScale: root.appear >= 1 ? s : Math.min(s, root.appear); yScale: xScale
    }

    MusicBody {
        id: body
        anchors.centerIn: parent
        visible: root.appear > 0      // (stays drawn while it leaves)
        width: implicitWidth
        height: implicitHeight
        rotation: root.turned ? 90 : 0
    }
}
