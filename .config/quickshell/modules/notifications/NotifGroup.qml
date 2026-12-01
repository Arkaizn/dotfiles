import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// ── One app's notifications in the center ──
// Header (icon, app name, count, time) + its notifications. Collapsed it
// shows only the newest one; the expand button drops down the rest.
// Delegate of NotificationsSection's Repeater over Notifs.groupModel.
Item {
    id: root

    required property var model
    required property int index

    readonly property int itemCount: model.items.count
    readonly property bool expanded: model.expanded
    readonly property bool closing: model.closing
    // a rule keeps this app's popups away (Notifs.muteApp / the settings page)
    readonly property bool muted: Notifs.isMuted(model.appName)
    readonly property int gap: 8

    // 0 → collapsed slot, 1 → fully open
    property real reveal: 0

    height: (card.height + gap) * reveal
    clip: true

    Component.onCompleted: {
        reveal = Qt.binding(() => root.closing ? 0 : 1)
        card.x = Qt.binding(() => root.closing ? root.width * 0.6 : 0)
    }

    Behavior on reveal {
        NumberAnimation { duration: Anim.medium; easing.type: Anim.standard }
    }

    Rectangle {
        id: card
        width: root.width
        height: col.implicitHeight + 20
        radius: Tokens.radius.xl
        color: cardCut.on ? "transparent" : Colors.card
        border.width: cardCut.on ? 0 : Tokens.border.panel
        border.color: headerHover.hovered ? Colors.fade(0.18) : Properties.cardBorder
        // the theme's cut corners (TH-D12); off with Blur
        CutCard { id: cardCut; fill: Colors.card; stroke: card.border.color; strokeWidth: Tokens.border.panel }

        // slide in from the right on add, out to the right on removal
        x: 60
        opacity: root.reveal

        Behavior on border.color { ColorAnimation { duration: Anim.fast } }
        Behavior on x { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.s10 }

            // ── Header ────────────────────────────────────────
            Item {
                width: parent.width
                height: 40

                HoverHandler { id: headerHover }

                // Whole header toggles the dropdown (when there's something to drop down)
                MouseArea {
                    anchors.fill: parent
                    enabled: root.itemCount > 1
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Notifs.toggleGroup(root.model.appName)
                }

                RowLayout {
                    anchors.fill: parent
                    spacing: Tokens.space.s10

                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        radius: 9
                        // a theme's plain icon (ORV v10: decorations.groupIcon "plain"): no box
                        readonly property bool plain: (Looks.parts.decorations ?? {}).groupIcon === "plain"
                        color: plain ? "transparent" : Colors.fade(0.13)

                        Image {
                            id: appIconImg
                            anchors.fill: parent
                            anchors.margins: 5
                            source: root.model.appIcon
                            sourceSize: Qt.size(48, 48)
                            fillMode: Image.PreserveAspectFit
                        }
                        // Fallback: the shell's own icon for it (Notifs.glyphFor), else the app name's first letter
                        Text {
                            visible: appIconImg.status !== Image.Ready
                            anchors.centerIn: parent
                            text: root.model.glyph || (root.model.appName || "?").charAt(0).toUpperCase()
                            color: parent.plain ? Colors.frame : root.model.glyph ? Colors.accent : Colors.fade(0.8)
                            font { bold: !root.model.glyph; pixelSize: root.model.glyph ? 17 : 15; family: Properties.fontFamily }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s1

                        Text {
                            text: root.model.appName
                            color: Colors.fade(0.9)
                            font { family: Properties.fontFamily; bold: true; pixelSize: Tokens.font.body }
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            font.family: Properties.fontFamily
                            text: (root.itemCount > 1 ? root.itemCount + " notifications · " : "")
                                  + Notifs.relativeTime(root.model.time) + (root.muted ? " · muted" : "")
                            color: Colors.fade(0.44)
                            font.pixelSize: Tokens.font.caption
                        }
                    }

                    // Expand / collapse the dropdown
                    NotifActionButton {
                        visible: root.itemCount > 1
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: 52
                        active: root.expanded
                        label: (root.expanded ? "" : "") + "  " + root.itemCount
                        fontSize: 11
                        onClicked: Notifs.toggleGroup(root.model.appName)
                    }

                    // Mute / unmute the app (Settings → Notifications → Per-app rules)
                    NotifActionButton {
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: 32
                        visible: root.model.appName !== "Unknown"
                        active: root.muted
                        label: root.muted ? "󰂛" : "󰂚"
                        fontSize: 12
                        tooltip: root.muted ? "Unmute " + root.model.appName + ": popups again"
                                            : "Mute " + root.model.appName + ": no more popups (still listed here)"
                        onClicked: root.muted ? Notifs.unmuteApp(root.model.appName) : Notifs.muteApp(root.model.appName)
                    }

                    // Clear this app's notifications
                    NotifActionButton {
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: 32
                        label: "✕"
                        onClicked: Notifs.dismissGroup(root.model.appName)
                    }
                }
            }

            // ── Notifications (newest first) ──────────────────
            Repeater {
                model: root.model.items

                NotifItem {
                    width: col.width
                    groupExpanded: root.expanded
                }
            }
        }
    }
}
