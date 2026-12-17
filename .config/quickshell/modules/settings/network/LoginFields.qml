import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import ".."

// The rows of a Wi-Fi login (802.1X, spec 007), shared by the join form
// (JoinNetworkForm) and the profile editor's Login tab (LoginPane), inside a
// Section. Holds no state of its own: shows `form` (EapLogin form) and
// `password`, reports every change through the signals.
//   LoginFields { form: …; password: …; onEdited: (field, value) => …; onPasswordEdited: t => … }
ColumnLayout {
    id: lf
    property var form: EapLogin.defaults()
    property string password: ""
    property string passwordPlaceholder: "Password"
    property bool canReveal: false          // Show asks the parent for the saved one (revealRequested)
    property var fileOk: undefined          // the certificate file: readable? (undefined = not checked)
    property var changedFields: []          // fields with a draft (the editor's dot)
    property bool first: true               // the first row of its Section
    signal edited(string field, var value)
    signal passwordEdited(string text)
    signal revealRequested()

    Layout.fillWidth: true
    spacing: 0

    property bool more: form.outer !== "" || ["mschap", "gtc"].includes(form.inner)
    function dot(f) { return lf.changedFields.includes(f) }

    SettingRow {
        first: lf.first
        label: "Username"
        desc: "As your school gives it, e.g. name@school or SCHOOL\\name"
        changed: lf.dot("identity")
        SearchField {
            objectName: "loginUser"
            implicitWidth: 240
            implicitHeight: Properties.buttonHeight
            icon: "󰀄"
            clearable: false
            text: lf.form.identity ?? ""
            onTextEdited: lf.edited("identity", text)
        }
    }
    SettingRow {
        label: "Password"
        desc: lf.form.savePassword === false ? "Asked every time you connect" : ""
        changed: lf.dot("password")
        SearchField {
            objectName: "loginPassword"
            implicitWidth: 240
            implicitHeight: Properties.buttonHeight
            icon: "󰌾"
            password: !showPw.active
            clearable: false
            placeholderText: lf.passwordPlaceholder
            text: lf.password
            onTextEdited: lf.passwordEdited(text)
        }
        IconButton {
            id: showPw
            icon: active ? "󰈉" : "󰈈"
            tooltip: active ? "Hide password" : "Show password"
            onClicked: {
                active = !active
                if (active && lf.canReveal) lf.revealRequested()
            }
        }
    }
    SettingRow {
        label: "Save password"
        desc: lf.form.savePassword === false ? "Off: you type it each time, nothing is stored and it doesn't connect by itself"
                                             : "Kept by NetworkManager, readable only by the system, so it connects by itself"
        changed: lf.dot("savePassword")
        ToggleSwitch {
            checked: lf.form.savePassword !== false
            onToggled: v => lf.edited("savePassword", v)
        }
    }
    SettingRow {
        label: "Method"
        desc: "What your school's instructions call EAP method; PEAP is the most common"
        changed: lf.dot("method")
        Segmented {
            accessibleName: "Method"
            options: [{ label: "PEAP", value: "peap" }, { label: "TTLS", value: "ttls" }]
            value: lf.form.method
            onEdited: v => {
                lf.edited("method", v)
                // MSCHAP / GTC only exist for TTLS here
                if (v !== "ttls" && ["mschap", "gtc"].includes(lf.form.inner)) lf.edited("inner", "mschapv2")
            }
        }
    }
    SettingRow {
        label: "Inner method"
        desc: "Also called phase 2 authentication"
        changed: lf.dot("inner")
        Dropdown {
            implicitWidth: 240
            options: EapLogin.innerOptions(lf.form.method, lf.more)
            value: lf.form.inner
            onEdited: v => lf.edited("inner", v)
        }
    }
    SettingRow {
        label: "Server certificate"
        desc: lf.form.cert === "file" ? (lf.form.caFile === "" ? "Pick the certificate file from your school"
                                        : lf.fileOk === false ? "Can't read " + lf.form.caFile : lf.form.caFile)
            : lf.form.cert === "none" ? "Not checked" : "Checked against the certificates this system trusts"
        descError: lf.form.cert === "file" && lf.fileOk === false
        changed: lf.dot("cert") || lf.dot("caFile")
        wide: true
        RowLayout {
            spacing: Tokens.space.s8
            Segmented {
                accessibleName: "Server certificate"
                options: [{ label: "System certificates", value: "system" }, { label: "Certificate file", value: "file" }, { label: "Don't check", value: "none" }]
                value: lf.form.cert
                onEdited: v => lf.edited("cert", v)
            }
            ActionButton {
                visible: lf.form.cert === "file"
                icon: "󰈔"
                text: lf.form.caFile === "" ? "Pick file…" : "Change…"
                onClicked: Jobs.pickFile({ title: "Server certificate (CA) from your school", filters: ["Certificates | *.pem *.crt *.der *.cer"] },
                                         f => { if (f) lf.edited("caFile", String(f).replace(/^file:\/\//, "")) })
            }
        }
    }
    SettingRow {
        label: "Server domain"
        desc: "From your school's instructions, e.g. radius.school.example"
        changed: lf.dot("domain")
        SearchField {
            objectName: "loginDomain"
            implicitWidth: 240
            implicitHeight: Properties.buttonHeight
            icon: ""
            clearable: false
            placeholderText: "radius.example.org"
            text: lf.form.domain ?? ""
            onTextEdited: lf.edited("domain", text.trim())
        }
    }
    SettingRow {
        label: "More options"
        desc: "Outer identity, more inner methods"
        IconButton {
            icon: lf.more ? "󰅃" : "󰅀"
            tooltip: lf.more ? "Fewer options" : "More options"
            active: lf.more
            onClicked: lf.more = !lf.more
        }
    }
    Reveal {
        open: lf.more
        spacing: 0
        SettingRow {
            sub: true
            label: "Outer identity"
            desc: "Optional, sent before the encrypted part, e.g. anonymous@school"
            changed: lf.dot("outer")
            SearchField {
                objectName: "loginOuter"
                implicitWidth: 240
                implicitHeight: Properties.buttonHeight
                icon: ""
                clearable: false
                placeholderText: "anonymous@example.org"
                text: lf.form.outer ?? ""
                onTextEdited: lf.edited("outer", text.trim())
            }
        }
    }
}
