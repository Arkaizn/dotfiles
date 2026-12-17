import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// Username + password for a Wi-Fi with a login (802.1X, spec 007), sliding open
// in the control center's network row (in place of the PSK prompt). Defaults:
// PEAP + MSCHAPv2, system certificates (Decision 4); "More options" opens
// Settings → Wi-Fi with this network filled in. The password only lives in the
// field until the call returns; it goes to Network on stdin, never argv.
//   mode "new" (not saved yet) | "retry" (saved, login failed: new password is
//   saved) | "once" (saved with "ask every time": used for this connect only)
Item {
    id: root
    property bool open: false
    property string ssid: ""
    property string uuid: ""
    property string mode: "new"
    property string identity: ""          // pre-filled (a saved profile's username)
    signal done()
    signal cancelled()

    property bool working: false
    property string error: ""
    property string details: ""
    readonly property var form: Object.assign(EapLogin.defaults(), { identity: user.text })
    readonly property bool ready: user.text.trim() !== "" && pw.text !== "" && !working && !Network.busy

    Layout.fillWidth: true
    Layout.preferredHeight: open ? col.implicitHeight : 0
    visible: Layout.preferredHeight > 0.5
    clip: Math.abs(Layout.preferredHeight - col.implicitHeight) > 0.5     // only while sliding
    Behavior on Layout.preferredHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

    // opened: start clean, focus the first empty field
    onOpenChanged: {
        if (!open) { pw.text = ""; return }
        error = ""
        details = ""
        pw.text = ""
        // after the row's bindings (mode, identity) have settled
        Qt.callLater(() => {
            user.text = root.identity
            ;(user.text === "" ? user : pw).forceActiveFocus()
        })
    }

    function connect() {
        if (!ready) return
        const p = pw.text
        pw.text = ""                       // the QML copy goes now
        root.error = ""
        root.details = ""
        root.working = true
        const cb = (ok, kind, text, newUuid, details) => {
            root.working = false
            if (ok) { root.done(); return }
            root.error = text
            root.details = details !== text ? details : ""
            pw.forceActiveFocus()
        }
        if (root.mode === "retry") Network.setLogin(root.uuid, root.ssid, user.text, p, cb)
        else if (root.mode === "once") Network.connectOnce(root.uuid, root.ssid, p, cb)
        else Network.joinLogin(root.form, p, { ssid: root.ssid }, cb)
    }

    ColumnLayout {
        id: col
        width: root.width
        spacing: Tokens.space.s4
        opacity: root.open ? 1 : 0
        y: root.open ? 0 : -8
        Behavior on opacity { NumberAnimation { duration: Anim.normal } }
        Behavior on y { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

        SearchField {
            id: user
            objectName: "ccLoginUser"
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            placeholderText: "Username"
            icon: "󰀄"
            clearable: false
            readOnly: root.mode === "once"
            font.pixelSize: Tokens.font.small
            onAccepted: pw.forceActiveFocus()
            Keys.onEscapePressed: root.cancelled()
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s6
            SearchField {
                id: pw
                objectName: "ccLoginPassword"
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                placeholderText: "Password"
                icon: "󰌾"
                password: !showPw.on
                error: root.error !== ""
                font.pixelSize: Tokens.font.small
                onAccepted: root.connect()
                onTextEdited: root.error = ""
                Keys.onEscapePressed: root.cancelled()
            }
            IconButton {
                id: showPw
                property bool on: false
                implicitWidth: 28; implicitHeight: 28
                active: on
                icon: on ? "󰈈" : "󰈉"
                tooltip: on ? "Hide password" : "Show password"
                onClicked: on = !on
            }
            IconButton {
                implicitWidth: 28; implicitHeight: 28
                visible: root.mode === "new"
                icon: "󰒓"
                tooltip: "More options (method, certificate, server domain)"
                onClicked: {
                    Network.joinRequest = { ssid: root.ssid, security: "wpa-eap", identity: user.text }
                    root.cancelled()
                    Panels.close("controlCenter")
                    Panels.call("settings", "openPage", "wifi")
                }
            }
            IconButton {
                implicitWidth: 28; implicitHeight: 28
                icon: root.working ? "󰔟" : "󰄬"
                tooltip: "Connect"
                interactive: root.ready
                onClicked: root.connect()
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.working ? "Connecting…" : root.error !== "" ? root.error
                : root.mode === "new" ? "Checks the server against the system's certificates. Add the server domain under More options if your school names one."
                : root.mode === "once" ? "Not stored: asked every time" : ""
            color: root.error !== "" && !root.working ? Colors.red : root.mode === "new" && !root.working ? Colors.warning : Colors.fade(0.5)
            font.pixelSize: Tokens.font.micro
            font.family: Properties.fontFamily
            wrapMode: Text.WordWrap
        }
        Text {
            Layout.fillWidth: true
            visible: root.details !== "" && !root.working
            text: "Details: " + root.details
            color: Colors.fade(0.45)
            font.pixelSize: Tokens.font.micro
            font.family: Properties.fontFamily
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
            maximumLineCount: 2
        }
    }
}
