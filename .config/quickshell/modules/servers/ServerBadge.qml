import QtQuick
import qs.components
import qs.services

// The one rectangle of the Servers app: a state on a card's top edge ("reboot needed",
// "GitLab failed", "+2"), a word in the list, a tag under the tiles. A plain rectangle,
// not a pill. No click; `tip` shows on hover. An empty `text` hides it (it shrinks away),
// a new text makes it pop (not with `steady`: a countdown ticks without popping). Given a
// `width` smaller than its text needs, the text is cut ("…").
//
//   ServerBadge { text: "reboot needed"; tone: Colors.warning; tip: "Needs a reboot" }
//   ServerBadge { text: b.text; tone: b.color; tip: b.tip; strong: true }   // on the card's edge
//   ServerBadge { text: "#media"; tone: Colors.accent; small: true }
Rectangle {
    id: root

    property string text: ""
    property color tone: Colors.accent
    property string tip: ""
    // corner variant: an opaque tinted fill, so it can sit on the card's edge
    property bool strong: false
    property bool small: false
    // the text changes all the time (a countdown): no pop per change
    property bool steady: false

    readonly property bool on: text !== ""
    // the last text stays while it shrinks away
    property string shownText: text
    onTextChanged: {
        if (text === "") return
        const was = shownText
        shownText = text
        if (was !== text && !steady && scale > 0.9) pop.restart()
    }

    readonly property int pad: small ? Tokens.space.s6 : Tokens.space.s8
    implicitWidth: Math.ceil(label.implicitWidth) + 2 * pad
    implicitHeight: small ? Tokens.space.s16 + Tokens.space.s2 : Tokens.space.s20 + Tokens.space.s2
    radius: Tokens.radius.sm
    color: strong ? Qt.tint(Colors.background, Colors.alpha(tone, 0.24)) : Colors.alpha(tone, 0.14)
    border.width: Tokens.border.thin
    border.color: Colors.alpha(tone, strong ? 0.6 : 0.3)
    Behavior on color { ColorAnimation { duration: Anim.fast } }
    Behavior on border.color { ColorAnimation { duration: Anim.fast } }

    visible: opacity > 0
    opacity: on ? 1 : 0
    scale: on ? 1 : 0.6
    Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
    Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: root.on ? Anim.pop : Anim.exit } }
    SequentialAnimation {
        id: pop
        NumberAnimation { target: root; property: "scale"; to: 1.12; duration: Anim.instant; easing.type: Anim.standard }
        NumberAnimation { target: root; property: "scale"; to: 1; duration: Anim.normal; easing.type: Anim.pop }
    }

    Text {
        id: label
        anchors.centerIn: parent
        width: Math.min(implicitWidth, root.width - 2 * root.pad)
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: root.shownText
        color: root.tone
        font.pixelSize: root.small ? Tokens.font.micro : Tokens.font.caption
        font.bold: true
        font.family: Properties.fontFamily
        font.features: Tokens.font.tnum
        Behavior on color { ColorAnimation { duration: Anim.fast } }
    }

    HoverHandler { id: hover }
    HoverTip { text: root.tip; shown: root.tip !== "" && hover.hovered }
}
