import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.services.lib

// ── Popup manager ──
// One fixed-size layer surface holding a column of NotifPopupCard's.
//
// Previously every notification got its own PanelWindow whose height and
// margins animated — every frame of that is a Wayland surface reconfigure
// (same problem the Launcher comments describe), and the blur region was
// bound to an item that never moved, so the slide never looked right.
// Here the surface never changes; cards slide/collapse as ordinary items,
// and `mask` lets clicks fall through everywhere except on the cards.
PanelWindow {
    id: root

    visible: Notifs.popupModel.count > 0 || Notifs.muteNote !== null
    // Settings → Notifications → Position
    readonly property string position: Notifs.position
    readonly property bool atBottom: position.startsWith("bottom")
    readonly property bool atLeft: position.endsWith("left")
    readonly property bool atCenter: position.endsWith("center")
    anchors { top: !atBottom; bottom: atBottom; right: !atLeft && !atCenter; left: atLeft }
    // with a theme's shadow (stage 4) the screen-edge margins move inside the window (the column keeps its
    // place), so the shadow has room up to the screen edge; Blur: as before
    readonly property int shadowRoom: ThemeParts.shadowSpec(Looks.parts.effects, Looks.parts.shape, "popup").room
    readonly property int edgeIn: shadowRoom > 0 ? 10 : 0
    readonly property int topIn: shadowRoom > 0 ? 6 : 0
    margins { top: 6 - topIn; bottom: 10 - edgeIn; right: 10 - edgeIn; left: 10 - edgeIn }
    // The popups slide aside (left) while the control center is open where they
    // would be covered: same screen, same bar edge, overlapping columns (owner,
    // TH-D2, 2026-11-17). The surface is wide enough for that once and for all,
    // so it never resizes (input only on the cards: mask; blur: the cards' regions).
    readonly property int columnWidth: 360
    readonly property int roomForSlide: PanelGeom.limits["controlCenter.width"][1] + 20
    implicitWidth: 380 + roomForSlide
    readonly property var cc: Panels.openState.controlCenter ?? null
    readonly property real slide: {
        if (!cc || atLeft || atCenter || cc.screen !== (root.screen?.name ?? "")) return 0
        if (cc.edge !== (atBottom ? "bottom" : "top")) return 0
        const right = (root.screen?.width ?? 0) - 10, left = right - columnWidth
        if (cc.x1 <= left || cc.x0 >= right) return 0
        return Math.min(roomForSlide, Math.max(0, right - (cc.x0 - 10)))
    }
    implicitHeight: 900
    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell:notifications"

    // Cards register their own blur Region here (see NotifPopupCard).
    // A Region with `item:` only follows that item's *own* geometry, not
    // its parents', so each card provides explicit window coordinates instead.
    property var cardRegions: []

    function addRegion(r) { cardRegions = cardRegions.concat([r]) }
    function removeRegion(r) { cardRegions = cardRegions.filter(x => x !== r) }

    BackgroundEffect.blurRegion: Region { regions: root.cardRegions }
    mask: Region { item: column }

    Column {
        id: column
        // anchored to the corner / edge from Settings (undefined = not anchored)
        width: root.columnWidth
        anchors.rightMargin: root.slide + (root.atLeft || root.atCenter ? 0 : root.edgeIn)
        anchors.leftMargin: root.atLeft ? root.edgeIn : 0
        anchors.topMargin: root.atBottom ? 0 : root.topIn
        anchors.bottomMargin: root.atBottom ? root.edgeIn : 0
        Behavior on anchors.rightMargin { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
        anchors.top: root.atBottom ? undefined : parent.top
        anchors.bottom: root.atBottom ? parent.bottom : undefined
        anchors.right: root.atLeft || root.atCenter ? undefined : parent.right
        anchors.left: root.atLeft ? parent.left : undefined
        anchors.horizontalCenter: root.atCenter ? parent.horizontalCenter : undefined

        Repeater {
            model: Notifs.popupModel

            NotifPopupCard {
                width: column.width
                window: root
                xOffset: column.x
                yOffset: column.y
                side: root.atLeft ? -1 : 1
            }
        }

        // "<app> muted · Undo" after muting from a popup
        NotifMuteToast { side: root.atLeft ? -1 : 1 }
    }
}
