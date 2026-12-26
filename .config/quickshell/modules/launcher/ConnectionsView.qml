import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// Saved SSH / RDP / VNC connections (services/RemoteConnections.qml). Enter or a
// click connects. Reachability (a dot per row) is checked when the tab opens.
//
// Sibling of AppSearch.qml — same contract, so Launcher.qml can drive it the
// same way.
ColumnLayout {
    id: root

    property string query: ""
    property int maxHeight: 360
    property bool active: false

    signal closeRequested()

    spacing: Tokens.space.s8

    onActiveChanged: if (active) RemoteConnections.probe()

    // recent first, then by name; the query matches name, host, user and type
    readonly property var shown: {
        const q = query.trim().toLowerCase()
        return RemoteConnections.all
            .filter(c => q === "" || [c.name, c.host, c.user, c.type].concat(c.tags ?? []).some(x => x.toLowerCase().includes(q)))
            .sort((a, b) => (b.lastUsed - a.lastUsed) || a.name.localeCompare(b.name))
    }
    onShownChanged: list.currentIndex = shown.length > 0 ? 0 : -1

    function moveDown() { list.incrementCurrentIndex() }
    function moveUp() { list.decrementCurrentIndex() }
    function activateCurrent() {
        const c = shown[list.currentIndex]
        if (!c) return
        RemoteConnections.connect(c.id)
        root.closeRequested()
    }

    ListView {
        id: list
        // same wheel feel as the settings sidebar
        SmoothWheel { flick: list; step: 100 }
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(root.maxHeight, Math.max(root.shown.length, 1) * 52)
        clip: true
        model: root.shown
        highlightMoveDuration: 80
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property var c: modelData
            readonly property bool isCurrent: list.currentIndex === index
            readonly property string reach: RemoteConnections.reach[c.id] ?? ""
            width: list.width
            height: 52

            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: {
                    RemoteConnections.connect(cell.c.id)
                    root.closeRequested()
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.space.s2
                radius: 6
                color: rowCut.on ? "transparent" : rowFill
                border.color: cell.isCurrent ? Colors.fade(0.22) : "transparent"
                border.width: rowCut.on ? 0 : 0.5
                readonly property color rowFill: cell.isCurrent ? Colors.fade(0.13) : hover.hovered ? Colors.fade(0.08) : "transparent"
                CutCard { id: rowCut; fill: parent.rowFill; stroke: parent.border.color; strokeWidth: 0.5 }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Tokens.space.s12
                anchors.rightMargin: Tokens.space.s12
                spacing: Tokens.space.s12

                Text {
                    text: RemoteConnections.types[cell.c.type].icon
                    color: Colors.accent
                    font.pixelSize: Tokens.font.titleLarge
                    font.family: Properties.fontFamily
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s1
                    Text {
                        font.family: Properties.fontFamily
                        Layout.fillWidth: true
                        text: cell.c.name
                        color: cell.isCurrent ? Colors.ink : Colors.fade(0.85)
                        font.pixelSize: Tokens.font.label
                        font.weight: cell.isCurrent ? Font.Medium : Font.Normal
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: (cell.c.user ? cell.c.user + "@" : "") + cell.c.host
                              + (cell.c.port !== RemoteConnections.types[cell.c.type].port ? ":" + cell.c.port : "")
                        color: Colors.fade(0.45)
                        font.pixelSize: Tokens.font.caption
                        font.family: Properties.fontFamily
                        elide: Text.ElideRight
                    }
                }
                // from the Servers app: a badge, its groups as tags
                Text {
                    visible: (cell.c.tags ?? []).length > 0
                    text: (cell.c.tags ?? []).join(" · ")
                    color: Colors.fade(0.4)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }
                Rectangle {
                    visible: cell.c.managed === "servers"
                    implicitWidth: badge.implicitWidth + 12
                    implicitHeight: 18
                    radius: 9
                    color: Colors.alpha(Colors.accent, 0.15)
                    Text {
                        id: badge
                        anchors.centerIn: parent
                        text: "󰒋 Servers"
                        color: Colors.accent
                        font.pixelSize: Tokens.font.caption
                        font.family: Properties.fontFamily
                    }
                }
                Text {
                    visible: cell.c.managed !== "servers"
                    text: RemoteConnections.types[cell.c.type].name + (cell.c.password === "keyring" ? "  󰌋" : cell.c.password === "ask" ? "  󰌾" : "")
                    color: Colors.fade(0.4)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }
                // reachable? (port open)
                Rectangle {
                    implicitWidth: 8
                    implicitHeight: 8
                    radius: Tokens.radius.sm
                    visible: cell.reach !== ""
                    color: cell.reach === "up" ? Colors.green : cell.reach === "down" ? Colors.red : Colors.fade(0.3)
                    Behavior on color { ColorAnimation { duration: Anim.normal } }
                }
            }
        }

        Text {
            font.family: Properties.fontFamily
            anchors.centerIn: parent
            visible: root.shown.length === 0
            text: RemoteConnections.all.length === 0 ? "No saved connections: add or import them in Settings → Remote connections"
                                                : "No matching connections"
            color: Colors.fade(0.35)
            font.pixelSize: Tokens.font.body
        }
    }
}
