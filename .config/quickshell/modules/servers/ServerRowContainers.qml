import QtQuick
import qs.components
import qs.services

// ServerRow's containers with a new image, and what an update leaves alone beside it
// ("+ AIO", "+ N plain"). `words`: with "container(s)" after the number (narrow row).
//   ServerRowContainers { row: root; words: true }
Row {
    id: box
    required property ServerRow row
    property bool words: false
    spacing: Tokens.space.s6
    readonly property var aio: row.dead ? null : row.badge("aio")
    readonly property var plain: row.dead ? null : row.badge("plain")
    ServerRowNum { row: box.row; anchors.verticalCenter: parent.verticalCenter; n: box.row.info.containers ?? 0; one: box.words ? "container" : ""; many: box.words ? "containers" : "" }
    ServerRowLabel {
        id: extra
        readonly property var b: box.aio ?? box.plain
        anchors.verticalCenter: parent.verticalCenter
        visible: b !== null
        text: box.aio ? "+ AIO" : box.plain ? "+ " + (box.row.info.plainNew ?? 0) + " plain" : ""
        color: b && b.tone !== "grey" ? b.color : Colors.textMuted
        HoverHandler { id: extraHover }
        HoverTip { text: extra.b?.tip ?? ""; shown: extraHover.hovered && text !== "" }
    }
}
