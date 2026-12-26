import QtQuick
import QtQuick.Layouts
import qs.services
import qs.services.lib
import qs.components

// One Claude Code session in the overview: state mark, name, where it runs
// (Claude app / Terminal / …), folder; on the right its state and when it
// started / finished, "Open folder", and for an idle one "Hide" (it comes
// back when it works again; Agents.hide).
Item {
    id: row
    property var agent: ({})
    property bool first: false
    property bool active: true
    readonly property string status: agent.status ?? "unknown"
    readonly property var times: agent.times ?? {}
    readonly property color tone: status === "working" ? Colors.accent
                                : status === "blocked" ? Colors.warning
                                : status === "done" ? Colors.success
                                : Colors.textMuted
    readonly property string timeText: AgentsLib.timeLabel(status, times, Agents.now)

    implicitHeight: content.implicitHeight + Tokens.space.rowPadV * 2

    Divider { visible: !row.first; anchors { left: parent.left; right: parent.right; top: parent.top } }

    RowLayout {
        id: content
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                  leftMargin: Tokens.space.s14; rightMargin: Tokens.space.s10 }
        spacing: Tokens.space.s10

        // state mark: turning while it works, a dot otherwise
        Item {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Tokens.space.s2
            implicitWidth: Tokens.icon.md; implicitHeight: Tokens.icon.md
            Spinner {
                anchors.centerIn: parent
                visible: row.status === "working"
                running: visible && row.active
                size: Tokens.icon.md
                color: row.tone
            }
            Rectangle {
                anchors.centerIn: parent
                visible: row.status !== "working"
                width: Tokens.space.s8; height: width; radius: height / 2
                color: row.status === "idle" || row.status === "unknown" ? "transparent" : row.tone
                border.width: row.status === "idle" || row.status === "unknown" ? Tokens.border.control : 0
                border.color: row.tone
                Behavior on color { ColorAnimation { duration: Anim.normal } }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s2
            Text {
                Layout.fillWidth: true
                text: row.agent.name ?? ""
                textFormat: Text.PlainText
                color: Colors.textPrimary
                font.pixelSize: Tokens.font.body
                font.weight: Font.DemiBold
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: row.agent.title ?? ""
                textFormat: Text.PlainText
                color: Colors.textSecondary
                font.pixelSize: Tokens.font.small
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: AgentsLib.folderLabel(row.agent.cwd ?? "", Agents.home) || "folder unknown"
                textFormat: Text.PlainText
                color: Colors.textMuted
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                elide: Text.ElideMiddle
            }
        }

        // state + time
        ColumnLayout {
            Layout.alignment: Qt.AlignTop
            spacing: Tokens.space.s2
            Text {
                Layout.alignment: Qt.AlignRight
                text: AgentsLib.stateLabel(row.status, row.agent.rawStatus ?? "")
                color: row.status === "idle" || row.status === "unknown" ? Colors.textSecondary : row.tone
                font.pixelSize: Tokens.font.small
                font.weight: Font.DemiBold
                font.family: Properties.fontFamily
                Behavior on color { ColorAnimation { duration: Anim.normal } }
            }
            Text {
                Layout.alignment: Qt.AlignRight
                visible: row.timeText !== ""
                text: row.timeText
                color: Colors.textMuted
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                font.features: Tokens.font.tnum
                HoverHandler { id: timeHover }
                HoverTip { shown: timeHover.hovered; text: AgentsLib.timeTip(row.status, row.times, Agents.now) }
            }
        }

        IconButton {
            Layout.alignment: Qt.AlignVCenter
            icon: Icons.get("files.bookmark")
            tooltip: (row.agent.cwd ?? "") === "" ? "Folder unknown"
                   : AgentsLib.isScratch(row.agent.cwd) ? "Open its scratch folder in Files"
                   : "Open " + AgentsLib.shortPath(row.agent.cwd, Agents.home) + " in Files"
            interactive: (row.agent.cwd ?? "") !== ""
            onClicked: Agents.openFolder(row.agent.cwd)
        }

        // the slot stays on every row, so the buttons line up; the ✕ only on idle ones
        Item {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: hideButton.implicitWidth
            implicitHeight: hideButton.implicitHeight
            Layout.minimumWidth: implicitWidth
            IconButton {
                id: hideButton
                visible: row.status === "idle"
                icon: "󰅖"
                tooltip: "Hide from the list (back when it works again)"
                onClicked: Agents.hide(row.agent.key ?? "")
            }
        }
    }
}
