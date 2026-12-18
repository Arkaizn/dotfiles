import Quickshell
import QtQuick
import qs.services
import qs.components

// The Claude Code sessions running on this machine (services/Agents.qml): the
// robot and how many there are, a dot while one works (accent) or waits for an
// approval (warning). Click: the overview panel under the chip. Hidden while
// Claude Code has never run here (no ~/.claude/sessions). Static on purpose:
// nothing here animates per frame (Gotchas → per-frame redraws).
BarButton {
    id: chip

    visible: Agents.state !== "missing"
    text: Icons.get("agents") + (Agents.count > 0 ? " " + Agents.count : "")
    textColor: Agents.state === "error" ? Colors.danger : Properties.color

    Component.onCompleted: Agents.acquire()
    Component.onDestruction: Agents.release()

    Rectangle {
        Component.onCompleted: parent = chip
        readonly property color tone: Agents.blocked > 0 ? Colors.warning : Colors.accent
        visible: Agents.blocked > 0 || Agents.working > 0
        anchors { top: parent.top; right: parent.right; margins: Tokens.space.s4 }
        width: 8; height: width
        radius: height / 2
        color: tone
        Behavior on color { ColorAnimation { duration: Anim.normal } }
    }

    onClicked: {
        const c = chip.mapToItem(null, chip.width / 2, chip.height / 2)
        panel.toggleAt((QsWindow.window as QsWindow)?.screen, PanelGeometry.barVertical ? c.y : c.x)
    }

    AgentsPanel { id: panel }
}
