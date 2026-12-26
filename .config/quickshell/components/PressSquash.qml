import QtQuick
import qs.services

// Squash and stretch for a control's press (Anim.squash, DESIGN.md → Motion):
//
//   transform: PressSquash { item: root; pressed: root.pressed }
//
// flat while held, then a stretch and a small settle on release. The control's own `scale` keeps
// its hover growth and takes Anim.pressScale for the press: with Anim.squash at 0 (the setting at
// 0, or Reduce motion) that is the plain shrink and this does nothing.
// Wide and tall controls move a few pixels at most, so they stay inside the edges around them.
Scale {
    id: root

    required property Item item
    property bool pressed: false
    // a row that fills a clipped list (a sidebar): it never gets wider than it is, so its edges are not cut
    property bool inside: false
    property real sx: 1
    property real sy: 1
    readonly property real k: Anim.squash

    // a share of the size, at most 4 px per side across and 5 px per side down
    function fx(f) { const w = item?.width ?? 0; return w > 0 ? Math.min(f * k, 8 / w) : 0 }
    function fy(f) { const h = item?.height ?? 0; return h > 0 ? Math.min(f * k, 10 / h) : 0 }

    origin.x: (item?.width ?? 0) / 2
    origin.y: (item?.height ?? 0) / 2
    xScale: inside ? Math.min(1, sx) : sx
    yScale: sy

    onPressedChanged: {
        if (k <= 0) { _down.stop(); _up.stop(); sx = 1; sy = 1; return }
        if (pressed) { _up.stop(); _down.restart() }
        else if (!_down.running) _up.restart()      // a quick click still goes all the way flat first
    }

    property ParallelAnimation _down: ParallelAnimation {
        onFinished: if (!root.pressed) root._up.restart()
        NumberAnimation { target: root; property: "sx"; to: 1 + root.fx(0.07); duration: Anim.squashPress; easing.type: Anim.standard }
        NumberAnimation { target: root; property: "sy"; to: 1 - root.fy(0.16); duration: Anim.squashPress; easing.type: Anim.standard }
    }
    property SequentialAnimation _up: SequentialAnimation {
        ParallelAnimation {
            NumberAnimation { target: root; property: "sx"; to: 1 - root.fx(0.06); duration: Anim.squashRelease * 0.4; easing.type: Anim.standard }
            NumberAnimation { target: root; property: "sy"; to: 1 + root.fy(0.10); duration: Anim.squashRelease * 0.4; easing.type: Anim.standard }
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "sx"; to: 1 + root.fx(0.03); duration: Anim.squashRelease * 0.32; easing.type: Anim.loop }
            NumberAnimation { target: root; property: "sy"; to: 1 - root.fy(0.03); duration: Anim.squashRelease * 0.32; easing.type: Anim.loop }
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "sx"; to: 1; duration: Anim.squashRelease * 0.28; easing.type: Anim.loop }
            NumberAnimation { target: root; property: "sy"; to: 1; duration: Anim.squashRelease * 0.28; easing.type: Anim.loop }
        }
    }
}
