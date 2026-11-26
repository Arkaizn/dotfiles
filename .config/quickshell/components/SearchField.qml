import QtQuick
import QtQuick.Controls
import qs.services

// Text field in the dark inner-card style of the dashboard: darker fill,
// soft card border that brightens on focus, an icon on the left and an
// animated clear button on the right.
//
//   SearchField {
//       placeholderText: "Search apps"
//       icon: "󰍉"                // "" for no icon
//       password: false          // dots instead of text
//   }
TextField {
    id: root

    property string icon: "󰍉"
    property bool password: false
    property bool clearable: !password
    property bool error: false          // red border + shake (e.g. wrong password)
    property color ink: "transparent"   // on a theme's paper: text, icon and underline in this ink
    readonly property bool inked: ink.a > 0
    function inkA(a) { return inked ? Colors.alpha(ink, a) : Colors.fade(a) }

    implicitHeight: Properties.buttonHeight + 4
    leftPadding: icon !== "" ? 38 : 14
    rightPadding: clearBtn.visible ? 34 : 14
    verticalAlignment: TextInput.AlignVCenter
    color: inked ? ink : Properties.color
    font.pixelSize: Tokens.font.body
    font.family: Properties.fontFamily
    selectionColor: Colors.fade(0.28)
    selectedTextColor: Colors.ink
    placeholderTextColor: inkA(0.5)
    echoMode: password ? TextInput.Password : TextInput.Normal
    passwordCharacter: "●"
    // spread the dots out a bit (only once something is typed, so the placeholder stays normal)
    font.letterSpacing: password && echoMode === TextInput.Password && text.length > 0 ? 6 : 0

    // shake when `error` goes true
    property real shakeX: 0
    transform: Translate { x: root.shakeX }
    onErrorChanged: if (error) shake.restart()
    SequentialAnimation {
        id: shake
        NumberAnimation { target: root; property: "shakeX"; to: -10; duration: 50 }
        NumberAnimation { target: root; property: "shakeX"; to: 10; duration: 70 }
        NumberAnimation { target: root; property: "shakeX"; to: -6; duration: 60 }
        NumberAnimation { target: root; property: "shakeX"; to: 4; duration: 50 }
        NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 40 }
    }

    background: FieldBackground { focused: root.activeFocus; hovered: hover.hovered; error: root.error; ink: root.ink }

    HoverHandler { id: hover; cursorShape: Qt.IBeamCursor }

    // leading icon
    Text {
        visible: root.icon !== ""
        anchors { left: parent.left; leftMargin: 13; verticalCenter: parent.verticalCenter }
        text: root.icon
        color: root.inkA(root.activeFocus ? 0.7 : 0.45)
        font.pixelSize: 15
        font.family: Properties.fontFamily
        scale: root.activeFocus ? 1.05 : 1
        Behavior on color { ColorAnimation { duration: Anim.normal } }
        Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.pop } }
    }

    // clear button, pops in once there's text
    Text {
        id: clearBtn
        visible: root.clearable && opacity > 0
        opacity: root.clearable && root.text.length > 0 ? 1 : 0
        scale: root.text.length > 0 ? 1 : 0.6
        anchors { right: parent.right; rightMargin: Tokens.space.s12; verticalCenter: parent.verticalCenter }
        text: "󰅖"
        color: clearMouse.containsMouse ? Colors.ink : Colors.fade(0.5)
        font.pixelSize: Tokens.font.label
        font.family: Properties.fontFamily
        Behavior on opacity { NumberAnimation { duration: Anim.normal } }
        Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.pop } }

        MouseArea {
            id: clearMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { root.text = ""; root.forceActiveFocus() }
        }
    }
}
