import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.services.lib
import qs.components

// The session overview's content (AgentsPanel hangs it from the bar): a header
// that says what's going on, the loading / empty / error states, and one
// AgentRow per Claude Code session in a card. Rows are a ListModel synced by
// key, so they fade in, fade out and slide to their new place instead of being
// rebuilt. Under the card: how many idle sessions are hidden, with "Show".
ColumnLayout {
    id: list_
    // the most the card of rows may take before it scrolls
    property real maxListHeight: 480
    // the panel is showing: working rows spin only then (a hidden window keeps animations ticking)
    property bool active: true
    spacing: Tokens.space.s10

    // ── the list as a ListModel, synced by key, so rows animate in / out / to their place ──
    ListModel { id: rows }
    function sync() {
        const want = Agents.agents
        const keys = want.map(a => a.key)
        for (let i = rows.count - 1; i >= 0; i--)
            if (keys.indexOf(rows.get(i).akey) < 0) rows.remove(i)
        for (let i = 0; i < want.length; i++) {
            let at = -1
            for (let j = i; j < rows.count; j++) if (rows.get(j).akey === want[i].key) { at = j; break }
            if (at < 0) rows.insert(i, { akey: want[i].key })
            else if (at !== i) rows.move(at, i, 1)
        }
    }
    Connections { target: Agents; function onAgentsChanged() { list_.sync() } }
    Component.onCompleted: sync()

    // ── header: what's going on, in words ──
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s6
        spacing: Tokens.space.s8
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s2
            Text {
                Layout.fillWidth: true
                // the specific thing ("5 sessions · 2 working"); the empty / error
                // states below say it themselves, so the title stays plain then
                text: Agents.state === "ok" && Agents.count > 0 ? Agents.summary : "Claude Code sessions"
                textFormat: Text.PlainText
                color: Colors.textPrimary
                font.pixelSize: Tokens.font.title
                font.weight: Font.DemiBold
                font.family: Properties.fontFamily
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: Agents.state === "ok" && Agents.count > 0
                text: "Every Claude Code session · updates every 2 s"
                color: Colors.textMuted
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
        }
        IconButton {
            Layout.alignment: Qt.AlignTop
            icon: "󰑐"
            tooltip: "Refresh now"
            busy: Agents.state === "loading"
            onClicked: Agents.refresh()
        }
    }

    // ── loading / missing / error / empty ──
    EmptyState {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.space.s12
        Layout.bottomMargin: Tokens.space.s16
        visible: Agents.state !== "ok" || Agents.count === 0
        readonly property bool allHidden: Agents.state === "ok" && Agents.hiddenCount > 0
        loading: Agents.state === "loading"
        icon: Agents.state === "ok" ? Icons.get("agents") : "󰀦"
        tone: Agents.state === "error" ? "error" : "normal"
        text: Agents.state === "loading" ? "Looking for sessions…"
            : Agents.state === "missing" ? "Claude Code hasn't run here yet"
            : Agents.state === "error" ? "Couldn't read the sessions"
            : allHidden ? "Nothing working right now"
            : "No Claude sessions running"
        hint: Agents.state === "error" ? Agents.error
            : Agents.state === "missing" ? "Sessions show up here once Claude Code runs (in the Claude app or a terminal)"
            : allHidden ? AgentsLib.hiddenLabel(Agents.hiddenCount) + "; they come back when they work again"
            : "Sessions you open in the Claude app or start with claude in a terminal show up here"
        actionText: Agents.state === "error" ? "Retry" : allHidden ? "Show them" : ""
        onAction: allHidden ? Agents.showHidden() : Agents.refresh()
    }

    // ── the agents ──
    Card {
        id: card
        cut: true
        visible: Agents.state === "ok" && Agents.count > 0
        Layout.fillWidth: true
        implicitHeight: list.height
        readonly property real maxListH: list_.maxListHeight
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, card.maxListH)
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            model: rows
            ScrollBar.vertical: SlimScrollBar {}
            delegate: AgentRow {
                width: ListView.view.width
                // the row's data by key, so it follows every poll without re-creating the row
                required property string akey
                required property int index
                agent: Agents.agents.find(a => a.key === akey) ?? ({})
                first: index === 0
                active: list_.active
            }
            add: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Anim.normal; easing.type: Anim.standard }
                NumberAnimation { property: "x"; from: Tokens.space.s12; to: 0; duration: Anim.medium; easing.type: Anim.standard }
            }
            remove: Transition {
                NumberAnimation { property: "opacity"; to: 0; duration: Anim.normal; easing.type: Anim.exit }
            }
            move: Transition {
                NumberAnimation { property: "y"; duration: Anim.medium; easing.type: Anim.emphasized }
            }
            displaced: Transition {
                NumberAnimation { property: "y"; duration: Anim.medium; easing.type: Anim.emphasized }
                NumberAnimation { property: "opacity"; to: 1; duration: Anim.fast }
            }
        }
    }

    // ── hidden idle sessions: how many, and the way back ──
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s6
        visible: Agents.state === "ok" && Agents.count > 0 && Agents.hiddenCount > 0
        spacing: Tokens.space.s8
        Text {
            Layout.fillWidth: true
            text: AgentsLib.hiddenLabel(Agents.hiddenCount)
            color: Colors.textMuted
            font.pixelSize: Tokens.font.caption
            font.family: Properties.fontFamily
            elide: Text.ElideRight
        }
        ActionButton {
            variant: "ghost"
            icon: "󰈈"
            text: "Show"
            tooltip: "Put the hidden sessions back in the list"
            onClicked: Agents.showHidden()
        }
    }
}
