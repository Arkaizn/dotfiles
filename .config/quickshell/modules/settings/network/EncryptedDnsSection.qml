import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// "Encrypted DNS" on the DNS tab of the network page (spec 008): hides the
// lookups from the network you're on, switched on per saved network.
//   Local proxy   dnscrypt-proxy on 127.0.0.1:53 (DNS over HTTPS). Its one-time
//                 setup is root work: each step shows its command first and runs
//                 only on a click (terminal / polkit password).
//   Networks      a switch per saved Wi-Fi / Ethernet profile; method per
//                 network: the proxy, or systemd-resolved's DNS over TLS
//   Warnings      encrypted DNS on and broken: said out loud, with the way out
//                 (nothing falls back to unencrypted DNS by itself)
//   Check         the same name asked six ways: what this network lets through
// Reads and root steps: services/EncDns.qml; logic: services/lib/EncryptedDns.js.
// A network's state is its profile's DNS keys (nothing in settings.json);
// writes go through the page's applyChanges (safe apply, keep / revert bar).
//   EncryptedDnsSection { page: netPage }
ColumnLayout {
    id: enc
    required property var page
    Layout.fillWidth: true
    spacing: Tokens.space.s14

    // ── State ───────────────────────────────────────────────────────────────
    readonly property var proxy: EncDns.proxy
    readonly property bool proxyUp: EncryptedDns.proxyRuns(proxy)
    // rows by uuid; the list of uuids only changes when a network appears or
    // goes, so the delegates stay and their parts can slide
    readonly property string rowsKey: JSON.stringify(EncryptedDns.listRows(Network.connections, EncDns.profiles))
    property var rowList: []
    property var rowIds: []
    onRowsKeyChanged: {
        rowList = JSON.parse(rowsKey)
        const ids = rowList.map(r => r.uuid)
        if (ids.join(" ") !== rowIds.join(" ")) rowIds = ids
    }
    function rowOf(uuid) { return rowList.find(r => r.uuid === uuid) ?? null }
    // the connected network (the first listed one that's up)
    readonly property var current: rowList.find(r => r.active) ?? null
    readonly property var currentLink: current && EncDns.links ? (EncDns.links.links[current.device] ?? null) : null

    readonly property string warnKey: JSON.stringify(EncryptedDns.warnings({
        rows: rowList, proxy: proxy, globalDnsOn: Network.globalDns.servers.length > 0, dnsMode: Network.dnsMode,
        connectivity: Network.connectivity, resolvConfMode: EncDns.links?.resolvConfMode ?? "", fails: EncDns.fails }))
    property var warnList: []
    onWarnKeyChanged: warnList = JSON.parse(warnKey)

    property string openStep: ""          // the root step whose command is shown: "install" | "setup" | "start"
    property string setupProvider: "cloudflare"
    property string confirming: ""        // uuid waiting for "replace its own servers?"
    readonly property bool locked: Network.pending !== null || Network.busy

    Component.onCompleted: { EncDns.watchers++; EncDns.refresh(); EncDns.readProfiles(); EncDns.readLinks(); Network.dnsStatus() }
    Component.onDestruction: EncDns.watchers--

    // while the tab shows: the proxy's and resolved's state every 5 s, a test
    // lookup on the connected network every 15 s when encrypted DNS is on there
    Timer {
        running: enc.visible
        interval: 5000
        repeat: true
        onTriggered: { EncDns.refresh(); EncDns.readLinks(); Network.dnsStatus() }
    }
    Timer {
        running: enc.visible && enc.current !== null && enc.current.st.on
        interval: 15000
        repeat: true
        triggeredOnStart: true
        onTriggered: EncDns.probe(enc.current.uuid, enc.current.device)
    }

    // ── Actions ─────────────────────────────────────────────────────────────
    function write(row, changes) {
        enc.confirming = ""
        enc.page.applyChanges(row.uuid, row.name, row.device, changes, EncryptedDns.oldOf(row.keys, changes), () => {
            EncDns.clearFails(row.uuid)
            EncDns.readProfiles()
            EncDns.readLinks()
        })
    }
    function turnOn(row, method, providerId) {
        if (method === "proxy" && !enc.proxyUp) { Network.say("The proxy isn't running: start it above first", true); return }
        const ch = EncryptedDns.onChanges(method, providerId, row.keys)
        if (ch) write(row, ch)
    }
    function turnOff(row) { write(row, EncryptedDns.offChanges(row.keys)) }
    function toggle(row, on) {
        if (!on) { turnOff(row); return }
        if (EncryptedDns.confirmText(row.st) !== "" && enc.confirming !== row.uuid) { enc.confirming = row.uuid; return }
        turnOn(row, enc.proxyUp ? "proxy" : "dot", "cloudflare")
    }
    function warningAction(action, uuid) {
        const row = rowOf(uuid)
        if (action === "start") enc.openStep = "start"
        else if (action === "off" && row) turnOff(row)
        else if (action === "strict" && row) turnOn(row, "dot", row.st.provider !== "" ? row.st.provider : "cloudflare")
    }
    function runStep() {
        if (openStep === "install") { if (EncDns.install()) openStep = "" }
        else if (openStep === "setup") EncDns.configure(setupProvider, ok => { if (ok) enc.openStep = "" })
        else if (openStep === "start") EncDns.start(ok => { if (ok) enc.openStep = "" })
    }
    function openSetup() {
        setupProvider = proxy && proxy.provider !== "" ? proxy.provider : "cloudflare"
        openStep = openStep === "setup" ? "" : "setup"
    }
    readonly property var setupArgs: EncryptedDns.setupArgs(setupProvider, proxy?.socket === true || (proxy?.listen ?? []).includes(EncryptedDns.listenAddress))
    readonly property string stepCommand: openStep === "install" ? EncryptedDns.installCommand
        : openStep === "start" ? EncryptedDns.startCommand(proxy?.unit ?? "")
        : openStep === "setup" ? EncDns.configureCommand(setupProvider) : ""
    // what the step's box shows (the setup's one-liner is long: the box shows what changes, Copy gives the line)
    readonly property string stepShown: openStep !== "setup" ? stepCommand
        : EncryptedDns.tomlPath + "\n\nNow:\n" + EncryptedDns.currentLines(proxy ?? { serverNames: [], listen: [] }, EncDns.raw?.tomlReadable === true).map(l => "  " + l).join("\n")
          + "\n\nAfter:\n" + EncryptedDns.setupLines(setupArgs).map(l => "  " + l).join("\n")
          + "\n\nEverything else in the file stays. The first backup is kept as dnscrypt-proxy.toml.quickshell.bak."
          + "\nIf the proxy is running, it's restarted so the change takes effect."

    component Pill: Rectangle {
        property string text: ""
        property color tone: Colors.fade(0.6)
        implicitWidth: pillText.implicitWidth + 18
        implicitHeight: 22
        radius: height / 2
        color: Colors.alpha(tone, 0.16)
        Behavior on color { ColorAnimation { duration: Anim.normal } }
        Text {
            id: pillText
            anchors.centerIn: parent
            text: parent.text
            color: parent.tone
            font.pixelSize: Tokens.font.micro
            font.bold: true
            font.family: Properties.fontFamily
            Behavior on color { ColorAnimation { duration: Anim.normal } }
        }
    }
    component Box: Rectangle {
        property alias text: boxText.text
        property color ink: Colors.ink
        Layout.fillWidth: true
        implicitHeight: boxText.implicitHeight + 16
        radius: Tokens.radius.lg
        color: Colors.shade(0.25)
        Text {
            id: boxText
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.space.s10 }
            color: parent.ink
            font.pixelSize: Tokens.font.caption
            font.family: Properties.fontFamily
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
        }
    }

    // ── Problems first ──────────────────────────────────────────────────────
    Reveal {
        open: enc.warnList.length > 0
        spacing: Tokens.space.s8
        Repeater {
            model: enc.warnList
            ColumnLayout {
                id: warn
                required property var modelData
                Layout.fillWidth: true
                spacing: Tokens.space.s6
                Banner {
                    objectName: "encWarn:" + warn.modelData.id
                    tone: warn.modelData.tone
                    title: warn.modelData.title
                    text: warn.modelData.text
                    actionText: warn.modelData.actionText
                    onAction: enc.warningAction(warn.modelData.action, warn.modelData.uuid)
                }
                ActionButton {
                    visible: (warn.modelData.action2 ?? "") !== ""
                    Layout.alignment: Qt.AlignRight
                    icon: "󰅖"
                    text: warn.modelData.action2Text ?? ""
                    interactive: !enc.locked
                    onClicked: enc.warningAction(warn.modelData.action2, warn.modelData.uuid)
                }
            }
        }
    }

    Section {
        Layout.fillWidth: true
        title: "Encrypted DNS"
        icon: "󰌾"

        Text {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.space.s16
            Layout.rightMargin: Tokens.space.s16
            Layout.topMargin: Tokens.space.s12
            Layout.bottomMargin: Tokens.space.s4
            wrapMode: Text.Wrap
            text: "Hides your DNS lookups from the network you're on. Turn it on for networks that block or rewrite DNS. Names that only exist inside that network (printers, an intranet) stop resolving there."
            color: Colors.fade(0.6)
            font.pixelSize: Tokens.font.small
            font.family: Properties.fontFamily
        }

        // ── The proxy (once per computer) ───────────────────────────────────
        SettingRow {
            first: true
            label: "Local proxy (DNS over HTTPS)"
            desc: enc.proxy === null ? "Looking for dnscrypt-proxy…" : EncryptedDns.proxyDesc(enc.proxy)
            Pill {
                objectName: "encProxyState"
                text: EncryptedDns.proxyLabel(enc.proxy)
                tone: enc.proxy === null ? Colors.fade(0.6) : enc.proxy.kind === "running" ? Colors.success
                    : enc.proxy.kind === "portTaken" || enc.proxy.kind === "deaf" ? Colors.warning : Colors.fade(0.6)
            }
            ActionButton {
                objectName: "encProxyStep"
                readonly property string step: EncryptedDns.nextStep(enc.proxy)
                visible: step !== ""
                icon: step === "install" ? "󰏔" : step === "setup" ? "󰒓" : "󰐊"
                text: step === "install" ? "Install…" : step === "setup" ? "Set up…" : "Start…"
                primary: enc.openStep === ""
                onClicked: { if (step === "setup") enc.openSetup(); else enc.openStep = enc.openStep === step ? "" : step }
            }
            ActionButton {
                objectName: "encProxyChange"
                visible: enc.proxy !== null && ["stopped", "running", "deaf"].includes(enc.proxy.kind)
                variant: "ghost"
                icon: "󰒓"
                text: "Change…"
                tooltip: "Choose the proxy's server"
                onClicked: enc.openSetup()
            }
        }
        Reveal {
            open: enc.openStep !== ""
            SettingRow {
                sub: true
                wide: true
                label: enc.openStep === "install" ? "This runs in a terminal, where you type your password"
                     : enc.openStep === "setup" ? "This changes two lines of the proxy's config, after your password"
                     : "This runs after your password"
                desc: enc.openStep === "install" ? "Installs the package. Nothing is set up or started yet."
                    : enc.openStep === "setup" ? "Set it up on a network that isn't blocked: on first start the proxy fetches its server list."
                    : enc.openStep === "start" ? "Starts the proxy now and at every boot. It only answers on this computer." : ""
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s8
                    RowLayout {
                        visible: enc.openStep === "setup"
                        spacing: Tokens.space.s8
                        Text { text: "Server"; color: Colors.fade(0.55); font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily }
                        Segmented {
                            objectName: "encSetupProvider"
                            small: true
                            accessibleName: "The proxy's server"
                            options: EncryptedDns.providerOptions()
                            value: enc.setupProvider
                            onEdited: v => enc.setupProvider = v
                        }
                    }
                    Box { objectName: "encStepBox"; text: enc.stepShown }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s8
                        IconButton {
                            id: copyBtn
                            objectName: "encStepCopy"
                            property bool copied: false
                            icon: copied ? "󰄬" : "󰆏"
                            tooltip: enc.openStep === "setup" ? "Copy this step as one command for a terminal" : "Copy the command"
                            onClicked: { Quickshell.execDetached(["wl-copy", "--", enc.stepCommand]); copied = true; copiedTimer.restart() }
                            Timer { id: copiedTimer; interval: 1200; onTriggered: copyBtn.copied = false }
                        }
                        Item { Layout.fillWidth: true }
                        ActionButton {
                            icon: "󰅖"
                            text: "Cancel"
                            interactive: EncDns.busy === ""
                            onClicked: enc.openStep = ""
                        }
                        ActionButton {
                            objectName: "encStepRun"
                            primary: true
                            icon: enc.openStep === "install" ? "󰆍" : "󰌾"
                            text: enc.openStep === "install" ? "Open a terminal" : enc.openStep === "setup" ? "Write the config" : "Start the proxy"
                            busy: EncDns.busy !== ""
                            interactive: enc.openStep !== "" && EncryptedDns.stepRefusal(enc.proxy, enc.openStep) === "" && (enc.openStep !== "setup" || enc.setupArgs.ok)
                            onClicked: enc.runStep()
                        }
                    }
                }
            }
        }

        // ── Networks ────────────────────────────────────────────────────────
        SettingRow {
            visible: !EncDns.profilesRead
            label: "Reading the saved networks…"
            Spinner { running: !EncDns.profilesRead }
        }
        SettingRow {
            visible: EncDns.profilesRead && enc.rowIds.length === 0
            label: "No saved Wi-Fi or Ethernet networks"
            desc: "Networks you've joined show up here with a switch each."
        }
        Repeater {
            model: enc.rowIds
            ColumnLayout {
                id: net
                required property string modelData
                readonly property var row: enc.rowOf(modelData)
                readonly property var st: row?.st ?? ({ mode: "auto", on: false, provider: "", servers: [] })
                readonly property bool tls: st.mode === "dot" || st.mode === "dotOpportunistic"
                Layout.fillWidth: true
                spacing: 0
                SettingRow {
                    objectName: "encNet:" + (net.row?.name ?? "")
                    label: net.row?.name ?? ""
                    desc: Network.typeLabel(net.row?.type ?? "") + " · " + EncryptedDns.rowDesc(net.st)
                          + (enc.locked && Network.pending !== null ? " · keep or revert the pending change first" : "")
                    Pill { visible: net.row?.active === true; text: "connected"; tone: Colors.accent }
                    ToggleSwitch {
                        objectName: "encSwitch:" + (net.row?.name ?? "")
                        accessibleName: "Encrypted DNS for " + (net.row?.name ?? "")
                        checked: net.st.on
                        interactive: !enc.locked && net.row !== null
                        onToggled: v => enc.toggle(net.row, v)
                    }
                }
                Reveal {
                    open: enc.confirming === net.modelData && !net.st.on
                    SettingRow {
                        sub: true
                        label: "Replace its DNS servers?"
                        desc: EncryptedDns.confirmText(net.st)
                        ActionButton { icon: "󰅖"; text: "Cancel"; onClicked: enc.confirming = "" }
                        ActionButton {
                            objectName: "encConfirm:" + (net.row?.name ?? "")
                            primary: true
                            icon: "󰌾"
                            text: "Turn on"
                            interactive: !enc.locked
                            onClicked: enc.toggle(net.row, true)
                        }
                    }
                }
                Reveal {
                    open: net.st.on
                    SettingRow {
                        sub: true
                        label: "Method"
                        desc: net.st.mode === "proxy" ? "Lookups go to the proxy on this computer and leave as HTTPS (port 443)"
                            : enc.proxyUp ? "systemd-resolved encrypts them itself (DNS over TLS, port 853). Nothing to install."
                            : "systemd-resolved encrypts them itself (DNS over TLS, port 853). The proxy can be picked once it runs."
                        Segmented {
                            objectName: "encMethod:" + (net.row?.name ?? "")
                            small: true
                            accessibleName: "Method for " + (net.row?.name ?? "")
                            options: [{ label: "Proxy (HTTPS)", value: "proxy" }, { label: "Built in (TLS)", value: "dot" }]
                            value: net.st.mode === "proxy" ? "proxy" : "dot"
                            onEdited: v => {
                                if (enc.locked || v === (net.st.mode === "proxy" ? "proxy" : "dot")) return
                                enc.turnOn(net.row, v, "cloudflare")
                            }
                        }
                    }
                }
                Reveal {
                    open: net.tls
                    SettingRow {
                        sub: true
                        label: "Provider"
                        desc: net.st.provider === "" && net.tls ? "Own servers: " + net.st.servers.join(", ") : "Whose servers answer the lookups"
                        Segmented {
                            objectName: "encProvider:" + (net.row?.name ?? "")
                            small: true
                            accessibleName: "Provider for " + (net.row?.name ?? "")
                            options: EncryptedDns.providerOptions()
                            value: net.st.provider
                            onEdited: v => { if (!enc.locked && v !== net.st.provider) enc.turnOn(net.row, "dot", v) }
                        }
                    }
                }
            }
        }

        // ── The connected network, right now ────────────────────────────────
        SettingRow {
            visible: enc.current !== null
            label: (enc.current?.name ?? "") + " right now"
            desc: EncDns.links === null ? "systemd-resolved doesn't answer, so what it uses can't be shown"
                : enc.currentLink === null ? "systemd-resolved has no link called " + (enc.current?.device ?? "")
                : "DNS over TLS: " + EncryptedDns.tlsText(enc.currentLink.tls)
                  + (enc.current.st.on && EncDns.fails[enc.current.uuid] !== undefined
                     ? " · test lookup: " + (EncDns.fails[enc.current.uuid] === 0 ? "answered" : "no answer") : "")
            descError: EncDns.links === null
            Flow {
                Layout.maximumWidth: 360
                spacing: Tokens.space.s6
                layoutDirection: Qt.RightToLeft
                Repeater {
                    model: (enc.currentLink?.servers ?? []).slice().reverse()
                    ValueChip { required property string modelData; text: modelData; accent: modelData === enc.currentLink?.current }
                }
                Text {
                    visible: (enc.currentLink?.servers ?? []).length === 0
                    text: "no DNS server"
                    color: Colors.fade(0.4)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }
            }
        }
    }

    // ── Check this network ──────────────────────────────────────────────────
    Section {
        id: checkCard
        Layout.fillWidth: true
        title: "Check this network"
        icon: "󰓙"
        readonly property var st: EncDns.checkState
        function go(name) { if (name.trim() !== "" && !(st?.running)) EncDns.check(name, enc.current) }
        SettingRow {
            first: true
            wide: true
            label: "What does this network let through?"
            desc: "Looks up one name six ways, encrypted and not, on " + (enc.current ? enc.current.name : "the connected network")
                  + ". It only asks; nothing is changed. It can't test whether a VPN gets through."
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s8
                    SearchField {
                        id: checkField
                        objectName: "encCheckField"
                        Layout.fillWidth: true
                        placeholderText: "example.com"
                        onAccepted: checkCard.go(text)
                    }
                    ActionButton {
                        objectName: "encCheckRun"
                        icon: "󰓙"
                        text: "Check"
                        primary: true
                        busy: checkCard.st?.running === true
                        interactive: checkField.text.trim() !== ""
                        onClicked: checkCard.go(checkField.text)
                    }
                }
                Reveal {
                    open: checkCard.st !== null && Object.keys(checkCard.st.results).length > 0
                    spacing: Tokens.space.s4
                    Repeater {
                        model: EncryptedDns.checkSteps
                        RowLayout {
                            id: stepRow
                            required property var modelData
                            readonly property var r: checkCard.st?.results?.[modelData.id] ?? null
                            Layout.fillWidth: true
                            spacing: Tokens.space.s8
                            Text {
                                Layout.preferredWidth: Tokens.icon.md
                                horizontalAlignment: Text.AlignHCenter
                                text: stepRow.r === null ? "󰔟" : stepRow.r.skipped || stepRow.r.notRun ? "󰍴" : stepRow.r.ok ? "󰄬" : "󰅖"
                                color: stepRow.r === null || stepRow.r.skipped || stepRow.r.notRun ? Colors.fade(0.45) : stepRow.r.ok ? Colors.success : Colors.danger
                                font.pixelSize: Tokens.font.body
                                font.family: Properties.fontFamily
                            }
                            Text {
                                text: stepRow.modelData.label
                                color: Colors.ink
                                font.pixelSize: Tokens.font.small
                                font.family: Properties.fontFamily
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                text: EncryptedDns.stepText(stepRow.r) + (stepRow.r && stepRow.r.ms !== undefined && !stepRow.r.skipped && !stepRow.r.notRun ? "  ·  " + stepRow.r.ms + " ms" : "")
                                color: Colors.fade(0.65)
                                font.pixelSize: Tokens.font.caption
                                font.family: Properties.fontFamily
                                textFormat: Text.PlainText
                            }
                        }
                    }
                }
                Reveal {
                    open: checkCard.st !== null && checkCard.st.verdict !== null
                    Banner {
                        objectName: "encVerdict"
                        tone: checkCard.st?.verdict?.tone ?? "info"
                        title: checkCard.st?.verdict?.title ?? ""
                        text: checkCard.st?.verdict?.text ?? ""
                    }
                }
            }
        }
    }
}
