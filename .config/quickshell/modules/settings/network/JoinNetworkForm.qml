import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."

// "Join a network" on the Wi-Fi tab (was "Join a hidden network"): a name from
// the networks in range or typed, a Hidden switch, and Security. Personal / Open
// join through Network.joinHidden as before; Enterprise (username and password,
// spec 007) through Network.joinLogin, with "Save for later" for a network that
// isn't in range. The control center's "More options" fills it in
// (Network.joinRequest).
Section {
    id: jf
    Layout.fillWidth: true
    title: "Join a network"
    icon: "󰖩"

    property string ssid: ""
    property string security: "wpa-psk"
    property string password: ""
    property var form: EapLogin.defaults()
    property var fileOk: undefined
    property bool joining: false
    property string lastError: ""
    property string details: ""
    // hidden: follows the name (not in range = hidden) until the switch is touched
    property bool hiddenTouched: false
    property bool hiddenPicked: true
    readonly property bool inRangeHas: Network.inRange.some(n => n.ssid === ssid.trim())
    readonly property bool hidden: hiddenTouched ? hiddenPicked : !inRangeHas
    readonly property bool enterprise: security === "wpa-eap"
    readonly property var check: EapLogin.validate(form, password, { needPassword: true, fileOk: fileOk })
    readonly property string problem: ssid.trim() === "" ? "Enter the network name"
        : enterprise ? check.problem
        : security !== "open" && password.length < 8 ? "The password has at least 8 characters" : ""
    // Save for later: no password needed when it isn't saved anyway
    readonly property string laterProblem: ssid.trim() === "" ? "Enter the network name"
        : EapLogin.validate(form, password, { needPassword: form.savePassword !== false, fileOk: fileOk }).problem

    function editForm(field, value) {
        const f = Object.assign({}, jf.form)
        f[field] = value
        jf.form = f
        jf.lastError = ""
    }

    // the certificate file: readable?
    readonly property string caPath: form.cert === "file" ? form.caFile : ""
    onCaPathChanged: {
        if (caPath === "") { fileOk = undefined; return }
        const p = caPath
        fileOk = undefined
        Network.fileReadable(p, ok => { if (jf.caPath === p) jf.fileOk = ok })
    }

    // networks in range, while the tab shows (no rescan: the radio's own scans)
    Timer {
        interval: 10000
        repeat: true
        triggeredOnStart: true
        running: jf.visible && Network.wifiEnabled
        onTriggered: Network.scanList()
    }

    // ── Filled in from the control center ───────────────────────────────────
    function take() {
        const r = Network.joinRequest
        if (!r) return
        Network.joinRequest = null
        if (r.ssid !== undefined) jf.ssid = r.ssid
        if (r.security) jf.security = r.security
        jf.hiddenTouched = false
        jf.password = ""
        jf.lastError = ""
        jf.form = Object.assign(EapLogin.defaults(), { identity: r.identity ?? "" })
        Qt.callLater(jf.bringIntoView)
    }
    Component.onCompleted: take()
    Connections {
        target: Network
        function onJoinRequestChanged() { jf.take() }
    }
    // scroll the page's Flickable so the form is in view
    function bringIntoView() {
        let f = jf.parent
        while (f && !(f.contentY !== undefined && f.contentItem !== undefined && f.contentHeight !== undefined)) f = f.parent
        if (!f) return
        const y = jf.mapToItem(f.contentItem, 0, 0).y
        scrollAnim.target = f
        scrollAnim.to = Math.max(0, Math.min(y - Tokens.space.s16, f.contentHeight - f.height))
        scrollAnim.restart()
    }
    NumberAnimation { id: scrollAnim; property: "contentY"; duration: Anim.medium; easing.type: Anim.standard }

    // ── Rows ────────────────────────────────────────────────────────────────
    SettingRow {
        first: true
        label: "Network name (SSID)"
        SearchField {
            objectName: "joinSsid"
            implicitWidth: 240
            implicitHeight: Properties.buttonHeight
            icon: ""
            text: jf.ssid
            onTextEdited: { jf.ssid = text; jf.lastError = "" }
        }
    }
    SettingRow {
        visible: Network.inRange.length > 0
        sub: true
        label: "In range"
        desc: "Pick one to fill in its name and security"
        Dropdown {
            implicitWidth: 240
            listWidth: 300
            options: [{ label: "Choose…", value: "" }].concat(Network.inRange.map(n => ({
                label: n.ssid + (n.kind === "login" ? "  ·  login" : n.kind === "open" ? "  ·  open" : ""), value: n.ssid })))
            value: jf.inRangeHas ? jf.ssid.trim() : ""
            onEdited: v => {
                if (v === "") return
                const n = Network.inRange.find(x => x.ssid === v)
                jf.ssid = v
                jf.hiddenTouched = false
                jf.lastError = ""
                if (n) jf.security = n.kind === "login" ? "wpa-eap" : n.kind === "open" ? "open" : (/WPA3/.test(n.security) && !/WPA2/.test(n.security) ? "sae" : "wpa-psk")
            }
        }
    }
    SettingRow {
        label: "Hidden network"
        desc: "For a network that doesn't show its name (on by itself for a name not in range)"
        ToggleSwitch {
            checked: jf.hidden
            onToggled: v => { jf.hiddenTouched = true; jf.hiddenPicked = v }
        }
    }
    SettingRow {
        label: "Security"
        Dropdown {
            implicitWidth: 300
            options: [{ label: "WPA / WPA2 Personal", value: "wpa-psk" }, { label: "WPA3 Personal", value: "sae" },
                      { label: "Enterprise (username and password)", value: "wpa-eap" }, { label: "None (open)", value: "open" }]
            value: jf.security
            onEdited: v => { jf.security = v; jf.lastError = "" }
        }
    }
    SettingRow {
        visible: !jf.enterprise && jf.security !== "open"
        label: "Password"
        SearchField {
            objectName: "joinPassword"
            implicitWidth: 240
            implicitHeight: Properties.buttonHeight
            icon: "󰌾"
            password: !showPw.active
            text: jf.password
            onTextEdited: jf.password = text
        }
        IconButton {
            id: showPw
            icon: active ? "󰈈" : "󰈉"
            tooltip: "Show password"
            onClicked: active = !active
        }
    }
    Reveal {
        open: jf.enterprise
        spacing: 0
        LoginFields {
            first: false
            form: jf.form
            password: jf.password
            fileOk: jf.fileOk
            onEdited: (field, value) => jf.editForm(field, value)
            onPasswordEdited: t => { jf.password = t; jf.lastError = "" }
        }
        Reveal {
            open: jf.enterprise && jf.check.warnings.length > 0
            spacing: Tokens.space.s6
            Repeater {
                model: jf.check.warnings
                Banner {
                    required property var modelData
                    Layout.leftMargin: Tokens.space.s12
                    Layout.rightMargin: Tokens.space.s12
                    tone: modelData.tone
                    text: modelData.text
                }
            }
            Item { implicitHeight: Tokens.space.s6 }
        }
    }
    SettingRow {
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s2
            Text {
                Layout.fillWidth: true
                text: Network.busy && jf.joining ? "Connecting…" : jf.lastError !== "" ? jf.lastError : jf.problem
                color: jf.lastError !== "" && !jf.joining ? Colors.red : Colors.fade(0.45)
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                wrapMode: Text.WordWrap
            }
            Text {
                Layout.fillWidth: true
                visible: jf.lastError !== "" && !jf.joining && jf.details !== "" && jf.details !== jf.lastError
                text: "Details: " + jf.details
                color: Colors.fade(0.45)
                font.pixelSize: Tokens.font.micro
                font.family: Properties.fontFamily
                wrapMode: Text.WordWrap
            }
        }
        ActionButton {
            visible: jf.enterprise
            icon: "󰆓"
            text: "Save for later"
            interactive: jf.laterProblem === "" && !Network.busy
            onClicked: jf.joinEnterprise(true)
        }
        ActionButton {
            icon: "󰖩"
            text: "Join"
            primary: true
            interactive: jf.problem === "" && !Network.busy
            onClicked: jf.enterprise ? jf.joinEnterprise(false) : jf.joinPersonal()
        }
    }

    function joinPersonal() {
        jf.joining = true
        jf.lastError = ""
        Network.joinHidden(jf.ssid.trim(), jf.security, jf.password, ok => {
            jf.joining = false
            if (ok) { jf.ssid = ""; jf.password = ""; jf.hiddenTouched = false }
        }, jf.hidden)
    }
    function joinEnterprise(later) {
        jf.joining = true
        jf.lastError = ""
        jf.details = ""
        const pw = jf.password
        jf.password = ""                  // the QML copy goes now; the call has its own
        Network.joinLogin(jf.form, pw, { ssid: jf.ssid.trim(), hidden: jf.hidden, saveOnly: later }, (ok, kind, text, uuid, details) => {
            jf.joining = false
            if (ok) {
                jf.ssid = ""
                jf.hiddenTouched = false
                jf.form = EapLogin.defaults()
                return
            }
            jf.lastError = kind === "unreachable" && !later ? text + " Use Save for later to keep it." : text
            jf.details = details
        })
    }
}
