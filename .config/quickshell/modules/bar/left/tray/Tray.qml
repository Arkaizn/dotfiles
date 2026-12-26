import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components

Item {
    id: trayButton
    // room around an icon up to the bar button's thickness (click areas)
    readonly property real hitPad: Math.max(0, (PanelGeometry.barButtonHeight - Properties.iconSize) / 2)
    anchors.margins: 0.5
    // a row; on a left / right bar a column (arrow on top, icons below it)
    readonly property bool vertical: PanelGeometry.barVertical
    implicitHeight: vertical ? toggle.height + itemsClip.height + 8 : PanelGeometry.barButtonHeight
    implicitWidth: vertical ? PanelGeometry.barButtonHeight : toggle.width + itemsClip.width + 8

    property bool hovered: false
    // open = the tray's icons show; closed = only the toggle (Settings.bar.trayOpen)
    readonly property bool open: Settings.bar.trayOpen ?? true

    ButtonBackground {
        id: buttonBackground
    }

    visible: repeater.count > 0

    TrayMenu {
        id: customTrayMenu
    }
   
    HoverHandler {
        id: trayHoverHandler
    }

    // arrow: always there, opens / closes the tray
    Item {
        transform: PressSquash { item: toggle; pressed: pressArea.pressed }
        id: toggle
        x: trayButton.vertical ? (parent.width - width) / 2 : 4
        y: trayButton.vertical ? 4 : (parent.height - height) / 2
        implicitHeight: trayButton.vertical ? toggleRow.height + 8 : Properties.iconSize
        implicitWidth: trayButton.vertical ? Properties.iconSize : toggleRow.width + 8

        Row {
            id: toggleRow
            anchors.centerIn: parent
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰅂"
                color: Properties.color
                font.family: Properties.fontFamily
                font.pixelSize: Properties.iconSize
                // points to where the icons go (right / down), back when open
                rotation: (trayButton.vertical ? 90 : 0) + (trayButton.open ? 180 : 0)
                Behavior on rotation { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
            }
        }

        MouseArea {
            id: pressArea
            anchors.fill: parent
            // clickable over the bar button's whole thickness, not only the icon's 18 px
            anchors.topMargin: trayButton.vertical ? 0 : -trayButton.hitPad
            anchors.bottomMargin: trayButton.vertical ? 0 : -trayButton.hitPad
            anchors.leftMargin: trayButton.vertical ? -trayButton.hitPad : 0
            anchors.rightMargin: trayButton.vertical ? -trayButton.hitPad : 0
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: toggle.scale = Properties.onEnteredTextScale
            onExited: toggle.scale = Properties.onExitedTextScale
            onPressed: toggle.scale = Anim.pressScale
            onReleased: toggle.scale = containsMouse ? Properties.onEnteredTextScale : Properties.onExitedTextScale
            onCanceled: toggle.scale = Properties.onExitedTextScale
            onClicked: toggle.flip()
        }
        function flip() { trayButton.open ? Settings.set("bar", "trayOpen", false) : Settings.reset("bar", "trayOpen") }
        LostClick { area: pressArea; onClicked: toggle.flip() }
        Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
    }

    // the tray's icons, slid in / out next to the toggle
    Item {
        id: itemsClip
        x: trayButton.vertical ? (parent.width - width) / 2 : toggle.x + toggle.width
        y: trayButton.vertical ? toggle.y + toggle.height : (parent.height - height) / 2
        // (across the bar it is `hitPad` bigger on both sides: the icons' click areas reach that far
        // and this item clips)
        height: trayButton.vertical ? (trayButton.open ? trayRow.height : 0) : trayRow.height + trayButton.hitPad * 2
        width: trayButton.vertical ? trayRow.width + trayButton.hitPad * 2 : (trayButton.open ? trayRow.width : 0)
        clip: true
        Behavior on width { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
        Behavior on height { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

        GridLayout {
            id: trayRow
            x: trayButton.vertical ? trayButton.hitPad : 0
            y: trayButton.vertical ? 0 : trayButton.hitPad
            flow: trayButton.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            columnSpacing: 0
            rowSpacing: 0
            opacity: trayButton.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Anim.button } }

            Repeater {
                id:repeater
                model: SystemTray.items
                delegate: Item {
                    transform: PressSquash { item: delegateItem; pressed: ma.pressed }
                    id: delegateItem
                    implicitHeight: trayButton.vertical ? Properties.iconSize + 10 : Properties.iconSize
                    implicitWidth: trayButton.vertical ? Properties.iconSize : Properties.iconSize + 10
                    

                    property bool hovered: ma.containsMouse

                    IconImage {
                        anchors.centerIn: parent
                        width: Properties.iconSize
                        height: Properties.iconSize
                        source: modelData.icon
                        layer.enabled: Looks.iconFilter
                        layer.effect: IconFilter {}
                    }

                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        // clickable over the bar button's whole thickness, not only the icon's 18 px
                        anchors.topMargin: trayButton.vertical ? 0 : -trayButton.hitPad
                        anchors.bottomMargin: trayButton.vertical ? 0 : -trayButton.hitPad
                        anchors.leftMargin: trayButton.vertical ? -trayButton.hitPad : 0
                        anchors.rightMargin: trayButton.vertical ? -trayButton.hitPad : 0
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

                        onEntered: delegateItem.scale = Properties.onEnteredTextScale
                        onExited: delegateItem.scale = Properties.onExitedTextScale
                        onPressed: delegateItem.scale = Anim.pressScale
                        onReleased: delegateItem.scale = containsMouse ? Properties.onEnteredTextScale : Properties.onExitedTextScale
                        onCanceled: delegateItem.scale = Properties.onExitedTextScale

                        onClicked: mouse => ma.act(mouse)
                        function act(mouse) {
                            // centre of this icon along the bar, in screen coordinates (the bar spans the screen)
                            const c = delegateItem.mapToItem(null, delegateItem.width / 2, delegateItem.height / 2)
                            const centerX = PanelGeometry.barVertical ? c.y : c.x

                            if (mouse.button === Qt.MiddleButton) {
                                modelData.secondaryActivate()
                                return
                            }
                            // right click, or left click on menu-only apps → our menu
                            if (mouse.button === Qt.RightButton || modelData.onlyMenu) {
                                if (modelData.hasMenu)
                                    customTrayMenu.toggleFor(modelData, (QsWindow.window as QsWindow)?.screen, centerX)
                                return
                            }
                            modelData.activate()
                        }

                        onWheel: function(wheel) {
                            if (modelData.scroll)
                                modelData.scroll(wheel.angleDelta.y, false)
                        }
                    }
                    LostClick { area: ma; onClicked: m => ma.act(m) }

                    // needs to be here for the individial tray icon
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
