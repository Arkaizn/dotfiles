import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."
import "Net.js" as Net

// Editor for one NetworkManager profile. Every change is a draft (`edits`)
// until Apply in the bar at the bottom of the window; on an active profile it
// goes through the page's safe apply (reverted after 20s unless kept).
// "All settings" lists every property nmcli knows, so nothing that
// nm-connection-editor can set is out of reach. VPN and WireGuard profiles
// get a "VPN" tab first (split DNS, status, test: VpnPane.qml), Wi-Fi with a
// login (802.1X) a "Login" tab (LoginPane.qml, spec 007).
ColumnLayout {
    id: ed

    required property string uuid
    property var page
    readonly property var self: ed        // for children that have an `ed` of their own (VpnPane)
    property string startTab: ""          // "vpn" / "login": open on that tab (set by the page)
    property string tab: startTab !== "" ? startTab : "general"
    signal back()

    // tabs slide in from the side they sit on
    property int tabDir: 1
    function setTab(t) {
        if (t === tab) return
        const order = tabs.map(x => x.value)
        tabDir = order.indexOf(t) > order.indexOf(tab) ? 1 : -1
        tab = t
    }

    property var orig: ({})
    property var active: ({})
    property var edits: ({})
    property bool loaded: false
    property string loadError: ""
    property var secrets: ({})            // key → revealed value

    readonly property string type: orig["connection.type"] ?? ""
    readonly property string device: (active["GENERAL.DEVICES"] ?? "").split(",")[0] ?? ""
    readonly property bool isActive: device !== ""
    readonly property bool isVpn: type === "vpn" || type === "wireguard"
    // plugin VPN (OpenVPN, …): its device is the parent link, so a change is
    // applied by reconnecting (Network.modify "@reconnect"), never by reapply there
    readonly property bool isPlugin: type === "vpn"
    // the tunnel's own link in resolved
    readonly property string tunnelIf: active["GENERAL.IP-IFACE"] || (type === "wireguard" ? (raw("connection.interface-name") || device) : "")
    readonly property string applyDevice: !isActive ? "" : isPlugin ? "@reconnect" : device
    readonly property int changeCount: Object.keys(edits).length
    // Wi-Fi with a login (802.1X): key-mgmt wpa-eap, also as a draft
    readonly property string kmKey: "802-11-wireless-security.key-mgmt"
    readonly property bool isLogin: type === "802-11-wireless" && val(kmKey) === "wpa-eap" && !removes("802-11-wireless-security")
    // switching into or out of Enterprise: the timer couldn't bring back a cleared
    // PSK or a removed 802-1x block, so no safe apply then (coordinator for Silas, 2026-12-14)
    readonly property bool eapSwitch: changed(kmKey) && (raw(kmKey) === "wpa-eap") !== (val(kmKey) === "wpa-eap")

    spacing: Tokens.space.s14

    function load() {
        Network.load(uuid, (p, err) => {
            if (!p) { ed.loadError = err; return }
            const first = !ed.loaded
            ed.orig = p.settings
            ed.active = p.active
            ed.edits = {}
            ed.secrets = {}
            ed.loaded = true
            // a login profile opens on its Login tab (unless the page asked for one)
            if (first && ed.startTab === "" && ed.tab === "general" && ed.isLogin) ed.tab = "login"
        })
    }
    Component.onCompleted: load()
    // the Login tab went away (Discard, another security picked): back to the Wi-Fi tab
    onIsLoginChanged: if (!isLogin && tab === "login") setTab("link")
    // another profile opened while the editor shows (search, a row): start over
    onUuidChanged: {
        ed.loaded = false
        ed.loadError = ""
        ed.orig = {}
        ed.active = {}
        ed.edits = {}
        ed.tab = ed.startTab !== "" ? ed.startTab : "general"
        load()
    }

    // safe apply of this profile ended (kept, or reverted by the timer): read it
    // again, so a revert shows the old values (Network.say comes once it's done)
    property bool safePending: false
    Connections {
        target: Network
        function onPendingChanged() { if (Network.pending?.uuid === ed.uuid) ed.safePending = true }
        function onMessageChanged() {
            if (!ed.safePending || Network.pending !== null) return
            ed.safePending = false
            if (ed.changeCount === 0) ed.load()
        }
    }

    // ── Values ──────────────────────────────────────────────────────────────
    function raw(k) { const v = orig[k]; return v === undefined || v === "--" ? "" : v }
    function val(k) { return edits[k] !== undefined ? edits[k] : raw(k) }
    function changed(k) { return edits[k] !== undefined }
    function set(k, v) {
        const e = Object.assign({}, edits)
        if (String(v) === raw(k)) delete e[k]
        else e[k] = String(v)
        edits = e
    }
    function list(k) { return Net.splitList(val(k)) }
    function setList(k, a) { set(k, Net.joinList(a)) }
    function yes(k) { return val(k) === "yes" }
    function setYes(k, on) { set(k, on ? "yes" : "no") }
    function has(prefix) { return Object.keys(orig).some(k => k.startsWith(prefix + ".")) }
    // "-1 (default)", "2 (yes)", "yes" … → the number nmcli takes
    function ternary(k, words) {
        const v = val(k)
        const n = parseInt(v)
        if (!isNaN(n)) return String(n)
        const i = (words ?? ["no", "yes"]).indexOf(v)
        return i >= 0 ? String(i) : "-1"
    }
    function isSecret(k) { return raw(k) === "<hidden>" || EapLogin.isSecretKey(k) }
    // `remove` drafts: a space-separated list of whole settings to drop
    function removes(name) { return EapLogin.removeList(edits.remove).includes(name) }

    // problems that block Apply
    readonly property var problems: {
        const p = []
        const chk = (k, fn, what) => { for (const x of list(k)) { const e = fn(x); if (e) { p.push(what + " " + x + ": " + e); break } } }
        chk("ipv4.addresses", Net.ipv4Cidr, "IPv4 address")
        chk("ipv4.dns", EncryptedDns.dnsServer4, "IPv4 DNS")
        chk("ipv6.addresses", Net.ipv6Cidr, "IPv6 address")
        chk("ipv6.dns", EncryptedDns.dnsServer6, "IPv6 DNS")
        chk("ipv4.routes", Net.route4, "IPv4 route")
        chk("ipv6.routes", Net.route6, "IPv6 route")
        if (val("ipv4.gateway") !== "" && Net.ipv4(val("ipv4.gateway"))) p.push("IPv4 gateway: " + Net.ipv4(val("ipv4.gateway")))
        if (val("ipv6.gateway") !== "" && Net.ipv6(val("ipv6.gateway"))) p.push("IPv6 gateway: " + Net.ipv6(val("ipv6.gateway")))
        if (val("ipv4.method") === "manual" && list("ipv4.addresses").length === 0) p.push("Manual IPv4 needs an address")
        if (val("ipv6.method") === "manual" && list("ipv6.addresses").length === 0) p.push("Manual IPv6 needs an address")
        // only when drafted: a stored value this check refuses mustn't block unrelated edits
        if (changed("ipv4.dns-search")) chk("ipv4.dns-search", SplitDns.domainOk, "Search domain")
        if (changed("ipv6.dns-search")) chk("ipv6.dns-search", SplitDns.domainOk, "IPv6 search domain")
        if (val("connection.id").trim() === "") p.push("The profile needs a name")
        if (isLogin) {
            const f = EapLogin.formFromSettings(Object.assign({}, orig, edits))
            const v = EapLogin.validate(f, "", { fileOk: loginFileOk })
            if (v.problem !== "") p.push(v.problem)
            // switching to Enterprise with "Save password" on: the password comes along
            // (nmcli shows every secret as <hidden>, so a stored one can't be told apart)
            else if (eapSwitch && f.savePassword && !changed("802-1x.password")) p.push("Enter the password on the Login tab")
        }
        return p
    }

    function apply() {
        const old = {}
        // flags as the plain number nmcli takes back ("0 (none)" → "0")
        for (const k of Object.keys(edits)) if (k !== "remove" && !isSecret(k))
            old[k] = /-flags$/.test(k) && !isNaN(parseInt(raw(k))) ? String(parseInt(raw(k))) : raw(k)
        // removing a whole setting or switching to / from Enterprise can't be
        // undone by the timer: no safe apply then
        page.applyChanges(uuid, val("connection.id"), applyDevice, edits, old,
                          ok => { if (ok) ed.load() }, !("remove" in edits) && !eapSwitch)
    }
    // the Login tab's certificate file: readable? (undefined = not checked yet)
    property var loginFileOk: undefined

    // Security segment: one choice, the drafts of the others dropped
    function pickSecurity(v) {
        const e = Object.assign({}, edits)
        delete e.remove
        delete e[kmKey]
        const rm = []
        if (v === "none") { if (has("802-11-wireless-security")) rm.push("802-11-wireless-security") }
        else if (v !== raw(kmKey)) e[kmKey] = v
        if (v !== "wpa-eap") {
            for (const k of Object.keys(e)) if (k.startsWith("802-1x.")) delete e[k]
            // the PSK cleared for Enterprise: no empty PSK draft left behind
            if (e["802-11-wireless-security.psk"] === "") delete e["802-11-wireless-security.psk"]
            if (has("802-1x")) rm.push("802-1x")
        }
        if (rm.length > 0) e.remove = rm.join(" ")
        edits = e
        if (v === "wpa-eap" && raw(kmKey) !== "wpa-eap") {
            // the whole block in the same apply (NetworkManager refuses wpa-eap
            // without it), the PSK cleared so no stale secret stays
            // a profile that never had a login starts from the defaults (PEAP, system certificates)
            for (const kv of EapLogin.loginKeys(has("802-1x") ? EapLogin.formFromSettings(orig) : EapLogin.defaults()))
                if (kv[0] !== kmKey && kv[0] !== "802-1x.identity") set(kv[0], kv[1])
            if (raw("802-11-wireless-security.psk") !== "") set("802-11-wireless-security.psk", "")
            setTab("login")
        }
    }

    // IPv4/IPv6 method switch with the "simple switch" rules
    function setMethod(fam, m) {
        const cur = val(fam + ".method")
        if (m === cur) return
        set(fam + ".method", m)
        if (m === "manual" && list(fam + ".addresses").length === 0) {
            // fill from what's live now
            const big = fam === "ipv4" ? "IP4" : "IP6"
            const addrs = (active[big + ".ADDRESS"] ?? []).filter(a => !/^fe80:/i.test(a))
            if (addrs.length > 0) setList(fam + ".addresses", addrs.slice(0, 1))
            if (val(fam + ".gateway") === "" && (active[big + ".GATEWAY"] ?? "") !== "") set(fam + ".gateway", active[big + ".GATEWAY"])
            if (list(fam + ".dns").length === 0 && (active[big + ".DNS"] ?? []).length > 0) setList(fam + ".dns", active[big + ".DNS"])
        } else if (["auto", "dhcp", "link-local", "disabled", "ignore"].includes(m)) {
            if (list(fam + ".addresses").length > 0) set(fam + ".addresses", "")
            if (val(fam + ".gateway") !== "") set(fam + ".gateway", "")
        }
    }

    readonly property var dnsPresets4: [
        { label: "Cloudflare", values: ["1.1.1.1", "1.0.0.1"] },
        { label: "Quad9", values: ["9.9.9.9", "149.112.112.112"] },
        { label: "Google", values: ["8.8.8.8", "8.8.4.4"] }
    ]
    readonly property var dnsPresets6: [
        { label: "Cloudflare", values: ["2606:4700:4700::1111", "2606:4700:4700::1001"] },
        { label: "Quad9", values: ["2620:fe::fe", "2620:fe::9"] },
        { label: "Google", values: ["2001:4860:4860::8888", "2001:4860:4860::8844"] }
    ]

    readonly property var linkTab: ({
        "802-3-ethernet": { label: "Ethernet", icon: "󰈀" }, "802-11-wireless": { label: "Wi-Fi", icon: "󰖩" },
        "bridge": { label: "Bridge", icon: "󰌘" }, "bond": { label: "Bond", icon: "󰌷" },
        "vlan": { label: "VLAN", icon: "󰛳" }, "wireguard": { label: "WireGuard", icon: "󰒃" }
    })[type] ?? null

    readonly property var tabs: (isVpn ? [{ label: "VPN", value: "vpn", icon: "󰒃" }] : [])
        .concat(isLogin ? [{ label: "Login", value: "login", icon: "󰍂" }] : [])
        .concat([{ label: "General", value: "general", icon: "󰒓" }])
        .concat(has("ipv4") ? [{ label: "IPv4", value: "ipv4", icon: "󰩟" }] : [])
        .concat(has("ipv6") ? [{ label: "IPv6", value: "ipv6", icon: "󰩠" }] : [])
        .concat(linkTab ? [{ label: linkTab.label, value: "link", icon: linkTab.icon }] : [])
        .concat([{ label: "All settings", value: "all", icon: "󰒓" }])

    // ── Shared bits ─────────────────────────────────────────────────────────
    component Field: SearchField {
        property string key
        Layout.preferredWidth: 240
        implicitHeight: Properties.buttonHeight
        icon: ""
        clearable: false
        text: ed.val(key)
        onEditingFinished: if (text !== ed.val(key)) ed.set(key, text)
    }

    component Toggle: ToggleSwitch {
        property string key
        property bool invert: false
        checked: ed.yes(key) !== invert
        onToggled: v => ed.setYes(key, v !== invert)
    }

    // tab body: slides + fades in when picked
    component Pane: ColumnLayout {
        id: pane
        property string key
        Layout.fillWidth: true
        spacing: Tokens.space.s16
        visible: ed.tab === key
        property real slide: 0
        transform: Translate { x: pane.slide }
        // started by the view change itself (not by the editor / page appearing)
        Connections {
            target: ed
            function onTabChanged() { if (ed.tab === pane.key) paneIn.restart() }
        }
        ParallelAnimation {
            id: paneIn
            NumberAnimation { target: pane; property: "opacity"; from: 0; to: 1; duration: Anim.medium }
            NumberAnimation { target: pane; property: "slide"; from: 36 * ed.tabDir; to: 0; duration: Anim.medium; easing.type: Anim.standard }
        }
    }

    // the header and the tab bar sit in the settings window's header (they stay while the
    // settings below scroll); without one (tests) they stay in the editor
    readonly property Item headHost: ed.page?.headerHost ?? null
    readonly property bool headShown: !ed.page || ed.page.tab === "profiles"

    ColumnLayout {
        parent: ed.headHost ?? ed
        visible: ed.headShown
        Layout.fillWidth: true
        spacing: ed.spacing

        // ── Header ──────────────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: headRow.implicitHeight + 24
            radius: Tokens.radius.card
            color: Colors.card
            border.width: Properties.panelBorderWidth
            border.color: Properties.cardBorder

            RowLayout {
                id: headRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Tokens.space.s10; rightMargin: Tokens.space.s12 }
                spacing: Tokens.space.s12

                IconButton {
                    icon: "󰁍"
                    tooltip: "Back"
                    onClicked: ed.back()
                }
                Rectangle {
                    width: 40; height: 40; radius: 20
                    color: Colors.alpha(Colors.accent, ed.isActive ? 0.18 : 0.06)
                    border.width: 1.5
                    border.color: ed.isActive ? Colors.accent : Colors.fade(0.2)
                    Text {
                        anchors.centerIn: parent
                        text: Network.typeIcon(ed.type)
                        color: ed.isActive ? Colors.accent : Colors.fade(0.7)
                        font.pixelSize: Tokens.font.title
                        font.family: Properties.fontFamily
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s1
                    Text {
                        Layout.fillWidth: true
                        text: ed.val("connection.id") || "…"
                        color: Colors.ink
                        font.pixelSize: Tokens.font.subtitle
                        font.bold: true
                        font.family: Properties.fontFamily
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: [Network.typeLabel(ed.type), ed.isActive ? "active on " + (ed.isPlugin && ed.tunnelIf ? ed.tunnelIf : ed.device) : "not active",
                               ed.raw("connection.interface-name") ? "for " + ed.raw("connection.interface-name") : null]
                              .filter(x => x).join("  ·  ")
                        color: Colors.fade(0.5)
                        font.pixelSize: Tokens.font.caption
                        font.family: Properties.fontFamily
                        elide: Text.ElideRight
                    }
                }
                ActionButton {
                    icon: ed.isActive ? "󰌙" : "󰌘"
                    text: ed.isActive ? "Disconnect" : "Connect"
                    onClicked: ed.isActive ? Network.down(ed.uuid, ed.val("connection.id")) : Network.up(ed.uuid, "", ed.val("connection.id"))
                }
                IconButton {
                    icon: "󰆏"
                    tooltip: "Duplicate"
                    onClicked: Network.clone(ed.uuid, ed.raw("connection.id") + " (copy)")
                }
                IconButton {
                    id: delBtn
                    ConfirmArm { id: delArm }
                    readonly property bool armed: delArm.armed !== ""
                    icon: "󰆴"
                    tooltip: armed ? "Click again to delete" : "Delete"
                    active: armed
                    textColor: Colors.red
                    onClicked: {
                        if (!delArm.confirm("delete")) return
                        Network.remove(ed.uuid, ed.raw("connection.id"))
                        ed.back()
                    }
                }
            }
        }

        Text {
            visible: ed.loadError !== ""
            text: "󰀦  " + ed.loadError
            color: Colors.red
            font.pixelSize: Tokens.font.small
            font.family: Properties.fontFamily
        }

        Segmented {
            Layout.alignment: Qt.AlignLeft
            visible: ed.loaded
            options: ed.tabs
            value: ed.tab
            onEdited: v => ed.setTab(v)
        }
    }

    // ── VPN (VPN / WireGuard profiles) ──────────────────────────────────────
    Pane {
        key: "vpn"
        Loader {
            Layout.fillWidth: true
            active: ed.loaded && ed.isVpn
            visible: active
            // (`self`, not `ed`: inside VpnPane `ed` is its own property)
            sourceComponent: VpnPane { editor: self }
        }
    }

    // ── Login (Wi-Fi with 802.1X) ───────────────────────────────────────────
    Pane {
        key: "login"
        Loader {
            Layout.fillWidth: true
            active: ed.loaded && ed.isLogin
            visible: active
            sourceComponent: LoginPane { editor: self }
        }
    }

    // ── General ─────────────────────────────────────────────────────────────
    Pane {
        key: "general"
        Section {
            Layout.fillWidth: true
            title: "Profile"
            SettingRow {
                first: true
                label: "Name"
                changed: ed.changed("connection.id")
                Field { key: "connection.id" }
            }
            SettingRow {
                label: "Interface"
                desc: "Only use this profile on this interface"
                changed: ed.changed("connection.interface-name")
                Dropdown {
                    implicitWidth: 240
                    readonly property string cur: ed.val("connection.interface-name")
                    options: [{ label: "Any interface", value: "" }]
                        .concat(Network.devices.filter(d => d.type !== "loopback").map(d => ({ label: d.name, value: d.name, hint: Network.typeLabel(d.type) })))
                        .concat(cur !== "" && !Network.devices.some(d => d.name === cur) ? [{ label: cur, value: cur, hint: "not present" }] : [])
                    value: cur
                    onEdited: v => ed.set("connection.interface-name", v)
                }
            }
            SettingRow {
                label: "Connect automatically"
                changed: ed.changed("connection.autoconnect")
                Toggle { key: "connection.autoconnect" }
            }
            SettingRow {
                sub: true
                visible: ed.yes("connection.autoconnect")
                label: "Priority"
                desc: "When several profiles fit, the highest wins"
                changed: ed.changed("connection.autoconnect-priority")
                Field { key: "connection.autoconnect-priority"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "Available to all users"
                desc: "Off: only you can use it"
                changed: ed.changed("connection.permissions")
                ToggleSwitch {
                    checked: ed.val("connection.permissions") === ""
                    onToggled: v => ed.set("connection.permissions", v ? "" : "user:" + (Quickshell.env("USER") ?? ""))
                }
            }
            SettingRow {
                label: "Metered"
                desc: "Apps avoid big downloads on metered networks"
                changed: ed.changed("connection.metered")
                Segmented {
                    small: true
                    options: [{ label: "Auto", value: "unknown" }, { label: "Yes", value: "yes" }, { label: "No", value: "no" }]
                    value: ed.val("connection.metered").replace(/ .*/, "") || "unknown"
                    onEdited: v => ed.set("connection.metered", v)
                }
            }
        }

        Section {
            Layout.fillWidth: true
            title: "Name resolution & firewall"
            SettingRow {
                first: true
                label: "DNS over TLS"
                desc: "Needs servers that speak it. The DNS and names tab sets up both in one switch."
                changed: ed.changed("connection.dns-over-tls")
                ActionButton {
                    icon: "󰌾"
                    objectName: "edEncDns"
                    text: "Encrypted DNS"
                    // leaving the editor drops its drafts, like Back: only without any
                    interactive: ed.changeCount === 0
                    tooltip: ed.changeCount === 0 ? "Open DNS → Encrypted DNS" : "Apply or discard your changes first"
                    onClicked: { ed.back(); ed.page.setTab("dns") }
                }
                Segmented {
                    small: true
                    options: [{ label: "Default", value: "-1" }, { label: "Off", value: "0" }, { label: "Opportunistic", value: "1" }, { label: "Strict", value: "2" }]
                    value: ed.ternary("connection.dns-over-tls", ["no", "opportunistic", "yes"])
                    onEdited: v => ed.set("connection.dns-over-tls", v)
                }
            }
            SettingRow {
                label: "mDNS"
                desc: "Resolve .local names"
                changed: ed.changed("connection.mdns")
                Segmented {
                    small: true
                    options: [{ label: "Default", value: "-1" }, { label: "Off", value: "0" }, { label: "Resolve", value: "1" }, { label: "On", value: "2" }]
                    value: ed.ternary("connection.mdns", ["no", "resolve", "yes"])
                    onEdited: v => ed.set("connection.mdns", v)
                }
            }
            SettingRow {
                label: "LLMNR"
                changed: ed.changed("connection.llmnr")
                Segmented {
                    small: true
                    options: [{ label: "Default", value: "-1" }, { label: "Off", value: "0" }, { label: "Resolve", value: "1" }, { label: "On", value: "2" }]
                    value: ed.ternary("connection.llmnr", ["no", "resolve", "yes"])
                    onEdited: v => ed.set("connection.llmnr", v)
                }
            }
            SettingRow {
                label: "Firewall zone"
                desc: "firewalld zone, empty for the default"
                changed: ed.changed("connection.zone")
                Field { key: "connection.zone"; placeholderText: "default" }
            }
        }
    }

    // ── IPv4 / IPv6 ─────────────────────────────────────────────────────────
    component IpPane: Pane {
        id: ip
        required property string fam            // "ipv4" | "ipv6"
        readonly property bool v4: fam === "ipv4"
        readonly property string method: ed.val(fam + ".method")
        readonly property bool dhcp: method === "auto" || method === "dhcp"
        key: fam

        Section {
            Layout.fillWidth: true
            title: "Address"
            SettingRow {
                first: true
                wide: true
                label: "Method"
                desc: ip.method === "auto" ? (ip.v4 ? "Address, gateway and DNS from the DHCP server" : "Router advertisements, DHCPv6 if the router asks")
                    : ip.method === "dhcp" ? "DHCPv6 only"
                    : ip.method === "manual" ? "Everything set by hand below"
                    : ip.method === "link-local" ? "Self-assigned link-local address only"
                    : ip.method === "shared" ? "Shares this computer's connection: runs a DHCP server + NAT on this interface"
                    : ip.method === "ignore" ? "NetworkManager leaves IPv6 alone"
                    : "No " + (ip.v4 ? "IPv4" : "IPv6") + " on this profile"
                changed: ed.changed(ip.fam + ".method")
                Segmented {
                    options: ip.v4
                        ? [{ label: "DHCP", value: "auto", icon: "󰑓" }, { label: "Manual", value: "manual", icon: "󰏫" },
                           { label: "Link-local", value: "link-local" }, { label: "Shared", value: "shared", icon: "󰒍" },
                           { label: "Off", value: "disabled" }]
                        : [{ label: "Auto", value: "auto", icon: "󰑓" }, { label: "DHCP", value: "dhcp" },
                           { label: "Manual", value: "manual", icon: "󰏫" }, { label: "Link-local", value: "link-local" },
                           { label: "Shared", value: "shared" }, { label: "Ignore", value: "ignore" }, { label: "Off", value: "disabled" }]
                    value: ip.method
                    onEdited: v => ed.setMethod(ip.fam, v)
                }
            }
            Reveal {
                open: !["disabled", "ignore", "link-local"].includes(ip.method)
                SettingRow {
                    wide: true
                    label: ip.method === "manual" ? "Addresses" : "Extra static addresses"
                    desc: ip.method === "manual" ? "With prefix, e.g. " + (ip.v4 ? "192.168.1.10/24" : "fd00::10/64") + " (a bare address gets /" + (ip.v4 ? "24" : "64") + ")"
                        : "Optional, used alongside " + (ip.method === "shared" ? "sharing" : "DHCP")
                    changed: ed.changed(ip.fam + ".addresses")
                    ListField {
                        Layout.fillWidth: true
                        values: ed.list(ip.fam + ".addresses")
                        placeholder: ip.v4 ? "192.168.1.10/24" : "fd00::10/64"
                        validate: s => ip.v4 ? Net.ipv4Cidr(s) : Net.ipv6Cidr(s)
                        normalize: s => Net.withPrefix(s, ip.v4 ? 24 : 64)
                        onEdited: l => ed.setList(ip.fam + ".addresses", l)
                    }
                }
                SettingRow {
                    visible: ip.method === "manual" || ed.list(ip.fam + ".addresses").length > 0
                    label: "Gateway"
                    changed: ed.changed(ip.fam + ".gateway")
                    Field {
                        key: ip.fam + ".gateway"
                        placeholderText: ip.v4 ? "192.168.1.1" : "fe80::1"
                        error: ed.val(key) !== "" && (ip.v4 ? Net.ipv4(ed.val(key)) : Net.ipv6(ed.val(key))) !== ""
                    }
                }
            }
        }

        // DHCP client options
        Reveal {
            open: ip.dhcp
            Section {
                Layout.fillWidth: true
                title: ip.v4 ? "DHCP client" : "DHCPv6 client"
                SettingRow {
                    first: true
                    label: "Send hostname"
                    changed: ed.changed(ip.fam + ".dhcp-send-hostname")
                    Segmented {
                        small: true
                        options: [{ label: "Default", value: "-1" }, { label: "Yes", value: "1" }, { label: "No", value: "0" }]
                        value: ed.ternary(ip.fam + ".dhcp-send-hostname")
                        onEdited: v => ed.set(ip.fam + ".dhcp-send-hostname", v)
                    }
                }
                SettingRow {
                    label: "Hostname to send"
                    desc: "Empty: this computer's hostname"
                    changed: ed.changed(ip.fam + ".dhcp-hostname")
                    Field { key: ip.fam + ".dhcp-hostname"; placeholderText: Network.hostname }
                }
                SettingRow {
                    visible: ip.v4
                    label: "Client ID"
                    desc: "mac, perm-mac, duid, stable, ipv6-duid or hex bytes"
                    changed: ed.changed("ipv4.dhcp-client-id")
                    Field { key: "ipv4.dhcp-client-id"; placeholderText: "default" }
                }
                SettingRow {
                    visible: !ip.v4
                    label: "DUID"
                    desc: "lease, llt, ll, stable-llt, stable-ll, stable-uuid or hex"
                    changed: ed.changed("ipv6.dhcp-duid")
                    Field { key: "ipv6.dhcp-duid"; placeholderText: "default" }
                }
                SettingRow {
                    label: "Timeout"
                    desc: "Seconds to wait for a lease, 0 = default"
                    changed: ed.changed(ip.fam + ".dhcp-timeout")
                    Field { key: ip.fam + ".dhcp-timeout"; Layout.preferredWidth: 90 }
                }
                SettingRow {
                    visible: ip.v4
                    wide: true
                    label: "Ignore these DHCP servers"
                    desc: "Offers from these addresses are refused (rogue DHCP)"
                    changed: ed.changed("ipv4.dhcp-reject-servers")
                    ListField {
                        Layout.fillWidth: true
                        values: ed.list("ipv4.dhcp-reject-servers")
                        placeholder: "Server address"
                        validate: Net.ipv4
                        onEdited: l => ed.setList("ipv4.dhcp-reject-servers", l)
                    }
                }
            }
        }

        // sharing = NetworkManager's DHCP server (dnsmasq)
        Reveal {
            open: ip.v4 && ip.method === "shared"
            Section {
                Layout.fillWidth: true
                title: "DHCP server (sharing)"
                icon: "󰒍"
                SettingRow {
                    first: true
                    label: "Address range"
                    desc: "First and last address handed out, e.g. 10.42.0.10,10.42.0.200. Empty: the whole subnet"
                    changed: ed.changed("ipv4.shared-dhcp-range")
                    Field { key: "ipv4.shared-dhcp-range"; placeholderText: "automatic" }
                }
                SettingRow {
                    label: "Lease time"
                    desc: "Seconds, 0 = default (1 h)"
                    changed: ed.changed("ipv4.shared-dhcp-lease-time")
                    Field { key: "ipv4.shared-dhcp-lease-time"; Layout.preferredWidth: 90 }
                }
            }
        }

        Section {
            Layout.fillWidth: true
            visible: !["disabled", "ignore"].includes(ip.method)
            title: "DNS"
            icon: "󰇖"
            SettingRow {
                first: true
                wide: true
                label: "Servers"
                desc: ip.dhcp && !ed.yes(ip.fam + ".ignore-auto-dns") ? "Used before the ones from DHCP" : ""
                changed: ed.changed(ip.fam + ".dns")
                ListField {
                    Layout.fillWidth: true
                    values: ed.list(ip.fam + ".dns")
                    placeholder: ip.v4 ? "Add a DNS server" : "Add an IPv6 DNS server"
                    // an address, or address#name for DNS over TLS (1.1.1.1#cloudflare-dns.com)
                    validate: ip.v4 ? EncryptedDns.dnsServer4 : EncryptedDns.dnsServer6
                    presets: ip.v4 ? ed.dnsPresets4 : ed.dnsPresets6
                    onEdited: l => ed.setList(ip.fam + ".dns", l)
                }
            }
            SettingRow {
                visible: ip.dhcp
                label: "Ignore DNS from DHCP"
                desc: "Use only the servers above"
                changed: ed.changed(ip.fam + ".ignore-auto-dns")
                Toggle { key: ip.fam + ".ignore-auto-dns" }
            }
            SettingRow {
                wide: true
                label: "Search domains"
                desc: "Short names like \"nas\" are tried with these. ~name only sends that domain's lookups here"
                      + (ed.isVpn ? " (Split DNS on the VPN tab)" : "")
                changed: ed.changed(ip.fam + ".dns-search")
                ListField {
                    Layout.fillWidth: true
                    values: ed.list(ip.fam + ".dns-search")
                    placeholder: "corp.example.com"
                    validate: SplitDns.domainOk
                    normalize: s => s.trim() === "." ? "~." : s
                    onEdited: l => ed.setList(ip.fam + ".dns-search", l)
                }
            }
            SettingRow {
                label: "Priority"
                desc: "Lower wins across connections; negative = only these servers"
                changed: ed.changed(ip.fam + ".dns-priority")
                Field { key: ip.fam + ".dns-priority"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                wide: true
                label: "Resolver options"
                desc: "e.g. rotate, timeout:1, edns0"
                changed: ed.changed(ip.fam + ".dns-options")
                ListField {
                    Layout.fillWidth: true
                    values: ed.list(ip.fam + ".dns-options")
                    placeholder: "Add an option"
                    onEdited: l => ed.setList(ip.fam + ".dns-options", l)
                }
            }
        }

        Section {
            Layout.fillWidth: true
            visible: !["disabled", "ignore"].includes(ip.method)
            title: "Routing"
            icon: "󰑪"
            SettingRow {
                first: true
                wide: true
                label: "Static routes"
                desc: "destination [next hop] [metric], e.g. " + (ip.v4 ? "10.0.0.0/8 192.168.1.254 100" : "fd00:1::/64 fe80::1")
                changed: ed.changed(ip.fam + ".routes")
                ListField {
                    Layout.fillWidth: true
                    values: ed.list(ip.fam + ".routes")
                    placeholder: ip.v4 ? "10.0.0.0/8 192.168.1.254" : "fd00:1::/64 fe80::1"
                    separators: /[,;]+/
                    validate: ip.v4 ? Net.route4 : Net.route6
                    onEdited: l => ed.setList(ip.fam + ".routes", l)
                }
            }
            SettingRow {
                visible: ip.dhcp
                label: "Ignore routes from DHCP"
                changed: ed.changed(ip.fam + ".ignore-auto-routes")
                Toggle { key: ip.fam + ".ignore-auto-routes" }
            }
            SettingRow {
                label: "Never use as default route"
                desc: "Only reach its own networks through it (VPNs, lab / management networks)"
                changed: ed.changed(ip.fam + ".never-default")
                Toggle { key: ip.fam + ".never-default" }
            }
            SettingRow {
                label: "Route metric"
                desc: "Lower is preferred, -1 = default"
                changed: ed.changed(ip.fam + ".route-metric")
                Field { key: ip.fam + ".route-metric"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "Required"
                desc: "The connection only counts as up once " + (ip.v4 ? "IPv4" : "IPv6") + " works"
                changed: ed.changed(ip.fam + ".may-fail")
                Toggle { key: ip.fam + ".may-fail"; invert: true }
            }
        }

        Section {
            Layout.fillWidth: true
            visible: !ip.v4 && !["disabled", "ignore"].includes(ip.method)
            title: "Privacy"
            SettingRow {
                first: true
                label: "Temporary addresses"
                desc: "RFC 4941 privacy extensions"
                changed: ed.changed("ipv6.ip6-privacy")
                Segmented {
                    small: true
                    options: [{ label: "Default", value: "-1" }, { label: "Off", value: "0" }, { label: "Prefer public", value: "1" }, { label: "Prefer temporary", value: "2" }]
                    value: ed.ternary("ipv6.ip6-privacy", ["disabled", "enabled-prefer-public-addr", "enabled-prefer-temp-addr"])
                    onEdited: v => ed.set("ipv6.ip6-privacy", v)
                }
            }
            SettingRow {
                label: "Address generation"
                changed: ed.changed("ipv6.addr-gen-mode")
                Segmented {
                    small: true
                    options: [{ label: "Stable privacy", value: "stable-privacy" }, { label: "EUI-64 (from MAC)", value: "eui64" }, { label: "Default", value: "default" }]
                    value: ed.val("ipv6.addr-gen-mode")
                    onEdited: v => ed.set("ipv6.addr-gen-mode", v)
                }
            }
        }
    }

    IpPane { fam: "ipv4" }
    IpPane { fam: "ipv6" }

    // ── Link ────────────────────────────────────────────────────────────────
    component MacRow: SettingRow {
        id: macRow
        required property string key
        label: "MAC address"
        desc: "What the network sees: the real one, a random one per connection, …"
        changed: ed.changed(key)
        readonly property string cur: ed.val(key)
        readonly property bool custom: /^([0-9a-fA-F]{2}:){5}/.test(cur)
        Dropdown {
            implicitWidth: 170
            options: [{ label: "Default", value: "" }, { label: "Keep current", value: "preserve" },
                      { label: "Hardware", value: "permanent" }, { label: "Random", value: "random" },
                      { label: "Stable random", value: "stable" }, { label: "Custom…", value: "custom" }]
            value: macRow.custom ? "custom" : macRow.cur
            onEdited: v => ed.set(macRow.key, v === "custom" ? (Network.devices.find(d => d.name === ed.device)?.mac ?? "02:00:00:00:00:01") : v)
        }
        SearchField {
            visible: macRow.custom
            implicitWidth: 170
            implicitHeight: Properties.buttonHeight
            icon: ""
            clearable: false
            text: macRow.cur
            error: Net.mac(text) !== ""
            onEditingFinished: if (Net.mac(text) === "") ed.set(macRow.key, text)
        }
    }

    Pane {
        key: "link"

        // Ethernet
        Section {
            Layout.fillWidth: true
            visible: ed.type === "802-3-ethernet"
            title: "Ethernet"
            SettingRow {
                first: true
                label: "MTU"
                desc: "auto or bytes (1500, 9000 for jumbo frames)"
                changed: ed.changed("802-3-ethernet.mtu")
                Field { key: "802-3-ethernet.mtu"; Layout.preferredWidth: 90 }
            }
            MacRow { key: "802-3-ethernet.cloned-mac-address" }
            SettingRow {
                label: "Wake on LAN"
                changed: ed.changed("802-3-ethernet.wake-on-lan")
                Segmented {
                    small: true
                    options: [{ label: "Default", value: "default" }, { label: "Off", value: "ignore" }, { label: "Magic packet", value: "magic" }]
                    value: ed.val("802-3-ethernet.wake-on-lan").replace(/ .*/, "") || "default"
                    onEdited: v => ed.set("802-3-ethernet.wake-on-lan", v)
                }
            }
            SettingRow {
                label: "Auto-negotiate speed"
                changed: ed.changed("802-3-ethernet.auto-negotiate")
                Toggle { key: "802-3-ethernet.auto-negotiate" }
            }
            SettingRow {
                sub: true
                visible: !ed.yes("802-3-ethernet.auto-negotiate")
                label: "Speed / duplex"
                desc: "Mb/s, e.g. 1000"
                changed: ed.changed("802-3-ethernet.speed") || ed.changed("802-3-ethernet.duplex")
                Field { key: "802-3-ethernet.speed"; Layout.preferredWidth: 90 }
                Segmented {
                    small: true
                    options: [{ label: "Full", value: "full" }, { label: "Half", value: "half" }]
                    value: ed.val("802-3-ethernet.duplex") || "full"
                    onEdited: v => ed.set("802-3-ethernet.duplex", v)
                }
            }
        }

        // Wi-Fi
        Section {
            Layout.fillWidth: true
            visible: ed.type === "802-11-wireless"
            title: "Wi-Fi"
            SettingRow {
                first: true
                label: "Network name (SSID)"
                changed: ed.changed("802-11-wireless.ssid")
                Field { key: "802-11-wireless.ssid" }
            }
            SettingRow {
                label: "Mode"
                desc: ed.val("802-11-wireless.mode") === "ap" ? "Hotspot: set IPv4 to Shared so others get addresses" : ""
                changed: ed.changed("802-11-wireless.mode")
                Segmented {
                    small: true
                    options: [{ label: "Client", value: "infrastructure" }, { label: "Hotspot", value: "ap" }, { label: "Ad-hoc", value: "adhoc" }]
                    value: ed.val("802-11-wireless.mode") || "infrastructure"
                    onEdited: v => ed.set("802-11-wireless.mode", v)
                }
            }
            SettingRow {
                label: "Band"
                changed: ed.changed("802-11-wireless.band")
                Segmented {
                    small: true
                    options: [{ label: "Any", value: "" }, { label: "5 GHz", value: "a" }, { label: "2.4 GHz", value: "bg" }]
                    value: ed.val("802-11-wireless.band")
                    onEdited: v => ed.set("802-11-wireless.band", v)
                }
            }
            SettingRow {
                label: "Access point (BSSID)"
                desc: "Lock to one access point, empty for any"
                changed: ed.changed("802-11-wireless.bssid")
                Field { key: "802-11-wireless.bssid"; placeholderText: "any" }
            }
            SettingRow {
                label: "Hidden network"
                changed: ed.changed("802-11-wireless.hidden")
                Toggle { key: "802-11-wireless.hidden" }
            }
            MacRow { key: "802-11-wireless.cloned-mac-address" }
            SettingRow {
                label: "MTU"
                changed: ed.changed("802-11-wireless.mtu")
                Field { key: "802-11-wireless.mtu"; Layout.preferredWidth: 90 }
            }
        }

        Section {
            id: secCard
            Layout.fillWidth: true
            visible: ed.type === "802-11-wireless"
            title: "Security"
            icon: "󰌾"
            readonly property string mgmt: ed.removes("802-11-wireless-security") ? "none" : ed.val("802-11-wireless-security.key-mgmt") || "none"
            SettingRow {
                first: true
                wide: true
                label: "Security"
                changed: ed.changed("802-11-wireless-security.key-mgmt") || ("remove" in ed.edits)
                Segmented {
                    options: [{ label: "Open", value: "none" }, { label: "WPA/WPA2", value: "wpa-psk" }, { label: "WPA3", value: "sae" },
                              { label: "Enhanced Open", value: "owe" }, { label: "Enterprise", value: "wpa-eap" }]
                    value: secCard.mgmt
                    onEdited: v => ed.pickSecurity(v)
                }
            }
            SettingRow {
                visible: ["wpa-psk", "sae"].includes(ed.val("802-11-wireless-security.key-mgmt")) && !ed.removes("802-11-wireless-security")
                label: "Password"
                changed: ed.changed("802-11-wireless-security.psk")
                SearchField {
                    id: psk
                    implicitWidth: 220
                    implicitHeight: Properties.buttonHeight
                    icon: ""
                    password: !reveal.shown
                    clearable: false
                    placeholderText: ed.raw("802-11-wireless-security.psk") === "<hidden>" ? "saved (hidden)" : "password"
                    text: ed.changed("802-11-wireless-security.psk") ? ed.val("802-11-wireless-security.psk") : (ed.secrets["802-11-wireless-security.psk"] ?? "")
                    onEditingFinished: if (text !== "" && text !== (ed.secrets["802-11-wireless-security.psk"] ?? "")) ed.set("802-11-wireless-security.psk", text)
                }
                IconButton {
                    id: reveal
                    property bool shown: false
                    icon: shown ? "󰈉" : "󰈈"
                    tooltip: shown ? "Hide" : "Show"
                    onClicked: {
                        shown = !shown
                        if (shown && ed.secrets["802-11-wireless-security.psk"] === undefined)
                            Network.secret(ed.uuid, "802-11-wireless-security.psk", v => {
                                const s = Object.assign({}, ed.secrets); s["802-11-wireless-security.psk"] = v; ed.secrets = s
                            })
                    }
                }
            }
            SettingRow {
                visible: ed.isLogin
                label: "Login"
                desc: "Username, password, method and certificate"
                ActionButton { icon: "󰍂"; text: "Login settings"; onClicked: ed.setTab("login") }
            }
        }

        // Bridge
        Section {
            Layout.fillWidth: true
            visible: ed.type === "bridge"
            title: "Bridge"
            SettingRow {
                first: true
                label: "Spanning tree (STP)"
                changed: ed.changed("bridge.stp")
                Toggle { key: "bridge.stp" }
            }
            SettingRow {
                sub: true
                visible: ed.yes("bridge.stp")
                label: "Priority"
                changed: ed.changed("bridge.priority")
                Field { key: "bridge.priority"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "Forward delay"
                desc: "Seconds"
                changed: ed.changed("bridge.forward-delay")
                Field { key: "bridge.forward-delay"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "VLAN filtering"
                changed: ed.changed("bridge.vlan-filtering")
                Toggle { key: "bridge.vlan-filtering" }
            }
            PortRow { portType: "bridge" }
        }

        // Bond
        Section {
            Layout.fillWidth: true
            visible: ed.type === "bond"
            title: "Bond"
            readonly property var opts: ed.val("bond.options").split(",").map(x => x.trim()).filter(x => x)
            SettingRow {
                first: true
                label: "Mode"
                changed: ed.changed("bond.options")
                Dropdown {
                    implicitWidth: 220
                    options: ["balance-rr", "active-backup", "balance-xor", "broadcast", "802.3ad", "balance-tlb", "balance-alb"]
                        .map(m => ({ label: m, value: m, hint: m === "802.3ad" ? "LACP" : m === "active-backup" ? "failover" : "" }))
                    value: (ed.val("bond.options").match(/mode=([^,\s]+)/) ?? [])[1] ?? "balance-rr"
                    onEdited: v => {
                        const o = ed.val("bond.options").split(",").map(x => x.trim()).filter(x => x && !x.startsWith("mode="))
                        ed.set("bond.options", ["mode=" + v].concat(o).join(","))
                    }
                }
            }
            SettingRow {
                label: "Options"
                desc: "e.g. miimon=100, lacp_rate=fast"
                changed: ed.changed("bond.options")
                Field { key: "bond.options"; Layout.preferredWidth: 280 }
            }
            PortRow { portType: "bond" }
        }

        // VLAN
        Section {
            Layout.fillWidth: true
            visible: ed.type === "vlan"
            title: "VLAN"
            SettingRow {
                first: true
                label: "Parent interface"
                changed: ed.changed("vlan.parent")
                Dropdown {
                    implicitWidth: 200
                    options: Network.devices.filter(d => ["ethernet", "bond", "bridge"].includes(d.type)).map(d => ({ label: d.name, value: d.name }))
                    value: ed.val("vlan.parent")
                    onEdited: v => ed.set("vlan.parent", v)
                }
            }
            SettingRow {
                label: "VLAN ID"
                desc: "1–4094"
                changed: ed.changed("vlan.id")
                Field { key: "vlan.id"; Layout.preferredWidth: 90 }
            }
        }

        // WireGuard
        Section {
            Layout.fillWidth: true
            visible: ed.type === "wireguard"
            title: "WireGuard"
            SettingRow {
                first: true
                label: "Listen port"
                desc: "0 = random"
                changed: ed.changed("wireguard.listen-port")
                Field { key: "wireguard.listen-port"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "MTU"
                changed: ed.changed("wireguard.mtu")
                Field { key: "wireguard.mtu"; Layout.preferredWidth: 90 }
            }
            SettingRow {
                label: "Peers & keys"
                desc: "Import a .conf under Saved connections, or edit wireguard.* in All settings"
                ActionButton { icon: "󰒓"; text: "All settings"; onClicked: ed.setTab("all") }
            }
        }
    }

    // add a port (bridge / bond member) from an interface
    component PortRow: SettingRow {
        id: port
        required property string portType
        wide: true
        label: "Add a port"
        desc: "Creates a profile that puts an interface into this " + portType
        property string pick: ""
        RowLayout {
            spacing: Tokens.space.s8
            Dropdown {
                implicitWidth: 200
                options: Network.devices.filter(d => d.type === "ethernet" && d.managed).map(d => ({ label: d.name, value: d.name }))
                value: port.pick
                onEdited: v => port.pick = v
            }
            ActionButton {
                icon: "󰐕"
                text: "Add port"
                interactive: port.pick !== "" && ed.raw("connection.interface-name") !== ""
                onClicked: Network.add("ethernet", ed.raw("connection.id") + " port " + port.pick, port.pick,
                                       ["controller", ed.raw("connection.interface-name"), "port-type", port.portType])
            }
        }
    }

    // ── All settings ────────────────────────────────────────────────────────
    Pane {
        key: "all"
        id: allPane
        property string filter: ""
        readonly property var keys: Object.keys(ed.orig).filter(k => allPane.filter === "" || k.includes(allPane.filter.toLowerCase())
                                                                    || ed.val(k).toLowerCase().includes(allPane.filter.toLowerCase()))

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s8
            SearchField {
                Layout.fillWidth: true
                placeholderText: "Filter " + Object.keys(ed.orig).length + " settings (name or value)"
                onTextChanged: allPane.filter = text
            }
            Text {
                text: allPane.keys.length + " shown"
                color: Colors.fade(0.45)
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: allCol.implicitHeight + 8
            radius: Tokens.radius.card
            color: Colors.card
            border.width: Properties.panelBorderWidth
            border.color: Properties.cardBorder

            Column {
                id: allCol
                y: 4
                width: parent.width
                Repeater {
                    // only render when the tab is open (180 rows)
                    model: ed.tab === "all" ? allPane.keys : []
                    Item {
                        id: prop
                        required property string modelData
                        required property int index
                        readonly property string section: modelData.split(".")[0]
                        readonly property bool newSection: index === 0 || allPane.keys[index - 1].split(".")[0] !== section
                        width: allCol.width
                        height: (newSection ? 28 : 0) + 36

                        Text {
                            visible: prop.newSection
                            x: 16
                            y: 10
                            text: prop.section
                            color: Colors.accent
                            font.pixelSize: Tokens.font.caption
                            font.bold: true
                            font.family: Properties.fontFamily
                        }
                        RowLayout {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Tokens.space.s16; rightMargin: Tokens.space.s10 }
                            height: 36
                            spacing: Tokens.space.s8
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                color: Colors.accent
                                opacity: ed.changed(prop.modelData) ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Anim.normal } }
                            }
                            Text {
                                Layout.preferredWidth: Math.min(260, allCol.width * 0.42)
                                text: prop.modelData.slice(prop.section.length + 1)
                                color: Colors.fade(ed.raw(prop.modelData) === "" && !ed.changed(prop.modelData) ? 0.45 : 0.85)
                                font.pixelSize: Tokens.font.caption
                                font.family: Properties.fontFamily
                                elide: Text.ElideMiddle
                            }
                            SearchField {
                                Layout.fillWidth: true
                                implicitHeight: 28
                                icon: ""
                                clearable: false
                                font.pixelSize: Tokens.font.caption
                                readonly property bool secret: ed.isSecret(prop.modelData)
                                password: secret && !ed.changed(prop.modelData)
                                placeholderText: secret ? "hidden, type to replace" : ""
                                text: secret && !ed.changed(prop.modelData) ? "" : ed.val(prop.modelData)
                                onEditingFinished: {
                                    if (secret && text === "") return
                                    if (text !== ed.val(prop.modelData)) ed.set(prop.modelData, text)
                                }
                            }
                            IconButton {
                                implicitWidth: 26
                                implicitHeight: 26
                                iconSize: 12
                                icon: "󰑓"
                                tooltip: "Undo"
                                opacity: ed.changed(prop.modelData) ? 1 : 0
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: Anim.normal } }
                                onClicked: { const e = Object.assign({}, ed.edits); delete e[prop.modelData]; ed.edits = e }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Apply bar (in the window's footer, so it stays in reach) ────────────
    Rectangle {
        id: bar
        parent: ed.page?.footerHost ?? ed
        Layout.fillWidth: true
        Layout.preferredHeight: ed.visible && ed.changeCount > 0 ? barRow.implicitHeight + 22 : 0
        Layout.topMargin: Layout.preferredHeight > 0 ? 8 : 0
        visible: Layout.preferredHeight > 0.5
        clip: Math.abs(Layout.preferredHeight - (barRow.implicitHeight + 22)) > 0.5   // only while sliding
        radius: Tokens.radius.card
        color: Colors.alpha(Colors.accent, 0.12)
        border.width: Properties.panelBorderWidth
        border.color: Colors.alpha(Colors.accent, 0.4)
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

        RowLayout {
            id: barRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Tokens.space.s14; rightMargin: 11 }
            spacing: Tokens.space.s8
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s1
                Text {
                    text: ed.changeCount + (ed.changeCount === 1 ? " change" : " changes") + " to " + (ed.val("connection.id") || "this profile")
                    color: Colors.ink
                    font.pixelSize: Tokens.font.small
                    font.bold: true
                    font.family: Properties.fontFamily
                }
                Text {
                    Layout.fillWidth: true
                    text: ed.problems.length > 0 ? "󰀦  " + ed.problems[0]
                        : ed.eapSwitch ? (ed.isActive ? "Applied live. " : "") + "Switching to or from Enterprise can't be undone automatically"
                        : ed.isActive && ed.page?.safeApply && ed.changed("802-1x.password") ? "Applied live, reverted after 20s unless you keep it (a new password stays)"
                        : ed.isActive && ed.isPlugin ? "Applying reconnects this VPN (it drops for a moment)" + (ed.page?.safeApply ? ", reverted after 20s unless you keep it" : "")
                    : ed.isActive && ed.page?.safeApply ? "Applied live, reverted after 20s unless you keep it"
                        : ed.isActive ? "Applied live to " + ed.device
                        : "Saved to the profile, used next time it connects"
                    color: ed.problems.length > 0 ? Colors.red : Colors.fade(0.55)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                    elide: Text.ElideRight
                }
            }
            ActionButton {
                icon: "󰕌"
                text: "Discard"
                onClicked: ed.edits = {}
            }
            ActionButton {
                icon: Network.busy ? "󰔟" : "󰄬"
                text: "Apply"
                primary: true
                interactive: ed.problems.length === 0 && !Network.busy
                onClicked: ed.apply()
            }
        }
    }
}
