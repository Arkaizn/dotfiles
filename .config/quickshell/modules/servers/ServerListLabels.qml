import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// The label line of the list view (ServerList): one label per column, over the rows'
// cells. A click sorts the servers inside each group by that column (ServerStore.setListSort:
// again turns it round, a third time goes back to the cards' order); the active label is
// marked and shows the direction.
//
//   ServerListLabels { cols: list.cols; gap: list.gap; leftPad: …; sortKey: ServerStore.listSort.key; desc: ServerStore.listSort.desc }
Item {
    id: root

    property var cols: []                    // [{ key, label, width }], width 0 = takes the rest
    property real gap: Tokens.space.s12
    property real leftPad: 0
    property string sortKey: ""
    property bool desc: false
    // test only: the label drawn as if the pointer were on it
    property string forceHover: ""

    signal sortRequested(string key)

    implicitHeight: Tokens.size.controlSmall

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.leftPad
        spacing: root.gap
        Repeater {
            model: root.cols
            Item {
                id: cell
                required property var modelData
                readonly property bool active: root.sortKey === modelData.key
                Layout.preferredWidth: modelData.width
                Layout.fillWidth: modelData.width === 0
                Layout.fillHeight: true
                Pressable {
                    id: label
                    readonly property bool lit: hovered || root.forceHover === cell.modelData.key
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(row.implicitWidth, cell.width)
                    height: parent.height
                    accessibleName: "Sort by " + cell.modelData.label + (cell.active ? (root.desc ? ", descending" : ", ascending") : "")
                    tooltip: !cell.active ? "Sort each group by " + cell.modelData.label.toLowerCase()
                           : !root.desc ? "Sorted by " + cell.modelData.label.toLowerCase() + ": click to turn it round"
                           : "Sorted by " + cell.modelData.label.toLowerCase() + ", turned round: click for the cards' order"
                    focusRadius: Tokens.radius.sm
                    onClicked: root.sortRequested(cell.modelData.key)
                    scale: pressed ? Properties.onPressedButtonScale : 1
                    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
                    Row {
                        id: row
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.space.s4
                        Text {
                            text: cell.modelData.label
                            color: cell.active ? Colors.accent : label.lit ? Colors.textStrong : Colors.textMuted
                            font.pixelSize: Tokens.font.caption
                            font.bold: cell.active
                            font.family: Properties.fontFamily
                            Behavior on color { ColorAnimation { duration: Anim.fast } }
                        }
                        Text {
                            // on the active one: chevron down for the first click's order (most first, A to Z), up once
                            // turned round; the quiet "sortable" mark on the others
                            text: cell.active ? "\u{F0140}" : "\u{F054F}"
                            color: cell.active ? Colors.accent : label.lit ? Colors.textSecondary : Colors.textDisabled
                            font.pixelSize: Tokens.font.caption
                            font.family: Properties.fontFamily
                            rotation: cell.active && root.desc ? 180 : 0
                            Behavior on rotation { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                            Behavior on color { ColorAnimation { duration: Anim.fast } }
                        }
                    }
                }
            }
        }
    }
}
