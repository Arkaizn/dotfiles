import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."

// "Login" tab of the profile editor (Wi-Fi with 802.1X, spec 007): username,
// password, method, certificate. Everything is a draft of the editor (`ed.set`),
// applied by its apply bar; Network.modify sends a change that touches 802-1x
// as one `nmcli connection edit` session on stdin (EapLogin.js).
//   LoginPane { editor: <ProfileEditor> }
ColumnLayout {
    id: lp
    required property var editor
    readonly property var ed: editor
    Layout.fillWidth: true
    spacing: Tokens.space.s16

    readonly property string pwKey: "802-1x.password"
    // the profile's login, drafts included
    readonly property var form: EapLogin.formFromSettings(Object.assign({}, ed.orig, ed.edits))
    readonly property bool asksEachTime: form.savePassword === false
    readonly property bool pwSaved: ed.raw(pwKey) === "<hidden>"
    readonly property string ssid: ed.val("802-11-wireless.ssid") || ed.val("connection.id")
    readonly property var check: EapLogin.validate(form, "", { fileOk: ed.loginFileOk })

    // form field → the profile keys behind it
    readonly property var fieldKeys: ({
        identity: ["802-1x.identity"], method: ["802-1x.eap"], inner: ["802-1x.phase2-auth"],
        cert: ["802-1x.system-ca-certs", "802-1x.ca-cert"], caFile: ["802-1x.ca-cert"],
        domain: ["802-1x.domain-suffix-match"], outer: ["802-1x.anonymous-identity"],
        savePassword: ["802-1x.password-flags"], password: ["802-1x.password"]
    })
    readonly property var changedFields: Object.keys(fieldKeys).filter(f => fieldKeys[f].some(k => ed.changed(k)))

    // a draft equal to what's stored (nmcli writes "0 (none)", "file://…") is no draft
    function setKey(k, v) {
        const r = ed.raw(k)
        const same = k === "802-1x.password-flags" ? (parseInt(r) || 0) === (parseInt(v) || 0)
                   : k === "802-1x.ca-cert" ? r.replace(/^file:\/\//, "") === v
                   : r === v
        if (same) { const e = Object.assign({}, ed.edits); delete e[k]; ed.edits = e }
        else ed.set(k, v)
    }
    function edit(field, value) {
        const f = Object.assign({}, lp.form)
        f[field] = value
        for (const kv of EapLogin.loginKeys(f)) if (kv[0] !== ed.kmKey) setKey(kv[0], kv[1])
        // "ask every time": the stored password goes; back on: nothing to clear
        if (field === "savePassword") {
            if (value === false && lp.pwSaved) ed.set(pwKey, "")
            else { const e = Object.assign({}, ed.edits); delete e[pwKey]; ed.edits = e }
        }
    }
    function editPassword(t) {
        if (t === "") { const e = Object.assign({}, ed.edits); delete e[pwKey]; ed.edits = e }
        else ed.set(pwKey, t)
    }

    // the certificate file: readable? (blocks Apply when not, via ed.problems)
    readonly property string caPath: form.cert === "file" ? form.caFile : ""
    onCaPathChanged: checkFile()
    Component.onCompleted: checkFile()
    function checkFile() {
        if (caPath === "") { ed.loginFileOk = undefined; return }
        const p = caPath
        Network.fileReadable(p, ok => { if (lp.caPath === p) ed.loginFileOk = ok })
    }

    Section {
        Layout.fillWidth: true
        title: "Login"
        icon: "󰍂"
        LoginFields {
            form: lp.form
            password: ed.changed(lp.pwKey) ? ed.val(lp.pwKey) : (ed.secrets[lp.pwKey] ?? "")
            // nmcli shows every secret as <hidden>, set or not
            passwordPlaceholder: lp.asksEachTime ? "asked when connecting" : "hidden, type to change"
            canReveal: !lp.asksEachTime && !ed.changed(lp.pwKey)
            fileOk: ed.loginFileOk
            changedFields: lp.changedFields
            onEdited: (field, value) => lp.edit(field, value)
            onPasswordEdited: t => lp.editPassword(t)
            onRevealRequested: if (ed.secrets[lp.pwKey] === undefined)
                Network.secret(ed.uuid, lp.pwKey, v => { const s = Object.assign({}, ed.secrets); s[lp.pwKey] = v; ed.secrets = s })
        }
    }

    Reveal {
        open: lp.check.warnings.length > 0
        spacing: Tokens.space.s8
        Repeater {
            model: lp.check.warnings
            Banner {
                required property var modelData
                tone: modelData.tone
                text: modelData.text
            }
        }
    }

    // ── Status ──────────────────────────────────────────────────────────────
    property bool connecting: false
    property string lastError: ""
    property string onceText: ""             // "ask every time": typed here, gone after the try

    Section {
        Layout.fillWidth: true
        title: "Right now"
        icon: "󰄨"
        SettingRow {
            first: true
            label: lp.connecting ? "Connecting…" : ed.isActive ? "Connected" : "Not connected"
            desc: lp.lastError !== "" ? lp.lastError
                : ed.isActive ? "On " + ed.device
                : ed.changeCount > 0 ? "Apply the changes first"
                : lp.asksEachTime ? "Type the password to connect once; it isn't stored" : ""
            descError: lp.lastError !== ""
            SearchField {
                visible: !ed.isActive && lp.asksEachTime
                objectName: "loginOnce"
                implicitWidth: 200
                implicitHeight: Properties.buttonHeight
                icon: "󰌾"
                password: true
                clearable: false
                placeholderText: "Password"
                text: lp.onceText
                onTextEdited: lp.onceText = text
            }
            // the header's Connect covers a stored password; this one is for "ask every time"
            ActionButton {
                visible: !ed.isActive && lp.asksEachTime
                icon: "󰖩"
                text: "Connect once"
                interactive: !Network.busy && !lp.connecting && ed.changeCount === 0 && (!lp.asksEachTime || lp.onceText !== "")
                onClicked: {
                    lp.lastError = ""
                    lp.connecting = true
                    const done = (ok, kind, text) => { lp.connecting = false; lp.lastError = ok ? "" : text; lp.onceText = ""; if (ok) ed.load() }
                    Network.connectOnce(ed.uuid, lp.ssid, lp.onceText, done)
                }
            }
        }
    }
}
