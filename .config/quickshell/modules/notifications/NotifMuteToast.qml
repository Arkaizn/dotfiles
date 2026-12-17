import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services

// "<app> muted · Undo" under the popups, after muting an app from a popup
// (Notifs.mutePopup → Notifs.muteNote). Same pill as Mail's undo toast. Stays
// a few seconds, then fades and its slot closes; Undo puts the rules back as they were.
Item {
    id: root

    property int side: 1                       // 1: popups on the right, -1: on the left
    readonly property var note: Notifs.muteNote
    property string app: ""
    property var held: null                    // the note itself, for an exact Undo (Notifs.undoMute)
    property bool shown: false

    width: parent ? parent.width : 0
    height: shown ? pill.height + Tokens.space.s8 : 0
    clip: true
    Behavior on height { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

    onNoteChanged: {
        if (!note) { shown = false; return }
        app = note.app
        held = note
        shown = true
        stay.restart()
    }
    Timer { id: stay; interval: 6000; onTriggered: root.leave() }
    // fade first, then let go of the note (the popup window may hide with it)
    function leave() { shown = false; release.restart() }
    Timer { id: release; interval: Math.max(1, Anim.medium); onTriggered: if (!root.shown) Notifs.muteNote = null }

    Rectangle {
        id: pill
        anchors.top: parent.top
        anchors.right: root.side > 0 ? parent.right : undefined
        anchors.left: root.side < 0 ? parent.left : undefined
        width: row.implicitWidth + 30
        height: 42
        radius: 21
        color: Colors.surfacePopover
        border.width: Properties.panelBorderWidth
        border.color: Properties.panelBorder
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : 0.92
        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
        Behavior on scale { NumberAnimation { duration: Anim.medium; easing.type: Anim.pop } }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Tokens.space.s10
            Text {
                text: "󰂛  " + root.app + " muted"
                color: Colors.ink
                font.pixelSize: Tokens.font.small
                font.family: Properties.fontFamily
            }
            ActionButton {
                text: "Undo"
                tooltip: "Show " + root.app + "'s popups again"
                onClicked: { Notifs.undoMute(root.held); root.leave() }
            }
        }
    }
}
