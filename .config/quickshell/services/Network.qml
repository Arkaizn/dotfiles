pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.services
import qs.services.lib

// NetworkManager for the settings app's Network page (modules/settings/network).
// Everything goes through `nmcli` (system connections can be changed by the
// logged-in user; global DNS and the hostname ask for the password through
// the shell's polkit agent, modules/polkit).
//
//   devices      interfaces with live state, addresses, DNS and DHCP lease
//   connections  saved profiles
//   load(uuid)   every setting of a profile (key → value, nmcli's names)
//   modify(...)  change settings; on an active connection they're re-applied
//   applySafely  the same, but reverted after 20s unless keep() is called
//   dnsStatus    what systemd-resolved uses per link (split DNS, SplitDns.js)
//   joinLogin …  Wi-Fi with a login (802.1X, spec 007, EapLogin.js)
//
// While a page watches (`watchers` > 0), `nmcli monitor` triggers refreshes.
Singleton {
    id: root

    property var devices: []
    property var connections: []
    property var resolved: []          // [{ link, servers: [] }] from resolvectl
    property var globalDns: ({ servers: [], searches: [] })
    property string hostname: ""
    property bool networking: true
    property bool wifiEnabled: false
    property bool wifiHardware: false
    property string connectivity: ""
    property bool loaded: false
    property bool busy: false

    // last result of an action, shown as a toast: { text, error, id }
    property var message: null
    function say(text, error) { message = { text: text, error: !!error, id: Date.now() } }

    // ── Running commands ─────────────────────────────────────────────────────
    // cb(code, stdout, stderr)
    function run(command, cb) { Jobs.run(command, cb) }

    // the first useful line of nmcli's complaint
    function errorText(e, fallback) {
        const l = String(e ?? "").split("\n").map(x => x.trim()).filter(x => x !== "" && !/^Warning:/.test(x))
        return (l[0] ?? fallback ?? "Failed").replace(/^Error: /, "")
    }

    // ── Reading ──────────────────────────────────────────────────────────────
    // terse output: fields split at ':' except "\:"
    function splitTerse(line) { return EapLogin.splitTerse(line) }

    function unescapeTerse(s) { return String(s).replace(/\\(.)/g, "$1") }

    readonly property string refreshScript:
        'echo @@CONNS; nmcli -t -f NAME,UUID,TYPE,DEVICE,AUTOCONNECT,ACTIVE,STATE,TIMESTAMP,AUTOCONNECT-PRIORITY connection show\n'
        + 'echo @@DEVS; nmcli -t -f GENERAL,CAPABILITIES,IP4,DHCP4,IP6 device show\n'
        + 'echo @@GENERAL; nmcli -t -f STATE,CONNECTIVITY,WIFI-HW,WIFI general status; nmcli networking; nmcli general hostname\n'
        + 'echo @@RESOLVED; resolvectl dns 2>/dev/null\n'
        + 'echo @@GLOBALDNS; busctl --json=short get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager'
        + ' org.freedesktop.NetworkManager GlobalDnsConfiguration 2>/dev/null\n'

    property bool _refreshing: false
    property bool _again: false

    function refresh() {
        if (_refreshing) { _again = true; return }
        _refreshing = true
        run(["sh", "-c", refreshScript], (code, out) => {
            _refreshing = false
            parse(out)
            if (_again) { _again = false; refresh() }
        })
    }

    function parse(text) {
        const sections = {}
        let cur = null
        for (const line of text.split("\n")) {
            const m = /^@@([A-Z]+)$/.exec(line)
            if (m) { cur = m[1]; sections[cur] = []; continue }
            if (cur) sections[cur].push(line)
        }

        root.connections = (sections.CONNS ?? []).filter(l => l !== "").map(l => {
            const f = splitTerse(l)
            return { name: f[0], uuid: f[1], type: f[2], device: f[3], autoconnect: f[4] === "yes",
                     active: f[5] === "yes", state: f[6], timestamp: parseInt(f[7]) || 0, priority: parseInt(f[8]) || 0 }
        })

        // devices: blocks of KEY:value separated by blank lines
        const devs = []
        let d = null
        for (const line of (sections.DEVS ?? []).concat([""])) {
            if (line === "") { if (d) devs.push(d); d = null; continue }
            const i = line.indexOf(":")
            if (i < 0) continue
            if (!d) d = {}
            const k = line.slice(0, i), v = line.slice(i + 1)
            const base = k.replace(/\[\d+\]$/, "")
            if (base !== k) (d[base] = d[base] ?? []).push(v)
            else d[k] = v
        }
        root.devices = devs.map(deviceFrom).filter(x => x.name !== "")

        const g = sections.GENERAL ?? []
        const st = splitTerse(g[0] ?? "")
        root.connectivity = st[1] ?? ""
        root.wifiHardware = st[2] === "enabled"
        root.wifiEnabled = st[3] === "enabled"
        root.networking = (g[1] ?? "enabled").trim() !== "disabled"
        root.hostname = (g[2] ?? "").trim()

        const res = []
        for (const line of sections.RESOLVED ?? []) {
            const m = /^(Global|Link \d+ \(([^)]+)\)):\s*(.*)$/.exec(line)
            if (m) res.push({ link: m[2] ?? "Global", servers: m[3].trim() === "" ? [] : m[3].trim().split(/\s+/) })
        }
        root.resolved = res

        let gd = { servers: [], searches: [] }
        try {
            const j = JSON.parse((sections.GLOBALDNS ?? []).join("\n")).data ?? {}
            gd = {
                servers: j.domains?.data?.["*"]?.data?.servers?.data ?? [],
                searches: j.searches?.data ?? []
            }
        } catch (e) {}
        root.globalDns = gd
        root.loaded = true
    }

    function deviceFrom(d) {
        const stateRaw = d["GENERAL.STATE"] ?? ""
        const code = parseInt(stateRaw) || 0
        const name = d["GENERAL.DEVICE"] ?? ""
        const opts = {}
        for (const o of d["DHCP4.OPTION"] ?? []) {
            const m = /^(\S+) = (.*)$/.exec(o)
            if (m) opts[m[1]] = m[2]
        }
        const routes = r => (r ?? []).map(x => {
            const m = /dst = ([^,]+), nh = ([^,]+), mt = (\d+)/.exec(x)
            return m ? { dest: m[1], via: m[2], metric: parseInt(m[3]) } : null
        }).filter(x => x)
        return {
            name: name,
            type: d["GENERAL.TYPE"] ?? "",
            vendor: d["GENERAL.VENDOR"] ?? "",
            product: d["GENERAL.PRODUCT"] ?? "",
            driver: d["GENERAL.DRIVER"] ?? "",
            mac: d["GENERAL.HWADDR"] ?? "",
            mtu: parseInt(d["GENERAL.MTU"]) || 0,
            stateCode: code,
            state: (/\((.*)\)/.exec(stateRaw)?.[1]) ?? stateRaw,
            external: /externally/.test(stateRaw),
            connection: d["GENERAL.CONNECTION"] ?? "",
            uuid: d["GENERAL.CON-UUID"] ?? "",
            managed: (d["GENERAL.NM-MANAGED"] ?? "yes") === "yes",
            software: (d["GENERAL.IS-SOFTWARE"] ?? "no") === "yes",
            sysVirtual: /\/virtual\//.test(d["GENERAL.UDI"] ?? ""),
            speed: (d["CAPABILITIES.SPEED"] ?? "").replace("unknown", ""),
            ip4: d["IP4.ADDRESS"] ?? [],
            gw4: d["IP4.GATEWAY"] ?? "",
            dns4: d["IP4.DNS"] ?? [],
            search4: d["IP4.SEARCHES"] ?? d["IP4.DOMAIN"] ?? [],
            routes4: routes(d["IP4.ROUTE"]),
            ip6: d["IP6.ADDRESS"] ?? [],
            gw6: d["IP6.GATEWAY"] ?? "",
            dns6: d["IP6.DNS"] ?? [],
            dhcp: Object.keys(opts).length === 0 ? null : {
                server: opts.dhcp_server_identifier ?? "",
                address: opts.ip_address ?? "",
                mask: opts.subnet_mask ?? "",
                routers: (opts.routers ?? "").split(" ").filter(x => x),
                dns: (opts.domain_name_servers ?? "").split(" ").filter(x => x),
                domain: opts.domain_name ?? "",
                leaseTime: parseInt(opts.dhcp_lease_time) || 0,
                expiry: parseInt(opts.expiry) || 0
            }
        }
    }

    // ── Watching ─────────────────────────────────────────────────────────────
    property int watchers: 0

    Process {
        running: root.watchers > 0
        command: ["nmcli", "monitor"]
        stdout: SplitParser { onRead: refreshTimer.restart() }
        onRunningChanged: if (running) root.refresh()
    }

    Timer { id: refreshTimer; interval: 500; onTriggered: root.refresh() }

    // the lease countdown and "expires in" texts tick with this
    property real now: Date.now()
    Timer { running: root.watchers > 0; interval: 1000; repeat: true; onTriggered: root.now = Date.now() }

    // ── One profile ──────────────────────────────────────────────────────────
    // cb({ settings: { "ipv4.method": "auto", … }, active: { "IP4.ADDRESS": [...] } } | null, error)
    function load(uuid, cb) {
        run(["nmcli", "-t", "connection", "show", uuid], (code, out, err) => {
            if (code !== 0) { cb(null, errorText(err, "Couldn't read the profile")); return }
            const settings = {}, active = {}
            for (const line of out.split("\n")) {
                const i = line.indexOf(":")
                if (i <= 0) continue
                const k = line.slice(0, i), v = line.slice(i + 1)
                if (/^[a-z0-9]/.test(k)) settings[k] = v
                else {
                    const base = k.replace(/\[\d+\]$/, "")
                    if (base !== k) (active[base] = active[base] ?? []).push(v)
                    else active[k] = v
                }
            }
            cb({ settings: settings, active: active }, "")
        })
    }

    // a secret (Wi-Fi password, …), only read when asked for
    function secret(uuid, key, cb) {
        run(["nmcli", "-s", "-g", key, "connection", "show", uuid], (code, out) => cb(code === 0 ? unescapeTerse(out.replace(/\n$/, "")) : ""))
    }

    // ── Changing ─────────────────────────────────────────────────────────────
    // changes: { key: value }. With `device` (the connection is active there)
    // the change is re-applied right away: `device reapply` keeps the link up
    // when it can, otherwise the connection is brought up again. Device
    // "@reconnect" (plugin VPNs: their device is the parent link, reapply
    // there wouldn't touch the VPN) skips reapply and reconnects directly.
    // A reconnect prints @@RECONNECTED, so cb can tell the user.
    // $1 uuid, $2 device ("" = don't reapply), then key value pairs; secrets
    // come on stdin as "key value" lines (never argv: /proc/*/cmdline is
    // readable by every user) and go in through `nmcli connection edit`
    readonly property string modifyScript:
        'uuid=$1; dev=$2; shift 2\n'
        + 'if [ $# -gt 0 ]; then out=$(nmcli connection modify "$uuid" "$@" 2>&1) || { printf "%s\\n" "$out" >&2; exit 1; }; fi\n'
        + 'secrets=$(cat)\n'
        + 'if [ -n "$secrets" ]; then\n'
        + '  out=$( { printf "%s\\n" "$secrets" | sed "s/^/set /"; printf "save\\nquit\\n"; } | nmcli connection edit "$uuid" 2>&1)\n'
        + '  if printf "%s" "$out" | grep -qi "^error"; then printf "%s\\n" "$out" | grep -i "^error" | head -3 >&2; exit 1; fi\n'
        + 'fi\n'
        + 'if [ -n "$dev" ]; then\n'
        + '  if [ "$dev" != @reconnect ]; then nmcli device reapply "$dev" >/dev/null 2>&1 && exit 0; fi\n'
        + '  out=$(nmcli --wait 20 connection up "$uuid" 2>&1) || { printf "Saved, but activating failed: %s\\n" "$out" >&2; exit 2; }\n'
        + '  echo @@RECONNECTED\n'
        + 'fi'

    // keys whose value is a secret: PSK, passwords, WEP keys, WireGuard private keys, PINs
    // (one rule with the profile editor: EapLogin.isSecretKey)
    function isSecretKey(k) { return EapLogin.isSecretKey(k) }
    // cb(ok, error, how): how = "reapplied" | "reconnected" | "saved" ("" on failure)
    // A change that touches 802.1X goes whole through one `connection edit`
    // session on stdin (editScript): NetworkManager refuses wpa-eap without its
    // 802-1x block, and the username must not go on argv.
    function modify(uuid, changes, device, cb) {
        if (EapLogin.needsEditSession(changes)) { editSession(uuid, changes, device, cb); return }
        const args = [], secrets = []
        for (const k of Object.keys(changes)) {
            const v = String(changes[k])
            if (k === "remove") { for (const r of EapLogin.removeList(v)) args.push("remove", r); continue }
            if (!EapLogin.isStdinKey(k)) { args.push(k, v); continue }
            if (/[\n\r]/.test(v)) { if (cb) cb(false, "A password can't contain a line break"); return }
            secrets.push(k + " " + v)
        }
        if (args.length === 0 && secrets.length === 0) { if (cb) cb(true, "", "saved"); return }
        root.busy = true
        Jobs.runInput(["sh", "-c", modifyScript, "sh", uuid, device ?? ""].concat(args), secrets.length ? secrets.join("\n") + "\n" : "", (code, out, err) => {
            root.busy = false
            refreshTimer.restart()
            const how = code !== 0 ? "" : !device ? "saved" : /@@RECONNECTED/.test(out) ? "reconnected" : "reapplied"
            if (cb) cb(code === 0, code === 0 ? "" : errorText(err), how)
        })
    }

    // $1 uuid, $2 device ("" = don't reapply); stdin: the whole session
    // (EapLogin.editLines). Only "successfully updated" counts as saved.
    readonly property string editScript:
        'export LC_ALL=C.UTF-8; uuid=$1; dev=$2\n'
        + 'lines=$(cat)\n'
        + 'out=$(printf "%s\\n" "$lines" | nmcli connection edit "$uuid" 2>&1); lines=\n'
        + 'if ! printf "%s" "$out" | grep -qE "successfully (updated|saved)"; then\n'
        + '  e=$(printf "%s\\n" "$out" | grep -oE "Error: .*" | head -3); printf "%s\\n" "${e:-Could not save the profile}" >&2; exit 1\n'
        + 'fi\n'
        + 'if [ -n "$dev" ]; then\n'
        + '  if [ "$dev" != @reconnect ]; then nmcli device reapply "$dev" >/dev/null 2>&1 && exit 0; fi\n'
        + '  out=$(nmcli --wait 20 connection up "$uuid" 2>&1) || { printf "Saved, but activating failed: %s\\n" "$out" >&2; exit 2; }\n'
        + '  echo @@RECONNECTED\n'
        + 'fi'

    function editSession(uuid, changes, device, cb) {
        const ed = EapLogin.editLines(changes, false)
        if (ed.error !== "") { if (cb) cb(false, ed.error); return }
        const personal = Object.keys(changes).filter(k => EapLogin.isStdinKey(k)).map(k => changes[k])
        root.busy = true
        Jobs.runInput(["sh", "-c", editScript, "sh", uuid, device ?? ""], ed.text, (code, out, err) => {
            root.busy = false
            refreshTimer.restart()
            readWifiLogins()
            const how = code !== 0 ? "" : !device ? "saved" : /@@RECONNECTED/.test(out) ? "reconnected" : "reapplied"
            if (cb) cb(code === 0, code === 0 ? "" : EapLogin.scrub(errorText(err), personal), how)
        })
    }

    // ── Safe apply: revert after 20s unless kept ─────────────────────────────
    // Kept across shell reloads (editing the config reloads the shell), so a
    // pending revert still happens: the countdown continues from `deadline`.
    property alias pending: persist.pending   // { uuid, device, name, old: { key: value } }
    property int countdown: 0

    PersistentProperties {
        id: persist
        reloadableId: "networkSafeApply"
        property var pending: null
        property real deadline: 0
        onLoaded: {
            if (!pending) return
            root.countdown = Math.ceil((deadline - Date.now()) / 1000)
            if (root.countdown <= 0) root.revert()
            else safeTimer.restart()
        }
    }

    function applySafely(uuid, name, device, changes, old, cb) {
        modify(uuid, changes, device, (ok, err, how) => {
            if (ok && device) {
                root.pending = { uuid: uuid, device: device, name: name, old: old }
                persist.deadline = Date.now() + 20000
                root.countdown = 20
                safeTimer.restart()
            }
            if (cb) cb(ok, err, how)
        })
    }

    function keep() {
        safeTimer.stop()
        if (root.pending) say("Kept the new settings of " + root.pending.name)
        root.pending = null
    }

    function revert() {
        safeTimer.stop()
        const p = root.pending
        root.pending = null
        if (!p) return
        modify(p.uuid, p.old, p.device, (ok, err, how) =>
            say(!ok ? "Reverting failed: " + err
                : how === "reconnected" ? "Reverted: " + p.name + " was reconnected" : "Reverted " + p.name, !ok))
    }

    Timer {
        id: safeTimer
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown = Math.ceil((persist.deadline - Date.now()) / 1000)
            if (root.countdown <= 0) root.revert()
        }
    }

    // ── Actions ──────────────────────────────────────────────────────────────
    // cmd → toast with `done` on success, nmcli's error otherwise
    function act(cmd, done, cb) {
        root.busy = true
        run(cmd, (code, out, err) => {
            root.busy = false
            refreshTimer.restart()
            if (code === 0) { if (done) say(done) }
            else say(errorText(err), true)
            if (cb) cb(code === 0, out)
        })
    }

    function up(uuid, device, name) {
        act(["nmcli", "--wait", "30", "connection", "up", uuid].concat(device ? ["ifname", device] : []),
            "Connected " + (name ?? ""))
    }
    function down(uuid, name) { act(["nmcli", "connection", "down", uuid], "Disconnected " + (name ?? "")) }
    function deviceConnect(dev) { act(["nmcli", "--wait", "30", "device", "connect", dev], dev + " connected") }
    function deviceDisconnect(dev) { act(["nmcli", "device", "disconnect", dev], dev + " disconnected") }
    // re-runs DHCP etc. without dropping the link where possible
    function renew(dev) {
        act(["sh", "-c", 'nmcli device reapply "$1" || nmcli --wait 30 device connect "$1"', "sh", dev], "Renewed " + dev)
    }
    function setManaged(dev, on) { act(["nmcli", "device", "set", dev, "managed", on ? "yes" : "no"], dev + (on ? " managed again" : " left alone by NetworkManager")) }
    function remove(uuid, name) { act(["nmcli", "connection", "delete", uuid], "Deleted " + name) }
    function clone(uuid, name, cb) { act(["nmcli", "connection", "clone", uuid, name], "Duplicated as " + name, cb) }
    function setNetworking(on) { act(["nmcli", "networking", on ? "on" : "off"], "Networking " + (on ? "on" : "off")) }
    // captive portal: open NetworkManager's check address in the browser - the
    // portal answers it with its login page
    function openPortal() {
        run(["busctl", "get-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
             "org.freedesktop.NetworkManager", "ConnectivityCheckUri"], (code, out) => {
            const m = /"(.+)"/.exec(out)
            Quickshell.execDetached(["xdg-open", m ? m[1] : "http://neverssl.com"])
        })
    }
    // ask NetworkManager to check the connectivity now
    function recheck(cb) {
        run(["nmcli", "networking", "connectivity", "check"], () => { refresh(); if (cb) cb() })
    }
    function setWifi(on) { act(["nmcli", "radio", "wifi", on ? "on" : "off"], "Wi-Fi " + (on ? "on" : "off")) }
    // asks for the password (polkit)
    function setHostname(h) { act(["nmcli", "general", "hostname", h], "Hostname set to " + h) }

    // add a profile; cb(uuid) with the new one's uuid
    function add(type, name, ifname, extra, cb) {
        const cmd = ["nmcli", "-t", "connection", "add", "type", type, "con-name", name]
            .concat(ifname ? ["ifname", ifname] : []).concat(extra ?? [])
        act(cmd, "Added " + name, (ok, out) => {
            const m = /\(([0-9a-f-]{36})\)/.exec(out)
            if (cb) cb(ok && m ? m[1] : "")
        })
    }

    // Hidden Wi-Fi network: a new profile, its password set through nmcli's
    // editor on stdin (never on a command line), then connect; on failure the
    // profile is removed again. Auto-connect only once it worked.
    //   security: "open" | "wpa-psk" (WPA / WPA2) | "sae" (WPA3)
    readonly property string hiddenScript:
        'ssid=$1; sec=$2; hid=${3:-yes}\n'
        + 'set -- nmcli -t connection add type wifi con-name "$ssid" ssid "$ssid" autoconnect no 802-11-wireless.hidden "$hid"\n'
        + '[ "$sec" = open ] || set -- "$@" wifi-sec.key-mgmt "$sec"\n'
        + 'out=$("$@" 2>&1) || { printf "%s\\n" "$out" >&2; exit 1; }\n'
        + 'uuid=$(printf "%s" "$out" | grep -oE "[0-9a-f-]{36}" | tail -n 1)\n'
        + 'if [ "$sec" != open ]; then\n'
        + '  IFS= read -r pw\n'
        + '  printf "set 802-11-wireless-security.psk %s\\nsave\\nquit\\n" "$pw" | nmcli connection edit "$uuid" >/dev/null 2>&1'
        + ' || { nmcli connection delete "$uuid" >/dev/null 2>&1; echo "Could not store the password" >&2; exit 1; }\n'
        + 'fi\n'
        + 'out=$(nmcli --wait 40 connection up "$uuid" 2>&1) || { nmcli connection delete "$uuid" >/dev/null 2>&1; printf "%s\\n" "$out" >&2; exit 2; }\n'
        + 'nmcli connection modify "$uuid" connection.autoconnect yes\n'

    // hidden: false for a network in range (the join form's Hidden switch); default true
    function joinHidden(ssid, security, password, cb, hidden) {
        root.busy = true
        Jobs.runInput(["sh", "-c", hiddenScript, "sh", ssid, security, hidden === false ? "no" : "yes"], security === "open" ? "" : password + "\n", (code, out, err) => {
            root.busy = false
            refreshTimer.restart()
            if (code === 0) say("Connected to " + ssid)
            else say(errorText(err), true)
            if (cb) cb(code === 0)
        })
    }

    // ── Wi-Fi with a login (802.1X, spec 007) ────────────────────────────────
    // Username and password only on stdin, the whole 802-1x block in one
    // `nmcli connection edit` session (EapLogin.js, SECURITY.md → Secrets).
    //   $1 mode: new (a new profile, $2 = its name) | saved ($2 = uuid) | once ($2 = uuid,
    //      "ask every time": stdin is the passwd-file, nothing stored)
    //   $3 SSID (only for the messages), $4 1 = save only, don't connect ("Save for later")
    // stdin: the session's lines; for a new profile whose password isn't saved,
    // "@@ONCE" and then the passwd-file line follow. stderr: "@@STEP edit|up", then the error.
    // A new profile that fails to connect is deleted again; auto-connect is
    // turned on once it worked (or right away for "Save for later").
    readonly property string loginScript:
        'export LC_ALL=C.UTF-8; mode=$1; target=$2; only=$4\n'
        + 'step() { printf "@@STEP %s\\n" "$1" >&2; }\n'
        + 'if [ "$mode" = once ]; then\n'
        + '  out=$(nmcli --wait 40 connection up "$target" passwd-file /dev/stdin 2>&1) || { step up; printf "%s\\n" "$out" >&2; exit 2; }\n'
        + '  exit 0\n'
        + 'fi\n'
        + 'lines=; once=; nl=\'\n\'\n'
        + 'while IFS= read -r l; do [ "$l" = @@ONCE ] && { IFS= read -r once; break; }; lines="$lines$l$nl"; done\n'
        + 'if [ "$mode" = new ]; then\n'
        + '  out=$( { printf "set connection.permissions user:%s\\n" "$(id -un)"; printf "%s" "$lines"; } | nmcli connection edit type wifi con-name "$target" 2>&1)\n'
        + 'else\n'
        + '  out=$(printf "%s" "$lines" | nmcli connection edit "$target" 2>&1)\n'
        + 'fi\n'
        + 'lines=\n'
        + 'if ! printf "%s" "$out" | grep -qE "successfully (saved|updated)"; then\n'
        + '  step edit; e=$(printf "%s\\n" "$out" | grep -oE "Error: .*" | head -3); printf "%s\\n" "${e:-Could not save the profile}" >&2; exit 1\n'
        + 'fi\n'
        + 'uuid=$target\n'
        + 'if [ "$mode" = new ]; then\n'
        + '  uuid=$(printf "%s" "$out" | grep -oE "\\([0-9a-f-]{36}\\) successfully" | grep -oE "[0-9a-f-]{36}" | tail -n 1)\n'
        + '  [ -n "$uuid" ] || { step edit; echo "Saved, but the new profile could not be found" >&2; exit 1; }\n'
        + '  echo "@@UUID $uuid"\n'
        + 'fi\n'
        + 'if [ "$only" = 1 ]; then nmcli connection modify "$uuid" connection.autoconnect yes >/dev/null 2>&1; exit 0; fi\n'
        + 'if [ -n "$once" ]; then out=$(printf "%s\\n" "$once" | nmcli --wait 40 connection up "$uuid" passwd-file /dev/stdin 2>&1); ok=$?; once=\n'
        + 'else out=$(nmcli --wait 40 connection up "$uuid" 2>&1); ok=$?; fi\n'
        + 'if [ $ok -ne 0 ]; then\n'
        + '  [ "$mode" = new ] && nmcli connection delete "$uuid" >/dev/null 2>&1\n'
        + '  step up; printf "%s\\n" "$out" >&2; exit 2\n'
        + 'fi\n'
        + '[ "$mode" = new ] && nmcli connection modify "$uuid" connection.autoconnect yes >/dev/null 2>&1\n'
        + 'exit 0'

    // the run behind joinLogin / setLogin / connectOnce. cb(ok, kind, text, uuid, details)
    function runLogin(mode, target, ssid, saveOnly, input, personal, cb) {
        root.busy = true
        Jobs.runInput(EapLogin.jobArgv(loginScript, mode, target, ssid, saveOnly), input, (code, out, err) => {
            root.busy = false
            refreshTimer.restart()
            readWifiLogins()
            const uuid = /@@UUID ([0-9a-f-]{36})/.exec(out)?.[1] ?? (mode === "new" ? "" : target)
            if (code === 0) {
                say(saveOnly ? "Saved " + ssid + " for later" : "Connected to " + ssid)
                if (cb) cb(true, "", "", uuid, "")
                return
            }
            const step = /@@STEP (\w+)/.exec(err)?.[1] ?? "edit"
            const clean = EapLogin.scrub(err, personal)
            const e = EapLogin.errorKind(step, clean, ssid)
            const details = EapLogin.firstLine(clean)
            say(e.text, true)
            if (cb) cb(false, e.kind, e.text, uuid, details)
        })
    }

    // a new network with a login. form: EapLogin form; opts: { ssid, hidden, saveOnly }
    function joinLogin(form, password, opts, cb) {
        const ssid = String(opts?.ssid ?? "").trim()
        const pw = String(password ?? "")
        const v = EapLogin.validate(form, pw, { needPassword: !(opts?.saveOnly && form.savePassword === false) })
        if (ssid === "" || v.problem !== "") { if (cb) cb(false, "other", ssid === "" ? "Enter the network name" : v.problem, "", ""); return }
        const save = form.savePassword !== false
        const ed = EapLogin.editLines(EapLogin.newProfileChanges(ssid, !!opts?.hidden, form, pw), true)
        if (ed.error !== "") { if (cb) cb(false, "other", ed.error, "", ""); return }
        const name = EapLogin.uniqueName(ssid, root.connections.map(c => c.name))
        const input = ed.text + (!save && !opts?.saveOnly ? "@@ONCE\n802-1x.password:" + pw + "\n" : "")
        runLogin("new", name, ssid, !!opts?.saveOnly, input, [pw, form.identity, form.outer], cb)
    }

    // a saved network: a new login (username and / or password), then connect.
    // changes: extra 802-1x keys (Login tab defaults stay as they are)
    function setLogin(uuid, ssid, identity, password, cb) {
        const pw = String(password ?? "")
        const ch = { "802-1x.identity": String(identity ?? ""), "802-1x.password": pw }
        const ed = EapLogin.editLines(ch, false)
        if (ed.error !== "" || pw === "" || ch["802-1x.identity"].trim() === "") {
            if (cb) cb(false, "other", ed.error || (pw === "" ? "Enter your password" : "Enter your username"), uuid, ""); return
        }
        runLogin("saved", uuid, ssid, false, ed.text, [pw, identity], cb)
    }

    // "ask every time" (password-flags 2): the password only for this connect
    function connectOnce(uuid, ssid, password, cb) {
        const pw = String(password ?? "")
        if (pw === "" || /[\n\r]/.test(pw)) { if (cb) cb(false, "other", pw === "" ? "Enter your password" : "A password can't contain a line break", uuid, ""); return }
        runLogin("once", uuid, ssid, false, "802-1x.password:" + pw + "\n", [pw], cb)
    }

    // saved Wi-Fi profiles: { uuid: { ssid, mgmt, identity, flags } } (no secrets:
    // only these four keys are kept). Re-read when the set of Wi-Fi profiles changes.
    property var wifiLogins: ({})
    readonly property string wifiUuids: connections.filter(c => c.type === "802-11-wireless").map(c => c.uuid).join(" ")
    onWifiUuidsChanged: readWifiLogins()
    readonly property string wifiLoginsScript:
        'for u; do printf "@@%s\\n" "$u"; nmcli -t connection show "$u" 2>/dev/null'
        + ' | grep -E "^(802-11-wireless\\.ssid|802-11-wireless-security\\.key-mgmt|802-1x\\.identity|802-1x\\.password-flags):"; done; true'
    function readWifiLogins(cb) {
        const uuids = wifiUuids === "" ? [] : wifiUuids.split(" ")
        if (uuids.length === 0) { root.wifiLogins = ({}); if (cb) cb(); return }
        run(["sh", "-c", wifiLoginsScript, "sh"].concat(uuids), (code, out) => {
            root.wifiLogins = EapLogin.parseWifiLogins(out)
            if (cb) cb()
        })
    }
    // the profile NetworkManager would use for this SSID (most recently used)
    function loginFor(ssid) { return EapLogin.loginFor(ssid, root.wifiLogins, root.connections) }

    // networks in range for the join form's suggestions (no rescan: the radio's own scans)
    property var inRange: []
    function scanList(cb) {
        run(["nmcli", "-t", "-f", "SSID,SECURITY,SIGNAL", "device", "wifi", "list", "--rescan", "no"], (code, out) => {
            root.inRange = code === 0 ? EapLogin.parseWifiList(out) : []
            if (cb) cb(root.inRange)
        })
    }

    // a file the user picked (certificate): cb(readable)
    function fileReadable(path, cb) {
        const p = String(path ?? "").replace(/^file:\/\//, "")
        if (p === "") { cb(false); return }
        run(["test", "-r", p], code => cb(code === 0))
    }

    // the control center's "More options": what the join form should show
    // ({ ssid, security, identity }; never a password). WifiSection takes and clears it.
    property var joinRequest: null

    // VPN / WireGuard file (openvpn .ovpn, wireguard .conf, …)
    function importFile(kind, file, cb) {
        act(["nmcli", "connection", "import", "type", kind, "file", file], "Imported " + file.replace(/.*\//, ""), cb)
    }

    // ── Global DNS (NetworkManager's GlobalDnsConfiguration) ─────────────────
    // overrides the DNS of every connection; empty `servers` turns it off.
    // Asks for the password (polkit).
    function setGlobalDns(servers, searches) {
        let args = []
        if (servers.length === 0) args = ["a{sv}", "0"]
        else {
            args = ["a{sv}", String(searches.length > 0 ? 2 : 1)]
            if (searches.length > 0) args = args.concat(["searches", "as", String(searches.length)], searches)
            args = args.concat(["domains", "a{sv}", "1", "*", "a{sv}", "1", "servers", "as", String(servers.length)], servers)
        }
        act(["busctl", "set-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
             "org.freedesktop.NetworkManager", "GlobalDnsConfiguration"].concat(args),
            servers.length === 0 ? "Global DNS off, every network uses its own" : "Global DNS set to " + servers.join(", "))
    }

    // ── /etc/hosts ───────────────────────────────────────────────────────────
    // The shell's entries (Settings.network.hosts: [{ id, ip, names, enabled }])
    // live in a marked block of /etc/hosts; the rest of the file is left alone
    // and shown read-only. Writing asks for the password (pkexec → polkit
    // agent) and keeps the previous file as /etc/hosts.quickshell.bak.
    readonly property string hostsBegin: "# >>> quickshell hosts (managed by the Quickshell settings app, edit it there)"
    readonly property string hostsEnd: "# <<< quickshell hosts"
    property var hostsOther: []        // [{ ip, names }] outside the block
    property var hostsActive: []       // [{ ip, names }] in the block right now

    function readHosts() {
        run(["cat", "/etc/hosts"], (code, out) => {
            const other = [], active = []
            let inBlock = false
            for (const raw of out.split("\n")) {
                if (raw.startsWith("# >>> quickshell hosts")) { inBlock = true; continue }
                if (raw.startsWith(hostsEnd)) { inBlock = false; continue }
                const line = raw.replace(/#.*/, "").trim()
                if (line === "") continue
                const parts = line.split(/\s+/)
                const e = { ip: parts[0], names: parts.slice(1).join(" ") }
                ;(inBlock ? active : other).push(e)
            }
            root.hostsOther = other
            root.hostsActive = active
        })
    }

    readonly property string hostsScript:
        'f=/etc/hosts\n'
        + 'cp -f "$f" /etc/hosts.quickshell.bak || exit 1\n'
        + 'tmp=$(mktemp) || exit 1\n'
        + 'awk -v b="# >>> quickshell hosts" -v e="# <<< quickshell hosts" \'index($0, b) == 1 { skip = 1 } !skip { if ($0 == "") n++; else { while (n > 0) { print ""; n-- } print } } index($0, e) == 1 { skip = 0 }\' "$f" > "$tmp"\n'
        + 'printf "%s" "$1" >> "$tmp"\n'
        + 'cat "$tmp" > "$f"; rm -f "$tmp"\n'
        + 'command -v resolvectl >/dev/null && resolvectl flush-caches 2>/dev/null; exit 0'

    // writes the enabled entries (asks for the password)
    function applyHosts(entries) {
        const on = entries.filter(e => e.enabled !== false && e.ip && e.names)
        const block = on.length === 0 ? ""
            : "\n" + hostsBegin + "\n" + on.map(e => e.ip + "\t" + e.names.trim().split(/\s+/).join(" ")).join("\n") + "\n" + hostsEnd + "\n"
        act(["pkexec", "sh", "-c", hostsScript, "sh", block],
            on.length === 0 ? "Removed the shell's hosts entries" : "Hosts file updated (" + on.length + (on.length === 1 ? " entry)" : " entries)"),
            () => readHosts())
    }

    // ── DNS tools ────────────────────────────────────────────────────────────
    // cb(ok, text)
    function lookup(name, cb) {
        const t0 = Date.now()
        run(["resolvectl", "query", "--no-pager", name], (code, out, err) => {
            const lines = (code === 0 ? out : err).split("\n").filter(l => l.trim() !== "" && !/^--/.test(l))
            cb(code === 0, lines.join("\n") + (code === 0 ? "\n" + (Date.now() - t0) + " ms" : ""))
        })
    }
    function flushDns() { act(["resolvectl", "flush-caches"], "DNS cache flushed") }

    // ── Split DNS reads (Settings → a VPN profile → VPN tab) ─────────────────
    // All read-only. resolvectl missing / resolved down → dnsState.ok false.
    property var dnsState: null          // SplitDns.parseStatus(): { ok, global, links, error }; replaced only when it changed
    property int dnsReads: 0             // +1 per finished read (fresh or not)
    property string dnsMode: ""          // NetworkManager's runtime DNS mode ("systemd-resolved", "default", …)
    property bool aaaaRefused: false     // resolved.conf: RefuseRecordTypes=AAAA
    readonly property string needsScript: 'command -v "$1" >/dev/null 2>&1 || { echo "$1 is not installed" >&2; exit 127; }; exec "$@"'

    function setDnsState(st, cb) {
        if (JSON.stringify(st) !== JSON.stringify(root.dnsState)) root.dnsState = st
        root.dnsReads++
        if (cb) cb(root.dnsState)
    }
    function dnsStatus(cb) {
        run(["sh", "-c", needsScript, "sh", "resolvectl", "status", "--json=short"], (code, out, err) => {
            const st = code === 0 ? SplitDns.parseStatus(out) : null
            if (st && st.ok) { setDnsState(st, cb); return }
            if (code === 127) { setDnsState({ ok: false, error: "resolvectl isn't installed", links: [] }, cb); return }
            // older systemd without --json: the text form
            run(["resolvectl", "status", "--no-pager"], (c2, o2, e2) => {
                const t = c2 === 0 ? SplitDns.parseStatusText(o2) : null
                setDnsState(t && t.ok ? t : { ok: false, error: errorText(e2 || err, "systemd-resolved isn't running"), links: [] }, cb)
            })
        })
        run(["busctl", "get-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager/DnsManager",
             "org.freedesktop.NetworkManager.DnsManager", "Mode"], (code, out) => root.dnsMode = code === 0 ? (/"(.*)"/.exec(out)?.[1] ?? "") : "")
        run(["sh", "-c", "cat /etc/systemd/resolved.conf /etc/systemd/resolved.conf.d/*.conf /run/systemd/resolved.conf.d/*.conf 2>/dev/null; true"],
            (code, out) => root.aaaaRefused = SplitDns.refusesAaaa(out))
    }

    // which link (and that link's current server) answers `name`:
    // cb(SplitDns.parseQuery() + { servers: { link: its current server } })
    function testName(name, cb) {
        run(["sh", "-c", needsScript, "sh", "resolvectl", "query", "--no-pager", name], (code, out, err) => {
            const q = SplitDns.parseQuery(code, out, err, root.aaaaRefused)
            if (code === 127) q.error = "resolvectl isn't installed"
            dnsStatus(st => {
                const servers = {}
                for (const l of q.links) servers[l] = SplitDns.findLink(st, l)?.current ?? ""
                q.servers = servers
                cb(q)
            })
        })
    }

    // ── Helpers for the page ─────────────────────────────────────────────────
    readonly property var typeInfo: ({
        "802-3-ethernet": { label: "Ethernet", icon: "󰈀" }, "ethernet": { label: "Ethernet", icon: "󰈀" },
        "802-11-wireless": { label: "Wi-Fi", icon: "󰖩" }, "wifi": { label: "Wi-Fi", icon: "󰖩" },
        "bridge": { label: "Bridge", icon: "󰌘" }, "bond": { label: "Bond", icon: "󰌷" },
        "vlan": { label: "VLAN", icon: "󰛳" }, "wireguard": { label: "WireGuard", icon: "󰒃" },
        "vpn": { label: "VPN", icon: "󰒃" }, "tun": { label: "Tunnel", icon: "󰒃" },
        "loopback": { label: "Loopback", icon: "󰑖" }, "veth": { label: "Virtual Ethernet", icon: "󰡨" },
        "dummy": { label: "Dummy", icon: "󰡨" }, "gsm": { label: "Mobile", icon: "󰄜" },
        "bluetooth": { label: "Bluetooth", icon: "󰂯" }, "wifi-p2p": { label: "Wi-Fi P2P", icon: "󰖩" },
        "macvlan": { label: "MACVLAN", icon: "󰛳" }, "ip-tunnel": { label: "IP tunnel", icon: "󰒃" }
    })
    function typeLabel(t) { return typeInfo[t]?.label ?? t }
    function typeIcon(t) { return typeInfo[t]?.icon ?? "󰛳" }

    // virtual = software / sysfs-virtual devices (docker, bridges, veth, vmnet,
    // tunnels, lo) or a name matching the user's patterns
    function matchesPattern(name, patterns) {
        return patterns.some(p => p !== "" && new RegExp("^" + p.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$").test(name))
    }
}
