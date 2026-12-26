import QtQuick
import qs.services

Item {
    id: root

    property var target: parent
    property string direction: "top"   // "top" = enters from below, sliding up
                                        // "bottom" = enters from above, sliding down
    property int enterDuration: Anim.medium
    property int exitDuration:  Anim.normal
    property int distance: 0           // 0 = auto, uses target's own height/width
    // a theme's surface-open animation (components/SurfaceOpen.qml), optional: for its
    // kinds the slide is skipped and the overlay plays instead (Blur: the slide)
    property Item surfaceOpen: null
    readonly property bool _custom: surfaceOpen !== null && surfaceOpen.custom

    signal exitFinished()
    signal exitStarted()      // the exit begins (for a squash that goes with it)

    function _offset() {
        var d = root.distance > 0
            ? root.distance
            : ((direction === "top" || direction === "bottom") ? target.height : target.width)
        switch (direction) {
            case "top":    return { x: 0, y:  d }
            case "bottom": return { x: 0, y: -d }
            case "left":   return { x:  d, y: 0 }
            case "right":  return { x: -d, y: 0 }
            default:       return { x: 0, y:  d }
        }
    }

    function enter() {
        exitGroup.stop()
        target.clip = true
        if (root._custom) { target.x = 0; target.y = 0; target.opacity = 1; surfaceOpen.play(true); return }
        var off = root._offset()
        target.x = off.x
        target.y = off.y
        target.opacity = 1
        enterGroup.start()
    }

    // jump to the hidden (slid-out) position without animating, so the next
    // open never shows a frame of the panel at its resting place first
    function hide() {
        enterGroup.stop()
        exitGroup.stop()
        var off = root._offset()
        target.x = off.x
        target.y = off.y
    }

    function exit() {
        exitStarted()
        enterGroup.stop()
        target.clip = true
        if (root._custom) { surfaceOpen.play(false); return }   // → exitFinished from its finished()
        exitGroup.start()
    }

    Connections {
        target: root.surfaceOpen
        enabled: root._custom
        function onFinished(opening) { if (!opening) root.exitFinished() }
    }

    ParallelAnimation {
        id: enterGroup
        NumberAnimation { target: root.target; property: "x"; to: 0; duration: root.enterDuration; easing.type: Anim.standard }
        NumberAnimation { target: root.target; property: "y"; to: 0; duration: root.enterDuration; easing.type: Anim.standard }
    }

    ParallelAnimation {
        id: exitGroup
        NumberAnimation { target: root.target; property: "x"; to: root._offset().x; duration: root.exitDuration; easing.type: Anim.exit }
        NumberAnimation { target: root.target; property: "y"; to: root._offset().y; duration: root.exitDuration; easing.type: Anim.exit }
        onFinished: root.exitFinished()
    }
}