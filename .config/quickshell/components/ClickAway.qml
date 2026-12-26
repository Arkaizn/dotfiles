import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// An invisible layer over the screen (not over the bar) that tells its owner when
// someone clicks beside it: bar popups and the launcher close on that click.
//   ClickAway { screen: root.screen; active: root.shown; hole: <the owner's rectangle>; onClicked: root.close() }
// `hole`: the owner's own rectangle in this layer's coordinates, left out of the click area. It is
// needed: niri may stack this layer above the owner's surface whatever the order they show in
// (seen with the launcher, 2026-12-26), and then every click on the owner would land here.
// `originX` / `originY`: where this layer's corner is on the screen (it starts beside the bar),
// to turn screen coordinates into its own. The click that closes is used up.
PanelWindow {
    id: root

    property bool active: false
    property rect hole: Qt.rect(0, 0, 0, 0)
    readonly property real originX: PanelGeometry.barEdge === "left" ? (screen?.width ?? width) - width : 0
    readonly property real originY: PanelGeometry.barEdge === "top" ? (screen?.height ?? height) - height : 0
    signal clicked()

    visible: active
    color: "transparent"
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Normal      // beside the bar: the bar stays hoverable and clickable
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell:click-away"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    mask: Region {
        item: area
        Region {
            intersection: Intersection.Subtract
            x: root.hole.x; y: root.hole.y
            width: root.hole.width; height: root.hole.height
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.clicked()
    }
}
