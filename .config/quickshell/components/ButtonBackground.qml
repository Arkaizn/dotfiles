// qs/services/ButtonBackground.qml
import QtQuick
import qs.services

Item {
    id: root
    // corner radius of the background (BarButton: Tokens.radius.barButton)
    property int cornerRadius: Tokens.radius.button

    // Properties to pass in from the parent, setting here just that they exist
    property bool hovered: false
    property string iconText: ""
    property int iconSize: Properties.iconSize
    property color textColor: Properties.color
    property bool fontBold: Properties.fontBold
    property string fontFamily: Properties.fontFamily
    // a theme's button edge (ButtonEdge, ORV v10): the kind of button, its variant and keyboard focus
    property string variant: "default"
    property bool focused: false
    property string kind: height > 0 && height < 28 ? "small" : "button"
    // flat: a button inside a theme's icon strip (IconButton.stripped): no edge of its own, only a tint
    property bool flat: false
    property bool flatActive: false
    readonly property bool edged: edge.on || flat
    property bool pressed: false
    // a theme's button colours without an edge style of its own (Spider): the themed gradient (ButtonGradient)
    readonly property bool roleFilled: !edged && Colors.hasRole("button")
    readonly property bool solid: edge.solid || (roleFilled && face.bg.solid)
    // the text / icon colour on this background: onButton / onPrimary on a theme's solid fill, else `fallback`
    function contentColor(fallback) {
        if (!solid) return fallback
        if (variant === "primary" && Colors.hasRole("onPrimary")) return Colors.primaryText
        return Colors.hasRole("onButton") ? Colors.buttonText : fallback
    }

    // Item doesnt have implicit size so we use the text implicitwidth
    implicitWidth: text.implicitWidth
    implicitHeight: text.implicitHeight
    anchors.fill: parent
    anchors.margins: 0
    
    Behavior on scale {
        NumberAnimation {
            duration: Anim.button
            easing.type: Anim.standard
        } 
    }

    ButtonEdge { id: edge; wanted: !root.flat; kind: root.kind; variant: root.variant; hovered: root.hovered; pressed: root.pressed; focused: root.focused }
    Rectangle {
        visible: root.flat
        anchors.fill: parent
        color: root.flatActive ? Colors.alpha(Colors.frame, 0.22) : root.hovered ? Colors.alpha(Colors.frame, 0.12) : "transparent"
        border.width: root.focused ? 1 : 0
        border.color: Colors.gold
    }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.edged ? "transparent" : Colors.light ? Colors.neutral(1, 0.35) : Colors.dim(0.18)
        // a themed fill's hover outline in the theme's gold (Spider v2: yellow), else today's line
        border.color: root.roleFilled && root.hovered && Colors.hasRole("gold") ? Colors.gold : Colors.line(root.hovered ? 0.28 : 0.18)
        border.width: root.edged ? 0 : 1.5

        gradient: bg
        readonly property ButtonGradient bg: ButtonGradient {
            hovered: root.hovered
            pressed: root.pressed
            primary: root.variant === "primary"
            clear: root.edged
            }
        

        Text {
            id: text
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            text: root.iconText
            font.pixelSize: root.iconSize
            font.family: root.fontFamily
            font.bold: root.fontBold
            color: root.contentColor(root.textColor)
        }
    }
}
