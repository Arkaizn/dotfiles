import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import ".."

// VPN tab of the Network page (services/Vpn.qml): Tailscale, NetBird and
// NetworkManager VPN / WireGuard profiles, each with its state and a switch.
// A profile row opens the profile editor on its VPN tab (split DNS, …).
ColumnLayout {
    id: sec
    spacing: Tokens.space.s14

    signal openProfiles()       // "import one" → the Profiles tab
    signal openProfile(string uuid)   // a profile row → its editor (VPN tab)

    // read the VPNs only while this tab shows
    property bool watching: false
    function watch(on) { if (on === watching) return; watching = on; Vpn.watchers += on ? 1 : -1 }
    onVisibleChanged: watch(visible)
    Component.onCompleted: watch(visible)
    Component.onDestruction: watch(false)

    function stateText(v) {
        if (!v.installed) return ""
        if (v.on) return "Connected"
        if (v.needsLogin || v.state === "NeedsLogin") return "Needs login"
        return { Stopped: "Off", Idle: "Off", Starting: "Starting…", Connecting: "Connecting…" }[v.state] ?? v.state
    }

    Text {
        font.family: Properties.fontFamily
        visible: Vpn.message !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: "󰀦 " + Vpn.message
        color: Colors.red
        font.pixelSize: Tokens.font.small
    }

    Section {
        Layout.fillWidth: true
        visible: Vpn.tailscale.installed
        title: "Tailscale"
        icon: "󰖂"
        SettingRow {
            first: true
            label: sec.stateText(Vpn.tailscale)
            desc: Vpn.tailscale.error || [Vpn.tailscale.tailnet, Vpn.tailscale.ip, Vpn.tailscale.peers].filter(x => x).join("  ·  ")
            ToggleSwitch {
                checked: Vpn.tailscale.on
                enabled: Vpn.busy === "" && Vpn.tailscale.state !== "NeedsLogin" && Vpn.tailscale.state !== "not running"
                onToggled: v => Vpn.setTailscale(v)
            }
        }
    }

    Section {
        Layout.fillWidth: true
        visible: Vpn.netbird.installed
        title: "NetBird"
        icon: "󰒄"
        SettingRow {
            first: true
            label: Vpn.busy === "netbird" ? (Vpn.netbird.needsLogin ? "Waiting for the login in the browser…" : "Switching…") : sec.stateText(Vpn.netbird)
            desc: Vpn.netbird.error || [Vpn.netbird.ip, Vpn.netbird.peers].filter(x => x).join("  ·  ")
            ActionButton {
                visible: Vpn.netbird.needsLogin === true
                icon: "󰍂"
                text: "Log in"
                interactive: Vpn.busy === ""
                onClicked: Vpn.setNetbird(true)
            }
            ToggleSwitch {
                visible: Vpn.netbird.needsLogin !== true
                checked: Vpn.netbird.on
                enabled: Vpn.busy === ""
                onToggled: v => Vpn.setNetbird(v)
            }
        }
    }

    Section {
        Layout.fillWidth: true
        title: "VPN and WireGuard profiles"
        icon: "󰌾"
        SettingRow {
            first: true
            visible: Vpn.profiles.length === 0
            label: "None yet"
            desc: "Import an OpenVPN or WireGuard file under Saved connections"
            ActionButton { icon: "󰋺"; text: "Saved connections"; onClicked: sec.openProfiles() }
        }
        Repeater {
            model: Vpn.profiles
            // the whole row opens the profile; the switch keeps its own click
            Pressable {
                id: prow
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: srow.implicitHeight
                tooltip: "Split DNS and settings"
                accessibleName: "Open " + modelData.name
                onClicked: sec.openProfile(modelData.uuid)
                // a wide row shrinks at most 8 px per side
                scale: pressed ? 1 - Math.min(1 - Anim.pressScale, 16 / Math.max(1, width)) : 1
                Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    anchors.leftMargin: Tokens.space.s6
                    anchors.rightMargin: Tokens.space.s6
                    radius: Tokens.radius.lg
                    color: prow.hovered ? Colors.fade(0.05) : "transparent"
                    Behavior on color { ColorAnimation { duration: Anim.fast } }
                }
                SettingRow {
                    id: srow
                    width: prow.width
                    first: prow.index === 0
                    label: prow.modelData.name
                    desc: (prow.modelData.type === "wireguard" ? "WireGuard" : "VPN") + (Vpn.busy === prow.modelData.uuid ? "  ·  switching…" : prow.modelData.active ? "  ·  connected" : "")
                    ToggleSwitch {
                        accessibleName: (prow.modelData.active ? "Disconnect " : "Connect ") + prow.modelData.name
                        checked: prow.modelData.active
                        enabled: Vpn.busy === ""
                        onToggled: v => Vpn.setProfile(prow.modelData.uuid, v)
                    }
                    Text {
                        text: "󰅂"
                        color: Colors.fade(prow.hovered ? 0.7 : 0.4)
                        font.pixelSize: Tokens.font.body
                        font.family: Properties.fontFamily
                        Behavior on color { ColorAnimation { duration: Anim.fast } }
                    }
                }
            }
        }
    }
}
