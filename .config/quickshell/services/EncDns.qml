pragma Singleton
import Quickshell
import QtQuick
import qs.services
import qs.services.lib

// Encrypted DNS per network (Settings → Network → DNS → "Encrypted DNS",
// modules/settings/network/EncryptedDnsSection.qml; spec 008). The reads, the
// root steps and the check; the logic is services/lib/EncryptedDns.js.
//
//   proxy        the local DNS-over-HTTPS proxy's state on this machine
//                (dnscrypt-proxy: package, units, port 53, its config)
//   profiles     the DNS keys of every saved Wi-Fi / Ethernet profile
//   links        what systemd-resolved uses per link (server with its TLS name)
//   install / configure / start   the proxy's one-time setup. Root steps: they
//                run only from a click in the settings app, through a terminal
//                (sudo pacman) or pkexec (the shell's polkit dialog), with the
//                command shown first. Fixed scripts, values as arguments.
//   probe        an uncached test lookup on a link (the "lookups are failing" warning)
//   check        "Check this network": the same name asked six ways, read-only
//
// A network is switched on / off by the page (NetworkPage.applyChanges: safe
// apply), with the keys from EncryptedDns.onChanges / offChanges. Nothing is
// stored in settings.json.
Singleton {
    id: root

    property var raw: null            // EncryptedDns.parseRead()
    property var proxy: null          // EncryptedDns.proxyState(); null until the first read
    property var profiles: ({})       // uuid → the profile's DNS keys
    property bool profilesRead: false
    property var links: null          // EncryptedDns.parseLinks(); null = not read / resolved not there
    property var tools: ({})          // { dig, curl, openssl, kitty, pkexec: bool }
    property string busy: ""          // the root step running: "setup" | "start" | ""
    property var fails: ({})          // uuid → failed test lookups in a row
    property int watchers: 0          // pages showing the section

    // the config file is only ever *read* from here; the root step has its own fixed path
    readonly property string tomlPath: Quickshell.env("QS_ENCDNS_TOML") || EncryptedDns.tomlPath

    // ── Reads ────────────────────────────────────────────────────────────────
    readonly property string readScript:
        't=$1\n'
        + 'v=$(pacman -Q dnscrypt-proxy 2>/dev/null); echo "@@PKG $?"; echo "$v"\n'
        + 'echo @@SVCENABLED; systemctl is-enabled dnscrypt-proxy.service 2>/dev/null\n'
        + 'echo @@SVCACTIVE; systemctl is-active dnscrypt-proxy.service 2>/dev/null\n'
        + 'echo @@SOCKENABLED; systemctl is-enabled dnscrypt-proxy.socket 2>/dev/null\n'
        + 'echo @@SOCKACTIVE; systemctl is-active dnscrypt-proxy.socket 2>/dev/null\n'
        + 'echo @@SSU; ss -H -lnup 2>/dev/null\n'
        + 'echo @@SST; ss -H -lntp 2>/dev/null\n'
        + 'if [ ! -e "$t" ]; then echo "@@TOML missing"; elif [ -r "$t" ]; then echo "@@TOML ok"; cat "$t"; else echo "@@TOML unreadable"; fi\n'
        + 'true'

    function refresh(cb) {
        Jobs.run(["sh", "-c", readScript, "sh", tomlPath], (code, out) => {
            const r = EncryptedDns.parseRead(out)
            const st = EncryptedDns.proxyState(r)
            root.raw = r
            if (JSON.stringify(st) !== JSON.stringify(root.proxy)) root.proxy = st
            if (cb) cb(st)
        })
        Jobs.which(["dig", "curl", "openssl", "kitty", "pkexec"], t => { if (JSON.stringify(t) !== JSON.stringify(root.tools)) root.tools = t })
    }

    // saved Wi-Fi and Ethernet profiles; re-read when the list changes and after
    // every NetworkManager refresh while the section shows
    readonly property var uuidList: Network.connections
        .filter(c => ["802-11-wireless", "802-3-ethernet", "wifi", "ethernet"].includes(c.type)).map(c => c.uuid)
    readonly property string profilesScript:
        'for u; do printf "@@%s\\n" "$u"; nmcli -t connection show "$u" 2>/dev/null'
        + ' | grep -E "^(ipv4\\.method|ipv4\\.dns|ipv4\\.ignore-auto-dns|ipv6\\.method|ipv6\\.dns|ipv6\\.ignore-auto-dns|connection\\.dns-over-tls):"; done; true'
    function readProfiles(cb) {
        const uuids = uuidList
        if (uuids.length === 0) { root.profiles = ({}); root.profilesRead = Network.loaded; if (cb) cb(); return }
        Jobs.run(["sh", "-c", profilesScript, "sh"].concat(uuids), (code, out) => {
            const p = EncryptedDns.parseProfiles(out)
            if (JSON.stringify(p) !== JSON.stringify(root.profiles)) root.profiles = p
            root.profilesRead = true
            if (cb) cb()
        })
    }
    Connections {
        target: Network
        enabled: root.watchers > 0
        function onConnectionsChanged() { root.readProfiles() }
    }

    function readLinks(cb) {
        Jobs.run(["resolvectl", "status", "--json=short"], (code, out) => {
            const l = code === 0 ? EncryptedDns.parseLinks(out) : null
            const next = l && l.ok ? l : null
            if (JSON.stringify(next) !== JSON.stringify(root.links)) root.links = next
            if (cb) cb()
        })
    }

    // ── Root steps (only from a click; a cancelled password changes nothing) ──
    function cancelled(code) { return code === 126 || code === 127 }
    function rootStep(step, argv, done, cb) {
        root.busy = step
        Jobs.run(argv, (code, out, err) => {
            root.busy = ""
            if (code === 0) Network.say(done)
            else if (cancelled(code)) Network.say("Cancelled, nothing changed")
            else Network.say(String(err ?? "").trim().split("\n").pop() || "Failed (exit " + code + ")", true)
            refresh(() => { if (cb) cb(code === 0) })
        })
    }

    readonly property string installScript: EncryptedDns.installCommand + '\necho; read -r -p "Done. Press Enter to close." _'
    function install() {
        const no = EncryptedDns.stepRefusal(root.proxy, "install")
        if (no !== "") { Network.say(no, true); return false }
        Quickshell.execDetached(["kitty", "--title", "Install dnscrypt-proxy", "bash", "-c", installScript, "bash"])
        return true
    }

    // $1 = the server_names value, $2 = the listen_addresses value ("" = leave it:
    // the socket unit listens, or the file already has 127.0.0.1:53). Changes only these two top-level keys; the first
    // backup is kept (a second run must not replace the original with a changed file).
    // A running proxy is restarted at the end, or the change would do nothing (the
    // step's box says so).
    readonly property string configScript:
        'f=/etc/dnscrypt-proxy/dnscrypt-proxy.toml\n'
        + '[ -f "$f" ] || { echo "No config file at $f" >&2; exit 3; }\n'
        + '[ -e "$f.quickshell.bak" ] || cp -p "$f" "$f.quickshell.bak" || exit 1\n'
        + 'tmp=$(mktemp "$f.XXXXXX") || exit 1\n'
        + 'awk -v sn="$1" -v la="$2" \'\n'
        + 'function emit() { if (!dsn) { print "server_names = " sn; dsn = 1 } if (la != "" && !dla) { print "listen_addresses = " la; dla = 1 } }\n'
        + 'skip { if ($0 ~ /\\]/) skip = 0; next }\n'
        + '!sect && /^[ \\t]*\\[/ { emit(); sect = 1 }\n'
        + '!sect && /^[ \\t]*server_names[ \\t]*=/ { if (!dsn) { print "server_names = " sn; dsn = 1 } if ($0 !~ /\\]/) skip = 1; next }\n'
        + '!sect && la != "" && /^[ \\t]*listen_addresses[ \\t]*=/ { if (!dla) { print "listen_addresses = " la; dla = 1 } if ($0 !~ /\\]/) skip = 1; next }\n'
        + '{ print }\n'
        + 'END { if (!sect) emit() }\n'
        + '\' "$f" > "$tmp" || { rm -f "$tmp"; exit 1; }\n'
        + 'cat "$tmp" > "$f" || { rm -f "$tmp"; exit 1; }\n'
        + 'rm -f "$tmp"\n'
        + 'systemctl try-restart dnscrypt-proxy.service 2>/dev/null; exit 0'

    function configureArgv(providerId) {
        const a = EncryptedDns.setupArgs(providerId, root.proxy?.socket === true || (root.proxy?.listen ?? []).includes(EncryptedDns.listenAddress))
        return a.ok ? ["pkexec", "sh", "-c", configScript, "sh", a.serverNames, a.listen] : null
    }
    // the same step as one line for a terminal
    function configureCommand(providerId) {
        const argv = configureArgv(providerId)
        return argv ? "sudo " + argv.slice(1).map(x => /^[A-Za-z0-9_.-]+$/.test(x) ? x : EncryptedDns.shellQuote(x)).join(" ") : ""
    }
    function configure(providerId, cb) {
        const no = EncryptedDns.stepRefusal(root.proxy, "setup")
        const argv = configureArgv(providerId)
        if (no !== "" || !argv) { Network.say(no !== "" ? no : "Unknown provider", true); if (cb) cb(false); return }
        rootStep("setup", argv, "Proxy set up for " + EncryptedDns.provider(providerId).label, cb)
    }
    function start(cb) {
        const no = EncryptedDns.stepRefusal(root.proxy, "start")
        const unit = root.proxy?.unit ?? ""
        if (no !== "" || !EncryptedDns.units.includes(unit)) { Network.say(no !== "" ? no : "Unknown unit", true); if (cb) cb(false); return }
        rootStep("start", ["pkexec", "systemctl", "enable", "--now", "--", unit], "Proxy started", cb)
    }

    // ── Test lookup (uncached, 2 s) on the connected network's link ──────────
    function probe(uuid, device, cb) {
        if (!uuid || !device) return
        Jobs.run(["timeout", "2", "resolvectl", "query", "--cache=no", "--legend=no", "-i", device, EncryptedDns.probeName], code => {
            const f = Object.assign({}, root.fails)
            f[uuid] = code === 0 ? 0 : (f[uuid] ?? 0) + 1
            root.fails = f
            if (cb) cb(code === 0)
        })
    }
    function clearFails(uuid) {
        if (!(uuid in root.fails)) return
        const f = Object.assign({}, root.fails)
        delete f[uuid]
        root.fails = f
    }

    // ── Check this network ───────────────────────────────────────────────────
    // checkState: { name, running, results: { step: { ok, answers, error, ms, … } }, verdict }
    property var checkState: null
    property int checkRun: 0
    readonly property string dohScript: 'curl --max-time 4 -s -H "accept: application/dns-message" -- "$1" | od -An -v -tx1'
    readonly property string tlsScript: 'timeout 5 openssl s_client -connect "$1" -servername "$2" -verify_hostname "$2" -brief </dev/null'

    // row: the network's row (EncryptedDns.listRows) or null; cb(checkState) when done
    function check(name, row, cb) {
        name = String(name ?? "").trim().replace(/\.$/, "")
        if (!EncryptedDns.hostOk(name) || EncryptedDns.ipv4Ok(name) || name.startsWith("-")) {
            root.checkState = { name: name, running: false, results: {}, verdict: { id: "bad", tone: "error", title: "Not a host name", text: "Type a name like example.com." } }
            if (cb) cb(root.checkState)
            return
        }
        const run = ++root.checkRun
        const p = EncryptedDns.provider(row?.st?.provider ?? "") ?? EncryptedDns.providers.cloudflare
        const results = {}
        let left = 0
        const set = (id, r) => {
            if (run !== root.checkRun) return
            results[id] = r
            const done = left === 0
            root.checkState = { name: name, running: !done, results: Object.assign({}, results), provider: p.id,
                                verdict: done ? EncryptedDns.verdict(results) : null }
            if (done && cb) cb(root.checkState)
        }
        const go = (id, argv, parse) => {
            left++
            const t0 = Date.now()
            Jobs.run(argv, (code, out, err) => { left--; set(id, Object.assign(parse(code, out, err), { ms: Date.now() - t0 })) })
        }
        const skip = (id, tool) => { results[id] = { ok: false, answers: [], error: tool + " isn't installed (" + Jobs.installHint(tool) + ")", skipped: true } }
        const notRun = (id, why) => { results[id] = { ok: false, answers: [], error: why, notRun: true } }
        const has = t => root.tools[t] !== false
        const dig = server => ["timeout", "4", "dig", "+short", "+time=2", "+tries=1", "@" + server, name, "A"]
        const own = row && row.active && !row.st.on ? EncryptedDns.bareAddress(root.links?.links?.[row.device]?.servers?.[0] ?? "") : ""

        root.checkState = { name: name, running: true, results: {}, provider: p.id, verdict: null }
        if (!has("dig")) { skip("own", "dig"); skip("outside", "dig"); skip("proxy", "dig") }
        else {
            if (own === "") notRun("own", !row || !row.active ? "Not connected" : row.st.on ? "Encrypted DNS is on, the network's own server isn't in use" : "This network has no DNS server")
            if (!EncryptedDns.proxyRuns(root.proxy)) notRun("proxy", "The proxy isn't running")
        }
        if (!has("curl")) skip("doh", "curl")
        if (!has("openssl")) skip("dot", "openssl")

        go("normal", ["timeout", "4", "resolvectl", "query", "--cache=no", "--legend=no", name], EncryptedDns.parseResolve)
        if (has("dig")) {
            if (own !== "") go("own", dig(own), EncryptedDns.parseDig)
            go("outside", dig(p.v4[0]), EncryptedDns.parseDig)
            if (EncryptedDns.proxyRuns(root.proxy)) go("proxy", dig("127.0.0.1"), EncryptedDns.parseDig)
        }
        if (has("curl")) go("doh", ["sh", "-c", dohScript, "sh", p.doh + "?dns=" + EncryptedDns.dohQuery(name)], EncryptedDns.parseDoh)
        if (has("openssl")) go("dot", ["sh", "-c", tlsScript, "sh", p.v4[0] + ":853", p.tlsName], EncryptedDns.parseTls)
    }
}
