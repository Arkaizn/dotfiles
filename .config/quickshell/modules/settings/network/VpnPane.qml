import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."
import "Net.js" as Net

// "VPN" tab of the profile editor (VPN and WireGuard profiles): split DNS,
// what resolved uses right now, a lookup test and the tunnel's connection
// settings. Everything is a draft of the editor (`ed.set`), applied with its
// apply bar and safe apply. Logic: services/lib/SplitDns.js.
//   VpnPane { editor: <ProfileEditor> }
ColumnLayout {
    id: vp
    required property var editor
    readonly property var ed: editor
    Layout.fillWidth: true
    spacing: Tokens.space.s16

    // ── State ───────────────────────────────────────────────────────────────
    readonly property var keys: ["ipv4.dns", "ipv6.dns", "ipv4.dns-search", "ipv6.dns-search", "ipv4.method", "ipv6.method",
                                 "ipv4.never-default", "ipv6.never-default", "ipv4.dns-priority", "ipv6.dns-priority"]
    // the profile's values, drafts included
    readonly property var values: {
        const o = {}
        for (const k of keys) if (k in ed.orig) o[k] = ed.val(k)
        return o
    }
    readonly property var st: SplitDns.state(values)
    readonly property string name: ed.val("connection.id") || "this VPN"
    readonly property bool wg: ed.type === "wireguard"
    readonly property bool hasV6: "ipv6.method" in ed.orig && !["disabled", "ignore"].includes(ed.val("ipv6.method"))

    // the mode picked in the switch wins until it's reflected in the drafts
    // ("Only these domains" with no domain yet is still "off" when stored)
    property string picked: ""
    readonly property string mode: picked !== "" ? picked : st.mode
    property var lastDomains: []          // brought back when switching Off → domains
    // (cleared when the drafts are applied or discarded, or the profile reloads)
    onStChanged: if (st.domains.length > 0) lastDomains = st.domains
    Connections {
        target: vp.ed
        function onOrigChanged() { vp.picked = ""; vp.readsAtLoad = Network.dnsReads; Network.dnsStatus() }
        // Discard / Apply empty the drafts; picking a mode that adds no draft yet doesn't
        function onEditsChanged() {
            if (vp.ed.changeCount === 0 && vp.draftCount > 0) vp.picked = ""
            vp.draftCount = vp.ed.changeCount
        }
    }
    property int draftCount: 0
    // "Saved, not active yet" only from a status read that finished after the last load
    property int readsAtLoad: -1
    readonly property bool freshStatus: Network.dnsReads > readsAtLoad
    readonly property var savedState: {
        const o = {}
        for (const k of keys) if (k in ed.orig) o[k] = ed.raw(k)
        return SplitDns.state(o)
    }

    // DNS handed out by the VPN server (plugin VPNs; WireGuard pushes none)
    readonly property var peerDns: !ed.isActive ? []
        : (ed.active["IP4.DNS"] ?? []).concat(ed.active["IP6.DNS"] ?? []).filter(s => s !== "" && !st.servers.includes(s))
    readonly property bool statusOk: Network.dnsState !== null && Network.dnsState.ok === true
    readonly property var link: ed.isActive && statusOk ? SplitDns.findLink(Network.dnsState, ed.tunnelIf) : null
    readonly property var warnings: SplitDns.warnings({
        st: st, dnsMode: Network.dnsMode, globalDnsOn: Network.globalDns.servers.length > 0,
        status: statusOk ? Network.dnsState : null, tunnelIf: ed.tunnelIf, peerDns: peerDns
    })
    readonly property bool dnsChanged: keys.some(k => ed.changed(k) && /dns/.test(k))

    function write(mode, servers, domains, clearServers) {
        const ch = SplitDns.writeChanges(values, { mode: mode, servers: servers, domains: domains, clearServers: !!clearServers })
        for (const k of Object.keys(ch)) ed.set(k, ch[k])
    }
    function pickMode(m) {
        picked = m
        write(m, st.servers, m === "off" ? [] : (st.domains.length > 0 ? st.domains : lastDomains))
    }
    function setDomains(list) {
        if (list.some(d => SplitDns.norm(d) === ".")) { picked = "all"; write("all", st.servers, list.filter(d => SplitDns.norm(d) !== ".")) }
        else {
            // the last domain removed: stay on "Only these domains" (the warning says what's missing)
            if (list.length === 0 && mode === "domains") picked = "domains"
            write(mode, st.servers, list)
        }
    }

    // resolved's state: now, every 5 s while shown, and after every load
    Timer {
        running: vp.visible
        interval: 5000
        repeat: true
        triggeredOnStart: true
        onTriggered: Network.dnsStatus()
    }

    component Value: Text {
        Layout.maximumWidth: 360
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.Wrap
        color: Colors.fade(0.75)
        font.pixelSize: Tokens.font.small
        font.family: Properties.fontFamily
    }

    // ── Split DNS ───────────────────────────────────────────────────────────
    Section {
        Layout.fillWidth: true
        title: "Split DNS"
        icon: "󰇖"
        SettingRow {
            first: true
            wide: true
            label: "Use " + vp.name + "'s DNS for"
            desc: vp.mode === "off" ? "Nothing: every lookup uses your normal DNS"
                : vp.mode === "domains" ? "Only the domains below; everything else uses your normal DNS"
                : "Every lookup, while it's connected"
            changed: vp.dnsChanged
            Segmented {
                options: [{ label: "Off", value: "off" }, { label: "Only these domains", value: "domains", icon: "󰇖" },
                          { label: "All lookups", value: "all", icon: "󰖟" }]
                value: vp.mode
                onEdited: v => vp.pickMode(v)
            }
        }
        Reveal {
            open: vp.mode !== "off"
            SettingRow {
                wide: true
                label: "DNS servers"
                desc: vp.peerDns.length > 0 ? "The VPN server also hands out " + vp.peerDns.join(", ")
                    : vp.hasV6 ? "IPv4 or IPv6 addresses, e.g. 192.0.2.1" : "e.g. 192.0.2.1"
                changed: vp.ed.changed("ipv4.dns") || vp.ed.changed("ipv6.dns")
                ListField {
                    Layout.fillWidth: true
                    values: vp.st.servers
                    placeholder: vp.peerDns.length > 0 ? vp.peerDns[0] : "Add a DNS server"
                    validate: s => vp.hasV6 || !s.includes(":") ? Net.ip(s) : "this profile has no IPv6"
                    onEdited: l => vp.write(vp.mode, l, vp.st.domains)
                }
            }
        }
        Reveal {
            open: vp.mode === "domains"
            SettingRow {
                wide: true
                label: "Domains"
                desc: "Names under these go to the servers above, e.g. example.com (also *.example.com). Reverse zones like 2.0.192.in-addr.arpa work too."
                changed: vp.ed.changed("ipv4.dns-search") || vp.ed.changed("ipv6.dns-search")
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s8
                    ListField {
                        Layout.fillWidth: true
                        values: vp.st.domains
                        placeholder: "example.com"
                        validate: SplitDns.domainOk
                        normalize: s => s.trim().replace(/^~/, "")
                        onEdited: l => vp.setDomains(l)
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s6
                        Repeater {
                            model: vp.st.servers.map(s => SplitDns.reverseZone(s)).filter(z => z !== null)
                                       .filter((z, i, a) => a.findIndex(y => y.zone === z.zone) === i)
                                       .filter(z => !vp.st.domains.some(d => SplitDns.norm(d) === z.zone))
                            ActionButton {
                                required property var modelData
                                icon: "󰐕"
                                text: "Reverse zone for " + modelData.net
                                tooltip: "Add " + modelData.zone + ", so addresses in " + modelData.net + " get their names from this server"
                                onClicked: vp.write(vp.mode, vp.st.servers, vp.st.domains.concat([modelData.zone]))
                            }
                        }
                    }
                }
            }
        }
        Reveal {
            open: vp.mode === "off" && vp.st.servers.length > 0
            SettingRow {
                label: "Servers kept"
                desc: vp.st.servers.join(", ") + " stay in the profile"
                ActionButton {
                    icon: "󰆴"
                    text: "Clear servers too"
                    onClicked: vp.write("off", [], [], true)
                }
            }
        }
        SettingRow {
            visible: vp.st.plain.length > 0
            label: "Also a search suffix"
            desc: vp.st.plain.join(", ") + ": short names are tried with " + (vp.st.plain.length === 1 ? "it" : "these") + ". Kept as they are."
            ActionButton {
                icon: "󰩟"
                text: "IPv4 tab"
                onClicked: vp.ed.setTab(vp.values["ipv4.method"] === "disabled" ? "ipv6" : "ipv4")
            }
        }
        // what happens, in plain words
        Text {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.space.s16
            Layout.rightMargin: Tokens.space.s16
            Layout.bottomMargin: Tokens.space.s12
            wrapMode: Text.Wrap
            text: vp.mode === "domains" && vp.st.domains.length === 0 ? "Add the domains that should be looked up through " + vp.name + "."
                : SplitDns.summary(Object.assign({}, vp.st, { mode: vp.mode }), vp.name)
            color: Colors.fade(0.6)
            font.pixelSize: Tokens.font.small
            font.family: Properties.fontFamily
        }
    }

    // problems first, then notes
    Reveal {
        open: vp.warnings.length > 0
        spacing: Tokens.space.s8
        Repeater {
            model: vp.warnings
            Banner {
                required property var modelData
                tone: modelData.tone
                text: modelData.text
            }
        }
    }

    // ── Status ──────────────────────────────────────────────────────────────
    Section {
        Layout.fillWidth: true
        title: "Right now"
        icon: "󰄨"
        SettingRow {
            first: true
            visible: !vp.ed.isActive
            label: "Not connected"
            desc: "Shown here once it's up."
            ActionButton {
                icon: "󰌘"
                text: "Connect"
                onClicked: Network.up(vp.ed.uuid, "", vp.name)
            }
        }
        SettingRow {
            first: true
            visible: vp.ed.isActive && !vp.statusOk && Network.dnsState !== null
            label: "Can't ask systemd-resolved"
            desc: Network.dnsState?.error ?? ""
            descError: true
        }
        SettingRow {
            first: true
            visible: vp.ed.isActive && vp.statusOk && vp.link === null
            label: "Can't find the tunnel's link"
            desc: vp.ed.tunnelIf !== "" ? "resolved has no link called " + vp.ed.tunnelIf : "NetworkManager names no interface for it"
            descError: true
        }
        SettingRow {
            first: true
            visible: vp.link !== null
            label: "Used for"
            desc: vp.link === null ? "" : SplitDns.usedFor(vp.link) === "every" ? "resolved sends every lookup it can here" : ""
            Value { text: SplitDns.usedForText(vp.link) }
        }
        SettingRow {
            visible: vp.link !== null
            label: "DNS server"
            desc: (vp.link?.servers.length ?? 0) > 1 ? "All: " + vp.link.servers.join(", ") : ""
            Value { text: vp.link?.current || (vp.link?.servers[0] ?? "") || "none" }
        }
        SettingRow {
            visible: vp.link !== null
            label: "Routed domains"
            Value { text: (vp.link?.routed ?? []).map(d => d === "." ? "everything (~.)" : d).join(", ") || "none" }
        }
        SettingRow {
            visible: vp.link !== null && vp.link.plain.length > 0
            label: "Search suffixes"
            Value { text: (vp.link?.plain ?? []).join(", ") }
        }
        SettingRow {
            visible: vp.peerDns.length > 0
            label: "From the VPN server"
            Value { text: vp.peerDns.join(", ") }
        }
        Reveal {
            open: vp.link !== null && vp.freshStatus && SplitDns.drift(vp.savedState, vp.link) !== ""
            SettingRow {
                label: "Saved, not active yet"
                desc: "resolved still uses the old settings: reconnect to use them"
                descError: true
                ActionButton {
                    icon: "󰑓"
                    text: "Reconnect"
                    onClicked: Network.up(vp.ed.uuid, "", vp.name)
                }
            }
        }
    }

    // ── Test ────────────────────────────────────────────────────────────────
    Section {
        id: testCard
        Layout.fillWidth: true
        title: "Test a name"
        icon: "󰍉"
        property var result: null
        property bool running: false
        function go(n) {
            if (n.trim() === "" || running) return
            running = true
            Network.testName(n.trim(), q => { testCard.running = false; testCard.result = q })
        }
        function answer(q) {
            if (!q) return ""
            if (!q.ok) return q.error
            const lines = [q.addresses.map(a => a.address).join(", ")]
            for (const l of q.links) {
                const srv = q.servers?.[l] ?? ""
                if (l === vp.ed.tunnelIf && l !== "") lines.push("Answered through " + vp.name + (srv ? " (" + srv + ")" : ""))
                else lines.push("Answered through " + l + (srv ? " (" + srv + ")" : "") + (vp.ed.isActive ? ", not the tunnel" : ""))
            }
            if (q.ms >= 0) lines.push(q.ms + " ms")
            return lines.join("\n")
        }
        SettingRow {
            first: true
            wide: true
            label: "Which link answers"
            desc: "Asks systemd-resolved, like apps do. The server shown is that link's current DNS server; resolved doesn't report which one answered."
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s8
                    SearchField {
                        id: testField
                        Layout.fillWidth: true
                        placeholderText: vp.st.domains.length > 0 ? "host." + SplitDns.norm(vp.st.domains[0]) : "host.example.com"
                        onAccepted: testCard.go(text)
                    }
                    ActionButton {
                        icon: testCard.running ? "󰔟" : "󰍉"
                        text: "Test"
                        primary: true
                        busy: testCard.running
                        interactive: testField.text.trim() !== ""
                        onClicked: testCard.go(testField.text)
                    }
                }
                Reveal {
                    open: testCard.result !== null
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: testText.implicitHeight + 16
                        radius: Tokens.radius.lg
                        color: Colors.shade(0.25)
                        Text {
                            id: testText
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.space.s10 }
                            text: testCard.answer(testCard.result)
                            color: testCard.result?.ok === false ? Colors.red : Colors.ink
                            font.pixelSize: Tokens.font.caption
                            font.family: Properties.fontFamily
                            wrapMode: Text.WrapAnywhere
                            textFormat: Text.PlainText
                        }
                    }
                }
            }
        }
    }

    // ── Connection ──────────────────────────────────────────────────────────
    Section {
        id: connCard
        Layout.fillWidth: true
        title: "Connection"
        icon: "󰒃"
        // plugin VPNs keep their MTU inside vpn.data ("key = value, …")
        readonly property var mtuMatch: /(^|,\s*)((?:tunnel-)?mtu)\s*=\s*(\d+)/.exec(vp.ed.val("vpn.data"))
        SettingRow {
            first: true
            label: "Connect automatically"
            changed: vp.ed.changed("connection.autoconnect")
            ToggleSwitch {
                accessibleName: "Connect automatically"
                checked: vp.ed.yes("connection.autoconnect")
                onToggled: v => vp.ed.setYes("connection.autoconnect", v)
            }
        }
        SettingRow {
            label: "Route all traffic through it"
            desc: vp.ed.yes("ipv4.never-default") ? "Off: only the networks behind " + vp.name + " go through it, the rest uses your normal connection"
                : "On: all internet traffic goes through " + vp.name
            changed: vp.ed.changed("ipv4.never-default") || vp.ed.changed("ipv6.never-default")
            ToggleSwitch {
                accessibleName: "Route all traffic through it"
                checked: !vp.ed.yes("ipv4.never-default")
                onToggled: v => {
                    vp.ed.setYes("ipv4.never-default", !v)
                    if (vp.hasV6) vp.ed.setYes("ipv6.never-default", !v)
                }
            }
        }
        SettingRow {
            visible: vp.wg
            label: "Routes to the peers' networks"
            desc: "Adds a route for each peer's allowed IPs"
            changed: vp.ed.changed("wireguard.peer-routes")
            ToggleSwitch {
                accessibleName: "Routes to the peers' networks"
                checked: vp.ed.yes("wireguard.peer-routes")
                onToggled: v => vp.ed.setYes("wireguard.peer-routes", v)
            }
        }
        SettingRow {
            visible: vp.wg || connCard.mtuMatch !== null
            label: "MTU"
            desc: vp.wg ? "Bytes, 0 = automatic" : "Bytes"
            changed: vp.ed.changed(vp.wg ? "wireguard.mtu" : "vpn.data")
            SearchField {
                objectName: "vpnMtu"
                implicitWidth: 90
                implicitHeight: Properties.buttonHeight
                icon: ""
                clearable: false
                text: vp.wg ? vp.ed.val("wireguard.mtu") : (connCard.mtuMatch?.[3] ?? "")
                error: text !== "" && !/^\d+$/.test(text)
                onEditingFinished: {
                    if (!/^\d+$/.test(text)) return
                    if (vp.wg) { if (text !== vp.ed.val("wireguard.mtu")) vp.ed.set("wireguard.mtu", text) }
                    else if (connCard.mtuMatch && text !== connCard.mtuMatch[3])
                        vp.ed.set("vpn.data", vp.ed.val("vpn.data").replace(connCard.mtuMatch[0], connCard.mtuMatch[1] + connCard.mtuMatch[2] + " = " + text))
                }
            }
        }
        SettingRow {
            label: vp.wg ? "Peers, keys and the rest" : "Server, login and the rest"
            desc: "Every setting of the profile"
            ActionButton { icon: "󰒓"; text: "All settings"; onClicked: vp.ed.setTab("all") }
        }
    }
}
