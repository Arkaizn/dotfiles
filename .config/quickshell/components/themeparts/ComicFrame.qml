import QtQuick
import qs.services

// popups.frame / dialogs.frame = "comic" (Spider-Man inspired, spider/v1 notifications, v2 dialogs; kit:
// notifHtml, .panel): comic halftone dots (9 px grid, white at 10 %) over the host's own card; a
// notification also gets a tilted name tag sticking out of its top edge (the app's name in blue; on a
// critical one "Uh-oh!" in yellow, and the card turns red). The tag needs room above the card
// (ThemeParts.LOOKS room). The hard offset shadow comes with the effects stage (shape.offsetShadow).
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool notification: host?.urgency !== undefined
    readonly property bool critical: host?.critical === true
    readonly property real radius: Properties.popupRadius
    readonly property color line: Colors.role("line", "#05060c")

    // critical: the card itself turns red
    Rectangle {
        visible: root.critical
        anchors.fill: parent
        radius: root.radius
        color: Qt.darker(Colors.accent, 1.15)
    }
    // the halftone, one tile repeated (cheap: one image)
    Image {
        anchors { fill: parent; margins: 2 }
        fillMode: Image.Tile
        smooth: false
        opacity: 0.10
        source: "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='9' height='9'><circle cx='4.5' cy='4.5' r='1.3' fill='white'/></svg>"
    }
    // the name tag
    Item {
        visible: root.notification
        x: 12; y: -11
        width: tag.implicitWidth + 16; height: tag.implicitHeight + 4
        rotation: -2
        Rectangle { x: 2; y: 2; width: parent.width; height: parent.height; color: root.line }       // its hard shadow
        Rectangle {
            anchors.fill: parent
            color: root.critical ? Colors.role("gold", Colors.warning) : Colors.role("accent2", Colors.info)
            border { width: 2; color: root.line }
        }
        Text {
            id: tag
            anchors.centerIn: parent
            text: root.critical ? "Uh-oh!" : (root.host?.appName ?? "")
            color: root.critical ? root.line : Colors.buttonText
            font { family: Properties.fontFamily; pixelSize: Tokens.font.micro; bold: true; capitalization: Font.AllUppercase; letterSpacing: 1 }
        }
    }
}
