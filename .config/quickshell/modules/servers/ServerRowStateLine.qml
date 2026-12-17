import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// ServerRow's State cell: what it is doing or what is up with it, in words.
//   ServerRowStateLine { row: root; Layout.fillWidth: true }
RowLayout {
    id: line
    required property ServerRow row
    spacing: Tokens.space.s6
    Spinner { visible: line.row.working && !line.row.task.waiting; running: visible; size: Tokens.font.small }
    ServerRowLabel {
        visible: line.row.working
        text: line.row.working ? line.row.task.title : ""
        color: Colors.accent
        font.bold: true
        elide: Text.ElideNone
    }
    ServerRowLabel {
        Layout.fillWidth: true
        text: (line.row.stateIcon !== "" ? line.row.stateIcon + " " : "") + line.row.stateText
        color: line.row.working ? Colors.textSecondary : (line.row.words.color ?? Colors.textSecondary)
    }
    HoverHandler { id: stateHover }
    HoverTip { text: line.row.stateTip; shown: stateHover.hovered && text !== "" }
}
