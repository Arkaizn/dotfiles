import QtQuick
import qs.services

// The entrance of a small pop-up (menu, picker, dropdown list, popover):
//
//   Popup { scale: AppZoom.at(parent); enter: PopIn { rest: AppZoom.at(parent) } }
//
// fades in and grows the last few percent; with squash and stretch on (Anim.squash) it starts
// smaller and springs a little past its size. `rest`: the pop-up's own scale when it is open.
Transition {
    property real rest: 1
    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Anim.fast; easing.type: Anim.standard }
    NumberAnimation {
        property: "scale"
        from: (Anim.squash > 0 ? 1 - 0.18 * Anim.squash : 0.96) * rest; to: rest
        duration: Anim.squash > 0 ? Anim.squashMove : Anim.fast
        easing.type: Anim.squash > 0 ? Anim.pop : Anim.standard
    }
}
