import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import ".."

// Overview tab of the Network page: where you are right now and where to go.
// "You are on": every active connection (not the hidden virtual ones), a row
// opens everything about that network (the profile editor). "Go to": the other
// tabs and the network tools by what one wants to do, in plain words.
//   OverviewSection { page: netPage; onOpenTab: t => …; onOpenProfile: uuid => …; onOpenTools: … }
ColumnLayout {
    id: sec
    spacing: Tokens.space.s14

    required property var page
    signal openTab(string tab)
    signal openProfile(string uuid)
    signal openTools()

    // active connections, real ones first (a VPN after the link it runs over)
    readonly property var active: Network.connections.filter(c => {
        if (!c.active || c.type === "loopback") return false
        const dev = Network.devices.find(d => d.name === c.device)
        return !(dev && sec.page.isHidden(dev))
    }).sort((a, b) => sec.rank(a) - sec.rank(b) || a.name.localeCompare(b.name))
    function rank(c) { return c.type === "vpn" || c.type === "wireguard" ? 1 : 0 }
    function where(c) {
        const dev = Network.devices.find(d => d.name === c.device)
        const ip = dev && dev.ip4 && dev.ip4.length ? String(dev.ip4[0]).replace(/\/\d+$/, "") : ""
        return [Network.typeLabel(c.type), c.device, ip].filter(x => x).join("  ·  ")
    }

    Section {
        Layout.fillWidth: true
        title: "You are on"
        icon: "󰖩"
        SettingRow {
            first: true
            visible: sec.active.length === 0
            label: !Network.networking ? "Networking is off" : "Not connected"
            desc: !Network.networking ? "Switch it on under Switches, below" : "Join a Wi-Fi network or plug in a cable"
            ActionButton { icon: "󰖩"; text: "Wi-Fi"; onClicked: sec.openTab("wifi") }
        }
        Repeater {
            model: sec.active
            SettingRow {
                required property var modelData
                required property int index
                first: index === 0
                label: modelData.name
                desc: sec.where(modelData)
                ActionButton {
                    objectName: "overviewOpen" + index
                    icon: Network.typeIcon(modelData.type)
                    text: "Everything about it"
                    tooltip: "Login, address, DNS and the rest of this network's settings"
                    onClicked: sec.openProfile(modelData.uuid)
                }
            }
        }
    }

    SectionTitle { text: "Go to" }

    // tiles side by side (three across, two when the page is narrow), not a list
    GridLayout {
        id: tiles
        Layout.fillWidth: true
        columns: width < 520 ? 2 : 3
        columnSpacing: Tokens.space.s14
        rowSpacing: Tokens.space.s14
        uniformCellWidths: true
        uniformCellHeights: true

        readonly property var places: [
            { key: "Wifi", icon: "󰖩", title: "Wi-Fi", desc: "Join a network, saved ones, a login", tab: "wifi" },
            { key: "Devices", icon: "󰈀", title: "Cable and devices", desc: "Fixed or automatic address, DHCP lease", tab: "interfaces" },
            { key: "Vpn", icon: "󰖂", title: "VPN", desc: "Tailscale, NetBird, WireGuard, split DNS", tab: "vpn" },
            { key: "Saved", icon: "󰒓", title: "Saved connections", desc: "Every network's settings, add or import", tab: "profiles" },
            { key: "Dns", icon: "󰇖", title: "DNS and names", desc: "Encrypted DNS, test a name, the hostname", tab: "dns" },
            { key: "Tools", icon: "󰛳", title: "Check the connection", desc: "Ping, traceroute, speed test", tab: "" }
        ]
        Repeater {
            model: tiles.places
            NavTile {
                required property var modelData
                objectName: "overview" + modelData.key
                Layout.fillWidth: true
                Layout.fillHeight: true
                icon: modelData.icon
                title: modelData.title
                desc: modelData.desc
                onClicked: modelData.tab !== "" ? sec.openTab(modelData.tab) : sec.openTools()
            }
        }
    }
}
