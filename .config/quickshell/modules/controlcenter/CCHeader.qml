import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// The clock card's content: time/date (and batteries under it) on the left;
// on the right its buttons (PanelLayout.ccItems.header — power actions and app
// shortcuts by default) in right-aligned rows of five, so the panel never gets
// wider. Logout / reboot / shut down need a second click within 3s (host.confirm).
// The clock itself stays put; its buttons can be moved while the control
// center's buttons are edited live.
RowLayout {
    id: root

    required property var host           // the control center
    property var batteries: []           // [{ icon, name, level }] from the control center

    readonly property string holderId: "header"
    readonly property var ids: PanelLayout.ccItems.header ?? []
    readonly property var rows: {
        const out = []
        for (let i = 0; i < ids.length; i += 5) out.push(ids.slice(i, i + 5))
        return out
    }
    readonly property Item area: buttons       // where buttons can be dropped
    Component.onCompleted: host.registerHolder(root)
    Component.onDestruction: host.unregisterHolder(root)

    spacing: Tokens.space.s6

    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: -2
        Text {
            text: Time.format("HH:mm:ss")
            color: Colors.ink
            font.pixelSize: 30
            font.weight: Tokens.font.clockWeight(Font.Bold)
            font.family: Tokens.font.displayFamily
            font.letterSpacing: Tokens.font.displayTracking * 30
        }
        Text {
            font.family: Properties.fontFamily
            text: root.host.armed !== ""
                ? "Click again to " + PanelLayout.item(root.host.armed).name.toLowerCase()
                : Time.format("dddd, d. MMMM")
            color: root.host.armed !== "" ? Colors.red : Colors.fade(0.6)
            font.pixelSize: Tokens.font.small
        }
        // batteries
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.space.s8
            visible: root.batteries.length > 0
            spacing: Tokens.space.s6
            Repeater {
                model: root.batteries
                delegate: Rectangle {
                    required property var modelData
                    implicitWidth: chip.implicitWidth + 16
                    implicitHeight: 24
                    radius: Tokens.radius.md
                    color: Colors.card
                    border.width: Properties.panelBorderWidth
                    border.color: Properties.cardBorder
                    Text {
                        id: chip
                        anchors.centerIn: parent
                        text: modelData.icon + "  " + modelData.name + "  " + modelData.level + "%"
                        color: modelData.level <= 15 ? Colors.red : modelData.level <= 30 ? Colors.orange : Colors.ink
                        font.pixelSize: Tokens.font.caption
                        font.family: Properties.fontFamily
                    }
                }
            }
        }
    }

    // takes the spare width (the time column can't grow past its text), so the
    // buttons sit flush right with the same margin as the time on the left
    Item { Layout.fillWidth: true }

    // a plain Item round the grid: the strip's frame can't sit inside the layout (it would take a slot)
    Item {
        Layout.alignment: Qt.AlignVCenter
        Layout.minimumWidth: root.host.editButtons ? Properties.buttonHeight * 2 + 6 : 0
        Layout.minimumHeight: root.host.editButtons ? Properties.buttonHeight : 0
        implicitWidth: buttons.implicitWidth
        implicitHeight: buttons.implicitHeight
        ButtonEdge { kind: "strip"; wanted: buttons.strip }

    ColumnLayout {
        id: buttons
        anchors.fill: parent
        // a theme's icon strip (ORV v10): one frame round both rows, hairline dividers, no gaps
        readonly property bool strip: (Properties.themeShape ?? {}).iconStrip === true && root.rows.length > 0
        spacing: strip ? 0 : Tokens.space.s6

        Repeater {
            model: root.rows
            RowLayout {
                id: stripRow
                required property var modelData
                required property int index
                Layout.alignment: Qt.AlignRight
                spacing: buttons.strip ? 0 : Tokens.space.s6
                Repeater {
                    model: stripRow.modelData
                    CCItem {
                        required property string modelData
                        required property int index
                        itemId: modelData
                        host: root.host
                        compact: true
                        stripped: true
                        stripFirst: index === 0
                        stripTop: stripRow.index > 0       // the second row's top border
                    }
                }
            }
        }
    }
    }
}
