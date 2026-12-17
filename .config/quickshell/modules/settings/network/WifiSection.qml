import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."

// Wi-Fi tab of the Network page: the saved networks (auto-connect, priority,
// forget; password, login and the rest in the profile editor) and joining a
// network, hidden or in range, also with a login (JoinNetworkForm).
ColumnLayout {
    id: sec
    spacing: Tokens.space.s14

    signal editProfile(string uuid)      // → the profile editor (password, …)

    // highest priority first, then the most recently used
    readonly property var saved: Network.connections.filter(c => c.type === "802-11-wireless")
        .sort((a, b) => (b.priority - a.priority) || (b.timestamp - a.timestamp))

    function lastUsed(ts) {
        if (!ts) return "never used"
        const days = Math.floor((Date.now() / 1000 - ts) / 86400)
        return days < 1 ? "used today" : days === 1 ? "used yesterday" : days < 60 ? "used " + days + " days ago" : "last used " + Format.day(ts * 1000)
    }

    function setPriority(c, n) {
        Network.modify(c.uuid, { "connection.autoconnect-priority": n }, "", ok => { if (!ok) Network.say("Could not change the priority", true) })
    }

    ConfirmArm { id: arm }

    Section {
        Layout.fillWidth: true
        title: "Saved networks"
        icon: "󰖩"
        SettingRow {
            first: true
            visible: sec.saved.length === 0
            label: "None yet"
            desc: "Networks you connect to are saved here"
        }
        Repeater {
            model: sec.saved
            SettingRow {
                id: srow
                required property var modelData
                required property int index
                first: index === 0
                label: modelData.name
                readonly property var login: Network.wifiLogins[modelData.uuid]?.mgmt === "wpa-eap" ? Network.wifiLogins[modelData.uuid] : null
                desc: [modelData.active ? "connected" : sec.lastUsed(modelData.timestamp),
                       srow.login ? "login" + (srow.login.identity !== "" ? " · " + srow.login.identity : "") : "",
                       modelData.autoconnect ? "priority " + modelData.priority : ""].filter(x => x).join("  ·  ")
                IconButton {
                    visible: srow.modelData.autoconnect
                    icon: "󰁝"
                    tooltip: "Higher priority"
                    interactive: !Network.busy
                    onClicked: sec.setPriority(srow.modelData, srow.modelData.priority + 1)
                }
                IconButton {
                    visible: srow.modelData.autoconnect
                    icon: "󰁅"
                    tooltip: "Lower priority"
                    interactive: !Network.busy
                    onClicked: sec.setPriority(srow.modelData, srow.modelData.priority - 1)
                }
                ToggleSwitch {
                    checked: srow.modelData.autoconnect
                    enabled: !Network.busy
                    onToggled: v => Network.modify(srow.modelData.uuid, { "connection.autoconnect": v ? "yes" : "no" }, "",
                                                   ok => { if (!ok) Network.say("Could not change auto-connect", true) })
                }
                IconButton {
                    icon: "󰏫"
                    tooltip: srow.login ? "Login and more" : "Password and more"
                    onClicked: sec.editProfile(srow.modelData.uuid)
                }
                IconButton {
                    icon: "󰆴"
                    tooltip: arm.armed === srow.modelData.uuid ? "Click again to forget" : "Forget"
                    active: arm.armed === srow.modelData.uuid
                    interactive: !Network.busy
                    onClicked: if (arm.confirm(srow.modelData.uuid)) Network.remove(srow.modelData.uuid, srow.modelData.name)
                }
            }
        }
        SettingRow {
            visible: sec.saved.length > 1
            label: "Order"
            desc: "With auto-connect on, the network with the highest priority in range is joined first"
        }
    }

    // joining: Personal / Open (Network.joinHidden) and Enterprise (spec 007)
    JoinNetworkForm {}
}
