import QtQuick
import qs.components
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import "CalUtil.js" as U

// List of the next 60 days that have events, grouped by day.
Item {
    id: root

    property date cursor: new Date()
    signal eventClicked(var ev, Item item)
    signal dayOpened(date day)

    readonly property var groups: {
        const out = []
        const first = U.dayStart(cursor)
        for (let i = 0; i < 60; i++) {
            const d = U.addDays(first, i)
            const evs = CalendarStore.eventsOn(d).slice().sort((a, b) =>
                (U.fullDay(b, d) - U.fullDay(a, d)) || a.start - b.start)
            if (evs.length) out.push({ day: d, events: evs })
        }
        return out
    }

    Text {
        anchors.centerIn: parent
        visible: root.groups.length === 0
        text: CalendarStore.accounts.length === 0 ? "Add a calendar account to see your events"
                                                   : "Nothing planned in the next 60 days"
        color: Colors.fade(0.4)
        font.pixelSize: Tokens.font.body
        font.family: Properties.fontFamily
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        spacing: Tokens.space.s10
        boundsBehavior: Flickable.StopAtBounds
        model: root.groups
        rightMargin: Tokens.space.s14
        ScrollBar.vertical: SlimScrollBar {}
        SmoothWheel { flick: list; step: 140 }

        delegate: RowLayout {
            id: group
            required property var modelData
            readonly property bool today: U.isToday(modelData.day)
            width: ListView.view.width - 14
            spacing: Tokens.space.s14

            // date block
            Item {
                Layout.preferredWidth: 74
                Layout.alignment: Qt.AlignTop
                implicitHeight: dateCol.implicitHeight + 8
                Column {
                    id: dateCol
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: Tokens.space.s6
                    Text {
                        anchors.right: parent.right
                        text: group.modelData.day.getDate()
                        color: group.today ? Colors.accent : U.weekday(group.modelData.day) >= 5 ? Colors.fade(0.6) : Colors.ink
                        font.pixelSize: 26
                        font.bold: true
                        font.family: Properties.fontFamily
                    }
                    Text {
                        anchors.right: parent.right
                        text: group.today ? "Today" : U.dayShort[U.weekday(group.modelData.day)] + " · " + U.monthNames[group.modelData.day.getMonth()].slice(0, 3)
                        color: group.today ? Colors.accent : Colors.fade(0.5)
                        font.pixelSize: Tokens.font.caption
                        font.bold: true
                        font.family: Properties.fontFamily
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.dayOpened(group.modelData.day)
                }
            }

            // events card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: rows.implicitHeight + 8
                radius: Tokens.radius.card
                color: Colors.card
                border.width: Properties.panelBorderWidth
                border.color: group.today ? Colors.alpha(Colors.accent, 0.4) : Properties.cardBorder

                Column {
                    id: rows
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.s4 }

                    Repeater {
                        model: group.modelData.events
                        Rectangle {
                            id: row
                            transform: PressSquash { item: row; pressed: rowMouse.pressed; inside: true }
                            required property var modelData
                            required property int index
                            readonly property color calColor: CalendarStore.calendarMap[modelData.calendar]?.color ?? Colors.accent
                            readonly property bool past: !modelData.allDay && modelData.end < Date.now()
                            readonly property bool picked: CalendarStore.isSelected(modelData.id)
                            width: rows.width
                            height: 50
                            radius: Tokens.radius.lg
                            color: picked ? Colors.alpha(Colors.accent, 0.14)
                                 : rowMouse.containsMouse ? Colors.fade(0.06) : "transparent"
                            border.width: picked ? 1.5 : 0
                            border.color: Colors.accent
                            Behavior on color { ColorAnimation { duration: Anim.fast } }
                            opacity: past ? 0.5 : 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.space.s12
                                anchors.rightMargin: Tokens.space.s12
                                spacing: Tokens.space.s12

                                Text {
                                    Layout.preferredWidth: 118
                                    text: U.fmtRange(row.modelData, group.modelData.day)
                                    color: Colors.fade(0.7)
                                    font.pixelSize: Tokens.font.caption
                                    font.family: Properties.fontFamily
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    Layout.preferredWidth: 4
                                    Layout.preferredHeight: 30
                                    radius: Tokens.radius.xs
                                    color: row.calColor
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Tokens.space.s1
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.title
                                        color: Colors.ink
                                        font.pixelSize: Tokens.font.body
                                        font.bold: true
                                        font.family: Properties.fontFamily
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: [row.modelData.location, CalendarStore.calendarMap[row.modelData.calendar]?.name]
                                              .filter(x => x).join("  ·  ")
                                        color: Colors.fade(0.45)
                                        font.pixelSize: Tokens.font.caption
                                        font.family: Properties.fontFamily
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    visible: row.modelData.recurring
                                    text: "󰑖"
                                    color: Colors.fade(0.35)
                                    font.pixelSize: Tokens.font.body
                                    font.family: Properties.fontFamily
                                }
                            }
                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: m => {
                                    if (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) CalendarStore.toggleSelect(row.modelData)
                                    else root.eventClicked(row.modelData, row)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
