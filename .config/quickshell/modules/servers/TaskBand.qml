import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// The running task of a server card: a band between the tiles and the bottom line. It
// grows in when a task starts and shrinks away when it ends, so the card grows with it.
// `task` is ServerRuns.taskOf(name): its title, the step ("5 of 8 · Packages") or what
// it waits for ("waits for r-arch1"). `gap`: the room above it (part of the growing).
//
//   TaskBand { Layout.fillWidth: true; task: ServerRuns.taskOf(name); narrow: card.narrow }
Item {
    id: root

    property var task: null
    property bool narrow: false
    property int gap: Tokens.space.s10

    readonly property bool on: task !== null && task !== undefined
    // the last task stays while the band shrinks away
    property var shownTask: task
    onTaskChanged: if (on) shownTask = task
    readonly property bool waiting: shownTask?.waiting === true
    readonly property color tone: waiting ? Colors.fade(0.6) : Colors.accent

    implicitHeight: on ? gap + band.implicitHeight : 0
    visible: implicitHeight > 0.5
    opacity: on ? 1 : 0
    clip: true
    Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

    Rectangle {
        id: band
        y: root.gap
        width: parent.width
        implicitHeight: Tokens.size.controlSmall + Tokens.space.s2
        height: implicitHeight
        radius: Tokens.radius.md
        color: Colors.alpha(root.tone, 0.10)
        border.width: Tokens.border.thin
        border.color: Colors.alpha(root.tone, 0.26)
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.space.s8
            anchors.rightMargin: Tokens.space.s8
            spacing: Tokens.space.s6
            Spinner {
                visible: !root.waiting
                running: root.on && !root.waiting
                size: Tokens.font.small
                color: Colors.accent
            }
            Text {
                visible: root.waiting
                text: "󰔟"
                color: Colors.textSecondary
                font.pixelSize: Tokens.font.small
                font.family: Properties.fontFamily
            }
            Text {
                text: root.shownTask?.title ?? ""
                color: root.waiting ? Colors.textSecondary : Colors.accent
                font.pixelSize: Tokens.font.caption
                font.bold: true
                font.family: Properties.fontFamily
                Behavior on color { ColorAnimation { duration: Anim.fast } }
            }
            Text {
                Layout.fillWidth: true
                text: !root.shownTask ? "" : root.waiting ? (root.shownTask.text ?? "")
                    : root.narrow && (root.shownTask.short ?? "") !== "" ? root.shownTask.short : (root.shownTask.text ?? "")
                color: Colors.textSecondary
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                font.features: Tokens.font.tnum
                elide: Text.ElideRight
            }
        }
        HoverHandler { id: hover }
        HoverTip { text: root.shownTask ? (root.shownTask.title ?? "") + ": " + (root.shownTask.text ?? "") : ""; shown: root.on && hover.hovered }
    }
}
