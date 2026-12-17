import QtQuick
import qs.components
import qs.services

// ServerRow's status dot; a soft pulse while it is checked / worked on, its state as a tooltip.
//   ServerRowDot { row: root }
Item {
    id: dot
    required property ServerRow row
    implicitWidth: row.dotSize; implicitHeight: row.dotSize
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: dot.row.statusColor
        Behavior on color { ColorAnimation { duration: Anim.medium } }
    }
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: Tokens.border.control
        border.color: dot.row.statusColor
        opacity: 0
        SequentialAnimation on scale {
            running: (dot.row.info.checking === true || dot.row.working) && Anim.ambient && dot.row.visible
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 2.4; duration: 900; easing.type: Anim.loop }
            PauseAnimation { duration: 200 }
        }
        SequentialAnimation on opacity {
            running: (dot.row.info.checking === true || dot.row.working) && Anim.ambient && dot.row.visible
            loops: Animation.Infinite
            NumberAnimation { from: 0.8; to: 0; duration: 900; easing.type: Anim.loop }
            PauseAnimation { duration: 200 }
        }
    }
    HoverHandler { id: dotHover; margin: 4 }
    HoverTip { text: dot.row.statusText; shown: dotHover.hovered }
}
