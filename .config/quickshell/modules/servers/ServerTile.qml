import QtQuick
import qs.components
import qs.services

// One number of a server card: packages, containers or security updates. A big count
// with its word under it; "0" and "–" (nothing known) are quiet. `pill`: a small mark
// top right (the containers that wait for a restart). `faded`: the number is the last
// known one and may be out of date (scan failed, rescan).
//
//   ServerTile { value: "20"; label: "packages"; tip: "20 package updates" }
//   ServerTile { value: "3"; label: "security"; tone: Colors.red }
Rectangle {
    id: root

    property string value: "0"
    property string label: ""
    property color tone: Colors.ink
    property string tip: ""
    property bool faded: false
    property bool narrow: false
    property string pill: ""
    property color pillTone: Colors.orange

    readonly property bool zero: value === "0" || value === "–"
    readonly property int pad: narrow ? Tokens.space.s8 : Tokens.space.s10 + Tokens.space.s1

    implicitHeight: Tokens.size.row + Tokens.space.s16
    radius: Tokens.radius.md
    color: zero ? Colors.fade(0.025) : Colors.fillSubtle
    border.width: Tokens.border.thin
    border.color: zero ? Colors.divider : Colors.lineSubtle
    Behavior on color { ColorAnimation { duration: Anim.fast } }
    Behavior on border.color { ColorAnimation { duration: Anim.fast } }

    // a new number pops (not while the card is being built)
    property bool ready: false
    Component.onCompleted: ready = true
    onValueChanged: if (ready) pop.restart()
    SequentialAnimation {
        id: pop
        NumberAnimation { target: number; property: "scale"; to: 1.12; duration: Anim.instant; easing.type: Anim.standard }
        NumberAnimation { target: number; property: "scale"; to: 1; duration: Anim.normal; easing.type: Anim.pop }
    }

    Text {
        id: number
        x: root.pad
        y: Tokens.space.s2 + Tokens.space.s1
        transformOrigin: Item.Left
        text: root.value
        color: root.zero ? Colors.textDisabled : root.tone
        opacity: root.faded && !root.zero ? 0.5 : 1
        font.pixelSize: Tokens.font.display
        font.bold: true
        font.family: Properties.fontFamily
        font.features: Tokens.font.tnum
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
    }
    Text {
        x: root.pad
        width: root.width - 2 * root.pad + Tokens.space.s4
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.space.s6
        text: root.label
        color: root.zero ? Colors.textFaint : Colors.textSecondary
        font.pixelSize: root.narrow ? Tokens.font.micro : Tokens.font.caption
        font.family: Properties.fontFamily
        elide: Text.ElideRight
        Behavior on color { ColorAnimation { duration: Anim.fast } }
    }
    ServerBadge {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.space.s6
        small: true
        text: root.pill
        tone: root.pillTone
    }

    HoverHandler { id: hover }
    HoverTip { text: root.tip; shown: root.tip !== "" && hover.hovered }
}
