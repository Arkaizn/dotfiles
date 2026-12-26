import Quickshell
import QtQuick
import qs.services
import qs.components

Item {
    id: root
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
            model: NiriIpc.workspaces
            Rectangle {
                id: cell
                // Only show workspaces that belong to this bar's monitor
                visible: model.output === ((QsWindow.window as QsWindow)?.screen?.name ?? "")
                color: "transparent"
                implicitHeight: !visible ? 0 : root.vertical ? text.implicitHeight + 10 : PanelGeometry.barButtonHeight
                implicitWidth: !visible ? 0 : root.vertical ? PanelGeometry.barButtonHeight : Math.max(text.implicitWidth + (root.roman ? 12 : 10), marker.minCell)
                readonly property real labelWidth: text.implicitWidth
                readonly property real labelHeight: text.implicitHeight
                readonly property bool current: model.isActive && visible
                readonly property var wsKey: model.id
                onCurrentChanged: if (current) root.activeCell = cell
                Component.onCompleted: if (current) root.activeCell = cell
                Component.onDestruction: if (root.activeCell === cell) root.activeCell = null
                property bool hovered: workspaceMouse.containsMouse
                Rectangle {
                    id: pressFace
                    anchors.fill: parent
                    color: "transparent"
                    // one binding for every state — the old onEntered/onExited assignments
                    // overwrote this, so the active workspace lost its size after a hover
                    transform: PressSquash { item: pressFace; pressed: workspaceMouse.pressed }
                    scale: workspaceMouse.pressed ? Anim.pressScale
                         : (model.isActive || workspaceMouse.containsMouse) ? Properties.onEnteredTextScale
                         : Properties.onExitedTextScale
                    Text {
                        id: text
                        font.family: root.display ? Tokens.font.displayFamily : Properties.fontFamily
                        font.weight: root.roman ? Tokens.font.displayWeight(Font.Normal) : root.display || (marker.filled && model.isActive) ? Font.Bold : Font.Normal
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: root.roman ? (model.isActive ? 19 : 16) : marker.filled && model.isActive ? Tokens.font.body + 2 : Tokens.font.body
                        text: root.label(model.name || model.index)
                        color: marker.labelColor(Properties.color, cell)
                        opacity: model.isActive ? 1.0 : root.roman ? 0.42 : 0.5
                    }
                    MouseArea {
                        id: workspaceMouse
                        anchors.fill: parent
                        // a one-digit number is about 18 px wide: a little room beside it counts too
                        anchors.leftMargin: root.vertical ? 0 : -3
                        anchors.rightMargin: root.vertical ? 0 : -3
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: NiriIpc.focusWorkspaceById(model.id)
                    }
                    LostClick { area: workspaceMouse; onClicked: NiriIpc.focusWorkspaceById(model.id) }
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
}