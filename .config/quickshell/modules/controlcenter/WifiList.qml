import Quickshell
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Networking
import qs.components
import qs.services
import qs.services.lib

// Wi-Fi network list: scan, connect (with password prompt), disconnect, forget.
// Networks with a login (WPA-Enterprise / 802.1X) get username + password
// instead (WifiLoginForm, spec 007): Quickshell's connectWithPsk refuses them.
ColumnLayout {
    id: root

    property var device: null          // WifiDevice
    property bool active: false        // scan only while the list is shown
    readonly property int maxListHeight: 260

    spacing: Tokens.space.s6

    // keep scanning while open
    Binding {
        target: root.device
        property: "scannerEnabled"
        value: root.active
        when: root.device !== null
    }

    function strength(n) {
        const s = n.signalStrength ?? 0
        return s > 1 ? s / 100 : s
    }
    function signalIcon(n) {
        const s = strength(n)
        if (s > 0.75) return "󰤨"
        if (s > 0.5) return "󰤥"
        if (s > 0.25) return "󰤢"
        return "󰤟"
    }

    // connected first, then saved, then by signal
    readonly property var networks: (device?.networks?.values ?? [])
        .filter(n => n.name && n.name.length > 0)
        .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (strength(b) - strength(a)))

    property string passwordFor: ""    // network name currently asking for a password
    property string errorFor: ""
    // network with the login form open: { name, mode, uuid, identity }
    property var loginAsk: null

    // saved profiles' logins are read when the list opens (no watcher keeps them fresh)
    onActiveChanged: if (active) { Network.refresh(); Network.readWifiLogins() }

    // Quickshell's WifiSecurityType → its name (EapLogin.securityKind)
    function secName(t) {
        switch (t) {
        case WifiSecurityType.Open: return "Open"
        case WifiSecurityType.WpaEap: return "WpaEap"
        case WifiSecurityType.Wpa2Eap: return "Wpa2Eap"
        case WifiSecurityType.Wpa3SuiteB192: return "Wpa3SuiteB192"
        case WifiSecurityType.DynamicWep: return "DynamicWep"
        case WifiSecurityType.Leap: return "Leap"
        default: return "Personal"
        }
    }
    // reasons that mean "the login didn't work" (not: out of range). Quickshell 0.3.2's
    // ConnectionFailReason has only Unknown, NoSecrets, WifiClientDisconnected,
    // WifiClientFailed, WifiAuthTimeout, WifiNetworkLost.
    function loginFailed(reason) {
        return [ConnectionFailReason.NoSecrets, ConnectionFailReason.WifiClientDisconnected,
                ConnectionFailReason.WifiClientFailed, ConnectionFailReason.WifiAuthTimeout].includes(reason)
    }
    function askLogin(name, mode, uuid, identity) {
        root.passwordFor = ""
        root.loginAsk = { name: name, mode: mode, uuid: uuid ?? "", identity: identity ?? "" }
    }

    RowLayout {
        Layout.fillWidth: true
        Text {
            font.family: Properties.fontFamily
            Layout.fillWidth: true
            text: NetLink.fallback ? "Restart the shell to list networks"  // NetworkManager wasn't up when it started
                : !Networking.wifiEnabled ? "Wi-Fi is off"
                : root.networks.length === 0 ? "Scanning…"
                : root.networks.length + " networks"
            color: Colors.fade(0.55)
            font.pixelSize: Tokens.font.caption
        }
        IconButton {
            implicitWidth: 26; implicitHeight: 26
            icon: "󰒓"
            tooltip: "Saved networks, hidden network"
            onClicked: { Panels.close("controlCenter"); Panels.call("settings", "openPage", "wifi") }
        }
    }

    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(list.implicitHeight, root.maxListHeight)
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: SlimScrollBar {}

        ColumnLayout {
            id: list
            width: parent.width
            spacing: Tokens.space.s4

            Repeater {
                model: Networking.wifiEnabled ? root.networks : []

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    readonly property var net: modelData
                    readonly property bool secured: net.security !== WifiSecurityType.Open
                    readonly property bool busy: net.stateChanging
                    readonly property bool askingPassword: root.passwordFor === net.name
                    readonly property string kind: EapLogin.securityKind(root.secName(net.security))
                    // the saved profile NetworkManager would use (login networks)
                    readonly property var saved: net.known ? Network.loginFor(net.name) : null
                    readonly property bool isLogin: kind === "login" || saved?.mgmt === "wpa-eap"
                    readonly property bool unsupported: kind === "unsupported" && !net.known

                    Layout.fillWidth: true
                    implicitHeight: rowCol.implicitHeight + 12
                    radius: Tokens.radius.lg
                    color: net.connected ? Colors.fade(0.12)
                         : rowMouse.containsMouse ? Colors.fade(0.07) : "transparent"
                    Behavior on color { ColorAnimation { duration: Anim.instant } }

                    function activate() {
                        if (net.connected || busy) return
                        root.errorFor = ""
                        if (unsupported) { root.errorFor = net.name; return }
                        if (isLogin) {
                            if (!net.known) root.askLogin(net.name, "new")
                            // "ask every time": the form, never nm-applet's dialog
                            else if (saved?.flags === 2) root.askLogin(net.name, "once", saved.uuid, saved.identity)
                            else { root.loginAsk = null; net.connect() }
                            return
                        }
                        root.loginAsk = null
                        if (net.known || !secured) net.connect()
                        else { root.passwordFor = net.name; pw.text = ""; pw.forceActiveFocus() }
                    }

                    Connections {
                        target: row.net
                        function onConnectionFailed(reason) {
                            root.errorFor = row.net.name
                            if (row.isLogin) {
                                // a saved login that stopped working: ask again (the form, not the PSK prompt)
                                if (row.saved && root.loginFailed(reason))
                                    root.askLogin(row.net.name, row.saved.flags === 2 ? "once" : "retry", row.saved.uuid, row.saved.identity)
                                return
                            }
                            if (reason === ConnectionFailReason.NoSecrets) {
                                root.loginAsk = null
                                root.passwordFor = row.net.name
                                pw.forceActiveFocus()
                            }
                        }
                        function onConnectedChanged() {
                            if (row.net.connected && root.passwordFor === row.net.name) root.passwordFor = ""
                            if (row.net.connected && root.loginAsk?.name === row.net.name) root.loginAsk = null
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: row.net.connected || row.unsupported ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: row.activate()
                    }

                    ColumnLayout {
                        id: rowCol
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Tokens.space.s10; rightMargin: Tokens.space.s6 }
                        spacing: Tokens.space.s6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.space.s8

                            Text {
                                text: root.signalIcon(row.net)
                                color: Colors.ink
                                font.pixelSize: 15
                                font.family: Properties.fontFamily
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    font.family: Properties.fontFamily
                                    Layout.fillWidth: true
                                    text: row.net.name
                                    color: Colors.ink
                                    font.pixelSize: Tokens.font.small
                                    font.bold: row.net.connected
                                    elide: Text.ElideRight
                                }
                                Text {
                                    font.family: Properties.fontFamily
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: row.busy ? (row.net.connected ? "Disconnecting…" : "Connecting…")
                                        : row.unsupported ? "This network's login type isn't supported here"
                                        : root.errorFor === row.net.name ? "Connection failed"
                                        : row.net.connected ? "Connected"
                                        : row.net.known ? (row.isLogin ? "Saved · login" : "Saved")
                                        : row.isLogin ? "Needs a username and password" : ""
                                    color: root.errorFor === row.net.name && !row.busy && !row.unsupported ? Colors.red : Colors.fade(0.5)
                                    font.pixelSize: Tokens.font.micro
                                }
                            }
                            Text {
                                visible: row.secured
                                text: "󰌾"
                                color: Colors.fade(0.45)
                                font.pixelSize: Tokens.font.caption
                                font.family: Properties.fontFamily
                            }
                            IconButton {
                                visible: row.net.connected
                                implicitWidth: 26; implicitHeight: 26
                                icon: "󰖪"
                                tooltip: "Disconnect"
                                onClicked: row.net.disconnect()
                            }
                            IconButton {
                                visible: row.net.known
                                implicitWidth: 26; implicitHeight: 26
                                icon: "󰆴"
                                tooltip: "Forget"
                                onClicked: row.net.forget()
                            }
                        }

                        // password prompt
                        RowLayout {
                            Layout.fillWidth: true
                            visible: row.askingPassword && !row.isLogin
                            spacing: Tokens.space.s6

                            SearchField {
                                id: pw
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                placeholderText: "Password"
                                icon: "󰌾"
                                password: !showPw.on
                                font.pixelSize: Tokens.font.small
                                onAccepted: connectBtn.clicked()
                                Keys.onEscapePressed: root.passwordFor = ""
                            }
                            IconButton {
                                id: showPw
                                property bool on: false
                                implicitWidth: 28; implicitHeight: 28
                                active: on
                                icon: on ? "󰈈" : "󰈉"
                                tooltip: "Show password"
                                onClicked: on = !on
                            }
                            IconButton {
                                id: connectBtn
                                implicitWidth: 28; implicitHeight: 28
                                icon: "󰄬"
                                tooltip: "Connect"
                                interactive: pw.text.length >= 8
                                onClicked: {
                                    root.errorFor = ""
                                    row.net.connectWithPsk(pw.text)
                                }
                            }
                        }

                        // username + password (networks with a login)
                        WifiLoginForm {
                            open: root.loginAsk !== null && root.loginAsk.name === row.net.name
                            ssid: row.net.name
                            mode: root.loginAsk?.name === row.net.name ? root.loginAsk.mode : "new"
                            uuid: root.loginAsk?.name === row.net.name ? root.loginAsk.uuid : ""
                            identity: root.loginAsk?.name === row.net.name ? root.loginAsk.identity : ""
                            onDone: { root.loginAsk = null; root.errorFor = "" }
                            onCancelled: root.loginAsk = null
                        }
                    }
                }
            }
        }
    }
}
