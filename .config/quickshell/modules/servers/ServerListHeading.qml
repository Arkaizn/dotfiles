import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// A group's heading in the list view (ServerList): chevron, icon, name, how many servers,
// and the one menu button (update this group, scan, rename, order, delete: the window
// builds the menu). A click folds the group, a right click opens the menu. `hot`: a
// dragged row is over it and would move here.
//
//   ServerListHeading { title: "Docker"; icon: "󰡨"; count: 3; folded: false; onClicked: …; onMenu: (item, x, y) => … }
Pressable {
    id: root

    property string title: ""
    property string icon: ""
    property int count: 0
    property bool folded: false
    property bool hot: false
    property string hint: ""                 // what a drop here does (shown while `hot`)
    property bool menuButton: true

    signal menu(Item item, real x, real y)

    implicitHeight: Tokens.size.controlSmall + Tokens.space.s4
    accessibleName: title + ", " + count + (count === 1 ? " server" : " servers") + (folded ? ", folded" : "")
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onRightClicked: if (menuButton) root.menu(root, row.x + Tokens.space.s32, height)
    Keys.onMenuPressed: if (menuButton) root.menu(root, row.x + Tokens.space.s32, height)

    // the count ticks to its new value
    property real shownCount: count
    Behavior on shownCount { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

    // held: shrinks a little and springs back (capped like ServerCard: the heading is full width)
    transform: [
        Scale {
            origin.x: root.width / 2; origin.y: root.height / 2
            xScale: root.pressed ? 1 - Math.min(1 - Anim.pressScale, Tokens.space.s8 / Math.max(1, root.width)) : 1
            yScale: xScale
            Behavior on xScale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
        },
        PressSquash { item: root; pressed: root.pressed }
    ]

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.md
        color: root.hot ? Colors.alpha(Colors.accent, 0.16) : root.hovered ? Colors.fillSubtle : "transparent"
        border.width: root.hot ? Tokens.border.control : 0
        border.color: Colors.alpha(Colors.accent, 0.7)
        Behavior on color { ColorAnimation { duration: Anim.fast } }
    }
    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: Tokens.space.s4
        anchors.rightMargin: Tokens.space.s8
        spacing: Tokens.space.s8
        Chevron { open: !root.folded }
        Text {
            text: root.icon
            color: Colors.accent
            font.pixelSize: Tokens.font.label
            font.family: Properties.fontFamily
        }
        Text {
            text: root.title
            color: Colors.ink
            font.pixelSize: Tokens.font.label
            font.bold: true
            font.family: Properties.fontFamily
            elide: Text.ElideRight
            Layout.maximumWidth: Math.max(0, root.width / 2)
        }
        Text {
            text: String(Math.round(root.shownCount))
            color: Colors.textMuted
            font.pixelSize: Tokens.font.caption
            font.family: Properties.fontFamily
            font.features: Tokens.font.tnum
        }
        Text {
            Layout.fillWidth: true
            text: root.hot ? root.hint : ""
            color: Colors.accent
            font.pixelSize: Tokens.font.caption
            font.family: Properties.fontFamily
            elide: Text.ElideRight
        }
        IconButton {
            visible: root.menuButton
            implicitWidth: Tokens.size.controlSmall + Tokens.space.s2
            implicitHeight: Tokens.size.controlSmall + Tokens.space.s2
            iconSize: Tokens.icon.sm
            icon: "\u{F01D8}"
            tooltip: "Group: update, scan, rename, order, delete"
            onClicked: root.menu(this, width / 2, height)
        }
    }
}
