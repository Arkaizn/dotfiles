import Quickshell
import Quickshell.Hyprland
import QtQuick
import qs.services
import qs.components

Item {
    id:root
    // a row; a column on a left / right bar (Part 6.7)
    readonly property bool vertical: PanelGeometry.barVertical
    // a theme's Roman numerals (ORV v10: shape.workspaceNumerals "roman", P052): I … X, digits from 11
    readonly property bool roman: (Looks.parts.shape ?? {}).workspaceNumerals === "roman"
    // the theme's active-workspace marker and switch motion (WorkspaceMarker; none with Blur)
    property Item activeCell: null
    // Bleach's "tint": every number in the display font, bold
    readonly property bool display: roman || marker.style === "tint"
    function label(s) {
        const n = Number(s)
        if (!roman || !/^\d+$/.test(String(s)) || n < 1 || n > 10) return String(s)
        return ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"][n - 1]
    }
    implicitWidth: vertical ? PanelGeometry.barButtonHeight : row.implicitWidth
    implicitHeight: vertical ? row.implicitHeight : PanelGeometry.barButtonHeight

    ButtonBackground {
        id: buttonBackground
    }

    WorkspaceMarker {
        id: marker
        anchors.fill: parent
        target: root.activeCell
        labelWidth: root.activeCell?.labelWidth ?? 0
        labelHeight: root.activeCell?.labelHeight ?? 0
        roman: root.roman
    }

    Grid {
        id: row
        columns: root.vertical ? 1 : 999
        spacing: 0
        leftPadding: root.vertical ? 0 : root.roman ? 6 : 10
        rightPadding: root.vertical ? 0 : root.roman ? 6 : 10
        topPadding: root.vertical ? 8 : 0
        bottomPadding: root.vertical ? 8 : 0

        Repeater {
            // this bar's monitor only (like the niri version), no special
            // workspaces (scratchpads have negative ids), in order
            model: Array.from(Hyprland.workspaces.values)
                .filter(w => w.id > 0 && w.monitor?.name === ((QsWindow.window as QsWindow)?.screen?.name ?? ""))
                .sort((a, b) => a.id - b.id)

            Rectangle {
                id: ws
                required property HyprlandWorkspace modelData
                // shown on its monitor (the focused one is shown on the focused monitor)
                readonly property bool isActive: modelData.monitor?.activeWorkspace?.id === modelData.id

                color: "transparent"

                implicitHeight: root.vertical ? text.implicitHeight + 10 : PanelGeometry.barButtonHeight
                implicitWidth: root.vertical ? PanelGeometry.barButtonHeight : Math.max(text.implicitWidth + (root.roman ? 12 : 10), marker.minCell)
                readonly property real labelWidth: text.implicitWidth
                readonly property var wsKey: modelData.id
                readonly property real labelHeight: text.implicitHeight
                onIsActiveChanged: if (isActive) root.activeCell = ws
                Component.onCompleted: if (isActive) root.activeCell = ws
                Component.onDestruction: if (root.activeCell === ws) root.activeCell = null

                

                property bool hovered: workspaceMouse.containsMouse

                Rectangle {
                    id: pressFace
                    anchors.fill: parent
                    color: "transparent" // for testing -> Qt.rgba(0, 0, 0, modelData.id === Hyprland.focusedWorkspace?.id ? 0 : 0)
                    // one binding for every state (active / hover / pressed)
                    transform: PressSquash { item: pressFace; pressed: workspaceMouse.pressed }
                    scale: workspaceMouse.pressed ? Anim.pressScale
                         : (ws.isActive || workspaceMouse.containsMouse) ? Properties.onEnteredTextScale
                         : Properties.onExitedTextScale
                    Behavior on scale {
                        NumberAnimation { duration: Anim.button; easing.type: Anim.standard }
                    }


                    Text {
                        id: text
                        font.family: root.display ? Tokens.font.displayFamily : Properties.fontFamily
                        font.weight: root.roman ? Tokens.font.displayWeight(Font.Normal) : root.display || (marker.filled && ws.isActive) ? Font.Bold : Font.Normal
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: root.roman ? (ws.isActive ? 19 : 16) : marker.filled && ws.isActive ? Tokens.font.body + 2 : Tokens.font.body
                        text: root.label(modelData.name)
                        color: marker.labelColor(Properties.color, ws)
                        opacity: ws.isActive ? 1.0 : root.roman ? 0.42 : 0.5
                    }
                }

                MouseArea {
                    id: workspaceMouse
                    anchors.fill: parent
                    // a one-digit number is about 18 px wide: a little room beside it counts too
                    anchors.leftMargin: root.vertical ? 0 : -3
                    anchors.rightMargin: root.vertical ? 0 : -3
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: modelData.activate()

                }
                LostClick { area: workspaceMouse; onClicked: modelData.activate() }
                // needs to be here for the individual workspace hover
                Behavior on scale {
                    NumberAnimation {
                        duration: Anim.button
                        easing.type: Anim.standard
                    }
                }
            }
        }
    }
}
