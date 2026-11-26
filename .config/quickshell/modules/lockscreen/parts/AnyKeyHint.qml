import QtQuick
import qs.services

// "Press any key" with a lock icon, pulsing; fades out when the password view
// opens. Position it with anchors (horizontalCenter, bottom).
Column {
    id: root

    property string text: "Press any key to unlock"
    // a second, smaller line (a theme's words + a usable FIDO2 key: "or touch your YubiKey"); "" = none
    property string subText: ""
    // a theme's words are set in the theme's font (Properties.fontFamily), today's in the system font
    property bool themed: false
    property bool show: true            // the setting; hidden anyway while `auth`
    property bool auth: false

    spacing: Tokens.space.s6
    opacity: auth || !show ? 0 : 1
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 250 } }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: "󰌾"
        color: "white"
        font.pixelSize: Tokens.font.headline
        font.family: Properties.fontFamily
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.text
        textFormat: Text.PlainText
        color: Colors.onWallpaper(0.7)
        font.pixelSize: Tokens.font.body
        font.family: root.themed ? Properties.fontFamily : Qt.application.font.family
        SequentialAnimation on opacity {
            running: Anim.ambient   // reduce motion: no breathing
            loops: Animation.Infinite
            NumberAnimation { to: 0.35; duration: 1400; easing.type: Anim.loop }
            NumberAnimation { to: 1; duration: 1400; easing.type: Anim.loop }
        }
    }
    Text {
        visible: root.subText !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.subText
        textFormat: Text.PlainText
        color: Colors.onWallpaper(0.5)
        font.pixelSize: Tokens.font.caption
        font.family: Properties.fontFamily
    }
}
