import Quickshell
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.components

// The session overview, hanging from the bar under the agents chip (window,
// shape and animation from BarPopup; no IPC target of its own). One row per
// Claude Code session: state, name, where it runs, folder, when it started /
// finished. Data: services/Agents.qml (~/.claude/sessions, every 2 s while open).
BarPopup {
    id: root
    side: "at"
    panelWidth: 440
    maxHeight: Math.min(640, (screen?.height ?? 900) - 120)
    panelHeight: Math.min(col.implicitHeight + padding * 2, maxHeight)
    Behavior on panelHeight {
        enabled: root.shown && root.reveal === 1
        NumberAnimation { duration: Anim.medium; easing.type: Anim.standard }
    }

    function toggleAt(scr, x) {
        if (shown && (!scr || scr === screen)) { close(); return }
        atX = x
        open(scr)
    }
    // poll fast (and tick the times) only while it shows
    property bool _fast: false
    onOpening: if (!_fast) { _fast = true; Agents.showing(true) }
    onPopupClosed: if (_fast) { _fast = false; Agents.showing(false) }
    Component.onDestruction: if (_fast) Agents.showing(false)

    AgentsList {
        id: col
        anchors { left: parent.left; right: parent.right }
        maxListHeight: root.maxHeight - root.padding * 2 - 80
        active: root.shown
    }
}
