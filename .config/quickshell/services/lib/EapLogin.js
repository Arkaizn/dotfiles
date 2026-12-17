.pragma library

// Wi-Fi with a login (WPA-Enterprise / 802.1X), spec 007. Pure helpers for
// services/Network.qml, the control center's WifiList and the settings app's
// join form / Login tab. Tests: tests/lib.test.mjs ("eap login: …").
//
// How a login travels (SECURITY.md → Secrets): username and password only ever
// go on stdin, as lines of ONE `nmcli connection edit` session that holds the
// whole 802-1x block. NetworkManager refuses wpa-eap without an 802-1x setting
// and PEAP / TTLS without an identity, so split writes (argv modify first,
// secrets after) can't work, and argv is readable by every local user.

// ── Which networks need a login ──────────────────────────────────────────────
// Quickshell's WifiSecurityType names (WifiList maps the enum value to its name)
function securityKind(name) {
    if (name === "WpaEap" || name === "Wpa2Eap") return "login"
    if (name === "Wpa3SuiteB192" || name === "DynamicWep" || name === "Leap") return "unsupported"
    if (name === "Open" || name === "") return "open"
    return "personal"
}

// nmcli's SECURITY column, e.g. "WPA2 802.1X", "WPA1 WPA2", "" / "--"
function kindFromSecurityColumn(s) {
    const t = String(s ?? "").trim()
    if (/802\.1X/i.test(t)) return "login"
    if (t === "" || t === "--") return "open"
    return "personal"
}

// a profile's 802-11-wireless-security.key-mgmt
function kindFromKeyMgmt(m) {
    const t = String(m ?? "").trim()
    if (t === "wpa-eap") return "login"
    if (t === "wpa-eap-suite-b-192" || t === "ieee8021x") return "unsupported"
    if (t === "" || t === "--" || t === "none" || t === "owe") return "open"
    return "personal"
}

// ── Reading nmcli ────────────────────────────────────────────────────────────
// terse output: fields split at ':' except "\:"
function splitTerse(line) {
    const out = []
    let cur = ""
    for (let i = 0; i < line.length; i++) {
        const c = line[i]
        if (c === "\\" && i + 1 < line.length) { cur += line[++i]; continue }
        if (c === ":") { out.push(cur); cur = ""; continue }
        cur += c
    }
    out.push(cur)
    return out
}

// `nmcli -t -f SSID,SECURITY,SIGNAL device wifi list --rescan no`
// → [{ ssid, security, signal, kind }], one per SSID (strongest), strongest first
function parseWifiList(out) {
    const best = {}
    for (const line of String(out ?? "").split("\n")) {
        if (line.trim() === "") continue
        const f = splitTerse(line)
        const ssid = f[0] ?? ""
        if (ssid === "") continue
        const e = { ssid: ssid, security: f[1] ?? "", signal: parseInt(f[2]) || 0, kind: kindFromSecurityColumn(f[1]) }
        if (!best[ssid] || e.signal > best[ssid].signal) best[ssid] = e
    }
    return Object.keys(best).map(k => best[k]).sort((a, b) => b.signal - a.signal || (a.ssid < b.ssid ? -1 : 1))
}

// Network.wifiLoginsScript output: "@@<uuid>" then "key:value" lines (no secrets:
// the script keeps only these four keys) → { uuid: { ssid, mgmt, identity, flags } }
function parseWifiLogins(out) {
    const res = {}
    let cur = null
    for (const line of String(out ?? "").split("\n")) {
        const m = /^@@([0-9A-Za-z-]+)$/.exec(line)
        if (m) { cur = res[m[1]] = { ssid: "", mgmt: "", identity: "", flags: 0 }; continue }
        if (!cur) continue
        const i = line.indexOf(":")
        if (i <= 0) continue
        const k = line.slice(0, i), v = line.slice(i + 1)
        if (k === "802-11-wireless.ssid") cur.ssid = v
        else if (k === "802-11-wireless-security.key-mgmt") cur.mgmt = v === "--" ? "" : v
        else if (k === "802-1x.identity") cur.identity = v === "--" ? "" : v
        else if (k === "802-1x.password-flags") cur.flags = parseInt(v) || 0
    }
    return res
}

// the saved profile NetworkManager would use for `ssid`: the most recently used
// of those with that SSID. logins: parseWifiLogins(); connections: Network.connections
function loginFor(ssid, logins, connections) {
    let best = null
    for (const c of connections ?? []) {
        const l = logins?.[c.uuid]
        if (!l || l.ssid !== ssid) continue
        if (!best || (c.timestamp ?? 0) > best.timestamp) best = { uuid: c.uuid, name: c.name, timestamp: c.timestamp ?? 0, ssid: l.ssid, mgmt: l.mgmt, identity: l.identity, flags: l.flags }
    }
    return best
}

// ── Which keys are secret ────────────────────────────────────────────────────
// one rule for Network.modify and the profile editor: PSK, passwords, WEP keys,
// WireGuard / 802.1X private keys and their passwords, PINs, VPN secrets
function isSecretKey(k) {
    return /(^|[.-])(psk|password|password-raw|wep-key\d|private-key|preshared-key|secrets?|pin)$/i.test(String(k))
}
// also personal, so also never on argv
function isStdinKey(k) {
    return isSecretKey(k) || k === "802-1x.identity" || k === "802-1x.anonymous-identity"
}

// `remove` drafts hold a space-separated list of setting names
function removeList(v) { return String(v ?? "").split(/\s+/).filter(x => x !== "") }

// does this change set have to go through one `connection edit` session?
function needsEditSession(changes) {
    for (const k of Object.keys(changes ?? {})) {
        if (k.startsWith("802-1x.")) return true
        if (k === "802-11-wireless-security.key-mgmt" && String(changes[k]) === "wpa-eap") return true
        if (k === "remove" && removeList(changes[k]).includes("802-1x")) return true
    }
    return false
}

// the argv pairs for `nmcli connection modify` (non-edit path); "remove" expands
// to one pair per setting
function modifyArgs(changes, skip) {
    const out = []
    for (const k of Object.keys(changes ?? {})) {
        if (skip && skip(k)) continue
        if (k === "remove") { for (const r of removeList(changes[k])) out.push("remove", r); continue }
        out.push(k, String(changes[k]))
    }
    return out
}

// ── The login block ──────────────────────────────────────────────────────────
// form: { method: "peap"|"ttls", inner: "mschapv2"|"pap"|"mschap"|"gtc",
//         cert: "system"|"file"|"none", caFile, domain, outer, identity, savePassword }
function defaults() {
    return { method: "peap", inner: "mschapv2", cert: "system", caFile: "", domain: "", outer: "", identity: "", savePassword: true }
}

function innerOptions(method, more) {
    const base = [{ label: "MSCHAPv2", value: "mschapv2" }, { label: "PAP", value: "pap" }]
    return method === "ttls" && more ? base.concat([{ label: "MSCHAP", value: "mschap" }, { label: "GTC", value: "gtc" }]) : base
}

// the 802-1x keys (and key-mgmt) a form stands for, without the password:
// [[key, value]] in write order; "" = clear the key
function loginKeys(form) {
    const f = Object.assign(defaults(), form ?? {})
    const ca = f.cert === "file" ? String(f.caFile ?? "").trim() : ""
    return [
        ["802-11-wireless-security.key-mgmt", "wpa-eap"],
        ["802-1x.eap", f.method === "ttls" ? "ttls" : "peap"],
        ["802-1x.phase2-auth", f.inner || "mschapv2"],
        ["802-1x.system-ca-certs", f.cert === "system" ? "yes" : "no"],
        ["802-1x.ca-cert", ca],
        ["802-1x.domain-suffix-match", String(f.domain ?? "").trim()],
        ["802-1x.anonymous-identity", String(f.outer ?? "").trim()],
        ["802-1x.identity", String(f.identity ?? "")],
        ["802-1x.password-flags", f.savePassword === false ? "2" : "0"]
    ]
}

// a profile's settings (Network.load, edits applied) → form
function formFromSettings(s) {
    const g = k => { const v = s?.[k]; return v === undefined || v === "--" ? "" : String(v) }
    const eap = g("802-1x.eap").split(",")[0].trim()
    const ca = g("802-1x.ca-cert").replace(/^file:\/\//, "")
    return {
        method: eap === "ttls" ? "ttls" : "peap",
        inner: g("802-1x.phase2-auth") || "mschapv2",
        cert: ca !== "" ? "file" : g("802-1x.system-ca-certs") === "yes" ? "system" : "none",
        caFile: ca,
        domain: g("802-1x.domain-suffix-match"),
        outer: g("802-1x.anonymous-identity"),
        identity: g("802-1x.identity"),
        savePassword: (parseInt(g("802-1x.password-flags")) || 0) !== 2
    }
}

// ── The edit session ─────────────────────────────────────────────────────────
// changes: { key: value } (a "remove" key holds whole settings to drop) → the
// stdin text for `nmcli connection edit`, ending in save + quit. `fresh` (a new
// profile): empty values are left out instead of removed.
// Returns { text, error }; a value with a line break is refused.
function editLines(changes, fresh) {
    const keys = Object.keys(changes ?? {})
    const lines = []
    if (keys.includes("remove")) for (const r of removeList(changes.remove)) lines.push("remove " + r)
    for (const k of keys) {
        if (k === "remove") continue
        const v = String(changes[k] ?? "")
        if (/[\n\r]/.test(v) || /[\n\r\s]/.test(k)) return { text: "", error: isStdinKey(k) ? "A password or username can't contain a line break" : "A value can't contain a line break" }
        if (v === "") { if (!fresh) lines.push("remove " + k) }
        else lines.push("set " + k + " " + v)
    }
    lines.push("save", "quit")
    return { text: lines.join("\n") + "\n", error: "" }
}

// a new network's whole session: SSID, hidden, auto-connect off (on only once
// it worked, or for "Save for later" afterwards), the login block, the password
// (only when it is saved)
function newProfileChanges(ssid, hidden, form, password) {
    const ch = {
        "802-11-wireless.ssid": ssid,
        "802-11-wireless.hidden": hidden ? "yes" : "no",
        "connection.autoconnect": "no"
    }
    for (const [k, v] of loginKeys(form)) ch[k] = v
    if ((form?.savePassword ?? true) !== false) ch["802-1x.password"] = String(password ?? "")
    return ch
}

// the Jobs argv for Network.loginScript: never a username or a password.
// mode "new" (target = profile name) | "saved" (target = uuid) | "once" (uuid)
function jobArgv(script, mode, target, ssid, saveOnly) {
    return ["sh", "-c", script, "sh", mode, target, ssid ?? "", saveOnly ? "1" : "0"]
}

// the `nmcli` argv the script runs for the edit session
function editArgv(mode, target) {
    return mode === "new" ? ["nmcli", "connection", "edit", "type", "wifi", "con-name", target]
                          : ["nmcli", "connection", "edit", target]
}

// a name not taken yet: "ExampleNet", else "ExampleNet (login)", "ExampleNet (login 2)", …
function uniqueName(ssid, names) {
    const taken = new Set(names ?? [])
    if (!taken.has(ssid)) return ssid
    if (!taken.has(ssid + " (login)")) return ssid + " (login)"
    for (let i = 2; ; i++) if (!taken.has(ssid + " (login " + i + ")")) return ssid + " (login " + i + ")"
}

// ── Errors ───────────────────────────────────────────────────────────────────
// every occurrence of each value (password, username) → "••••", longest first
function scrub(text, values) {
    let t = String(text ?? "")
    const vs = (values ?? []).map(v => String(v ?? "")).filter(v => v !== "").sort((a, b) => b.length - a.length)
    for (const v of vs) t = t.split(v).join("••••")
    return t
}

// the first useful line of nmcli's complaint (prompts and warnings dropped)
function firstLine(text) {
    const l = String(text ?? "").split("\n").map(x => x.replace(/^(nmcli>\s*)+/, "").trim())
        .filter(x => x !== "" && !/^Warning:/.test(x) && !/^@@/.test(x))
    return (l[0] ?? "").replace(/^Error: /, "")
}

// step: "edit" (writing the profile) | "up" (connecting) | "file"
// → { kind: "wrong-login"|"certificate"|"unreachable"|"other", text }
// Mapping from synthetic fixtures until recorded on the laptop (spec 007).
function errorKind(step, text, ssid) {
    const t = String(text ?? "")
    const line = firstLine(t)
    if (step === "up") {
        if (/no network with ssid|could not be found|not found|timeout expired|timed out|out of range|not available|no suitable device|network lost/i.test(t))
            return { kind: "unreachable", text: "Couldn't reach " + (ssid || "the network") + "." }
        if (/certificate|\bca[- ]cert|\btls\b|domain.*match|server.*(cert|identity)/i.test(t))
            return { kind: "certificate", text: "The network's certificate wasn't accepted (domain / certificate don't match)." }
        if (/secrets were required|supplicant|authenticat|wrong password|login failed|password/i.test(t))
            return { kind: "wrong-login", text: "Login failed: check username and password." }
    }
    return { kind: "other", text: line || "Failed" }
}

// ── The form ─────────────────────────────────────────────────────────────────
// opts: { needPassword, fileOk (true / false / undefined = not checked yet) }
// → { problem: "" | why Connect is blocked, warnings: [{ id, tone, text }] }
function validate(form, password, opts) {
    const f = Object.assign(defaults(), form ?? {})
    const o = opts ?? {}
    let problem = ""
    if (String(f.identity ?? "").trim() === "") problem = "Enter your username"
    else if (o.needPassword && String(password ?? "") === "") problem = "Enter your password"
    else if (/[\n\r]/.test(String(f.identity)) || /[\n\r]/.test(String(password ?? ""))) problem = "A password or username can't contain a line break"
    else if (f.cert === "file" && String(f.caFile ?? "").trim() === "") problem = "Pick the certificate file"
    else if (f.cert === "file" && o.fileOk === false) problem = "Can't read " + String(f.caFile).trim()
    const warnings = []
    if (f.cert === "none")
        warnings.push({ id: "dont-check", tone: "warn", text: "Anyone can pretend to be this network and read your login. Only use this if your school says so." })
    else if (String(f.domain ?? "").trim() === "")
        warnings.push({ id: "no-domain", tone: "warn", text: "Add the server domain from your school's instructions, otherwise any server with a valid certificate is accepted." })
    return { problem: problem, warnings: warnings }
}
