.pragma library

// Encrypted DNS per network (Settings → Network → DNS → "Encrypted DNS",
// modules/settings/network/EncryptedDnsSection.qml; spec 008). Pure: text and
// plain objects in, plain objects out. The reads and the root steps are in
// services/EncDns.qml.
//
// Two methods, chosen per saved network (a NetworkManager profile):
//   proxy  a local DNS-over-HTTPS proxy (dnscrypt-proxy on 127.0.0.1:53); the
//          profile's DNS is 127.0.0.1
//   dot    systemd-resolved's DNS over TLS; the profile's DNS are the
//          provider's servers with their TLS name ("1.1.1.1#cloudflare-dns.com")
// Nothing is kept in settings.json: a network's state is read from its profile.

// ── Providers (the allowlist: an id that isn't a key here is refused) ────────
var providers = {
    cloudflare: { id: "cloudflare", label: "Cloudflare", v4: ["1.1.1.1", "1.0.0.1"], tlsName: "cloudflare-dns.com",
                  doh: "https://1.1.1.1/dns-query", proxyName: "cloudflare" },
    quad9: { id: "quad9", label: "Quad9", v4: ["9.9.9.9", "149.112.112.112"], tlsName: "dns.quad9.net",
             doh: "https://9.9.9.9/dns-query", proxyName: "quad9-doh-ip4-port443-filter-pri" }
}
var providerIds = ["cloudflare", "quad9"]
function provider(id) { return providerIds.includes(id) ? providers[id] : null }
function providerOptions() { return providerIds.map(id => ({ label: providers[id].label, value: id })) }

var tomlPath = "/etc/dnscrypt-proxy/dnscrypt-proxy.toml"
var listenAddress = "127.0.0.1:53"
var units = ["dnscrypt-proxy.service", "dnscrypt-proxy.socket"]
var probeName = "example.com"

// ── Small helpers ────────────────────────────────────────────────────────────
function splitList(v) {
    return String(v ?? "").split(/[,\s]+/).map(x => x.trim()).filter(x => x !== "" && x !== "--")
}
function yes(v) { return v === "yes" || v === "true" }

function ipv4Ok(s) {
    const p = String(s).split(".")
    return p.length === 4 && p.every(o => /^\d{1,3}$/.test(o) && Number(o) <= 255)
}
function ipv6Ok(s) {
    s = String(s)
    if (!/^[0-9a-fA-F:.]+$/.test(s) || !s.includes(":")) return false
    if (s.split("::").length > 2 || s.includes(":::")) return false
    const g = s.split(":").filter(x => x !== "")
    if (g.some(x => !x.includes(".") && x.length > 4)) return false
    return s.includes("::") ? g.length < 8 : (g.length === 8 || s.includes("."))
}
function hostOk(s) {
    s = String(s)
    if (s === "" || s.length > 253) return false
    return s.replace(/\.$/, "").split(".").every(l => /^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$/.test(l))
}

// A DNS server as a profile takes it: an address, or "address#tls-name" (the
// name systemd-resolved checks the server's certificate against for DNS over
// TLS). family: "4", "6" or "" (either). "" = fine, else what's wrong.
function dnsServerOk(s, family) {
    s = String(s ?? "")
    const i = s.indexOf("#")
    const addr = i < 0 ? s : s.slice(0, i)
    const v6 = addr.includes(":")
    if (family === "4" && !ipv4Ok(addr)) return "not an IPv4 address"
    if (family === "6" && !ipv6Ok(addr)) return "not an IPv6 address"
    if (!(v6 ? ipv6Ok(addr) : ipv4Ok(addr))) return v6 ? "not an IPv6 address" : "not an IPv4 address"
    if (i >= 0 && !hostOk(s.slice(i + 1))) return "the name after # isn't a host name"
    return ""
}
function dnsServer4(s) { return dnsServerOk(s, "4") }
function dnsServer6(s) { return dnsServerOk(s, "6") }
function bareAddress(s) { return String(s ?? "").replace(/#.*/, "") }

// ── dnscrypt-proxy.toml ──────────────────────────────────────────────────────
// Only the two top-level keys the app cares about, before the first [section];
// commented lines don't count. → { serverNames: [..] | null, listen: [..] | null }
function parseToml(text) {
    const out = { serverNames: null, listen: null }
    let key = "", buf = ""
    const strip = l => {
        // drop a trailing comment that isn't inside quotes
        let q = "", r = ""
        for (const c of l) {
            if (q !== "") { if (c === q) q = ""; r += c; continue }
            if (c === "'" || c === '"') { q = c; r += c; continue }
            if (c === "#") break
            r += c
        }
        return r
    }
    const done = () => {
        const list = []
        const re = /'([^']*)'|"([^"]*)"/g
        let m
        while ((m = re.exec(buf)) !== null) list.push(m[1] !== undefined ? m[1] : m[2])
        if (key === "server_names") out.serverNames = list; else out.listen = list
        key = ""; buf = ""
    }
    for (const raw of String(text ?? "").split("\n")) {
        const line = strip(raw)
        if (key !== "") { buf += " " + line; if (line.includes("]")) done(); continue }
        if (/^\s*\[/.test(line)) break
        const m = /^\s*(server_names|listen_addresses)\s*=\s*(.*)$/.exec(line)
        if (!m) continue
        key = m[1]; buf = m[2]
        if (buf.includes("]") || !buf.includes("[")) done()
    }
    return out
}
// ['a', 'b'] as the toml wants it; names are checked first (letters, digits, . : - _ [ ])
function tomlList(list) { return "[" + list.map(x => "'" + x + "'").join(", ") + "]" }

// what "Set up" writes for a provider: { ok, serverNames, listen } (toml values)
function setupArgs(providerId, socket) {
    const p = provider(providerId)
    if (!p) return { ok: false, error: "Unknown provider", serverNames: "", listen: "" }
    return { ok: true, error: "", serverNames: tomlList([p.proxyName]), listen: socket ? "" : tomlList([listenAddress]) }
}

// ── ss ───────────────────────────────────────────────────────────────────────
// `ss -H -lnup` / `ss -H -lntp` → [{ proto, addr, port, program, pid }]
// (program is "" for sockets of other users: ss names them only for root)
function parseSs(text, proto) {
    const out = []
    for (const line of String(text ?? "").split("\n")) {
        const f = line.trim().split(/\s+/)
        if (f.length < 5) continue
        const local = f[3]
        const i = local.lastIndexOf(":")
        if (i < 0) continue
        const m = /users:\(\("([^"]*)",pid=(\d+)/.exec(line)
        out.push({ proto: proto, addr: local.slice(0, i).replace(/%.*$/, "").replace(/^\[(.*)\]$/, "$1"), port: local.slice(i + 1),
                   program: m ? m[1] : "", pid: m ? Number(m[2]) : 0 })
    }
    return out
}
// a listener that takes DNS queries sent to 127.0.0.1:53
// (resolved's stub on 127.0.0.53 / 127.0.0.54 doesn't)
function takes53(l) { return l.port === "53" && ["127.0.0.1", "0.0.0.0", "*", "::", "::ffff:127.0.0.1"].includes(l.addr) }

// ── What EncDns.refresh() read ───────────────────────────────────────────────
// The read script prints marked blocks; → the input of proxyState()
function parseRead(text) {
    const sec = {}
    let cur = null
    for (const line of String(text ?? "").split("\n")) {
        const m = cur === "TOML" ? null : /^@@([A-Z]+)(?: (.*))?$/.exec(line)
        if (m) { cur = m[1]; sec[cur] = { arg: m[2] ?? "", lines: [] }; continue }
        if (cur) sec[cur].lines.push(line)
    }
    const word = k => (sec[k]?.lines ?? []).map(l => l.trim()).filter(l => l !== "")[0] ?? ""
    const tomlState = sec.TOML?.arg ?? "missing"
    return {
        installed: (sec.PKG?.arg ?? "1") === "0",
        version: word("PKG").replace(/^dnscrypt-proxy\s+/, ""),
        service: { enabled: word("SVCENABLED"), active: word("SVCACTIVE") === "active" },
        socket: { enabled: word("SOCKENABLED"), active: word("SOCKACTIVE") === "active" },
        listeners: parseSs((sec.SSU?.lines ?? []).join("\n"), "udp").concat(parseSs((sec.SST?.lines ?? []).join("\n"), "tcp")),
        tomlReadable: tomlState === "ok",
        tomlMissing: tomlState === "missing",
        tomlText: tomlState === "ok" ? sec.TOML.lines.join("\n") : "",
        toml: tomlState === "ok" ? parseToml(sec.TOML.lines.join("\n")) : null
    }
}

// ── The proxy's state on this machine ────────────────────────────────────────
// → { kind, own, socket, unit, provider, serverNames, listen, taker, detail }
//   kind: "missing"       not installed
//         "portTaken"     another program listens on 127.0.0.1:53
//         "unconfigured"  installed, the config isn't what the proxy method needs
//         "stopped"       set up, not running
//         "deaf"          running, but nothing listens on 127.0.0.1:53
//         "running"       running on 127.0.0.1:53
//   own: set up with servers the app didn't write (a hand-made config)
function proxyState(r) {
    const st = { kind: "missing", own: false, socket: false, unit: units[0], provider: "", serverNames: [], listen: [], taker: "", detail: "" }
    if (!r || !r.installed) {
        const t = r ? (r.listeners ?? []).filter(takes53) : []
        if (t.length > 0) st.taker = t.find(l => l.program !== "")?.program ?? ""
        return st
    }
    const sockOn = r.socket.active || ["enabled", "enabled-runtime"].includes(r.socket.enabled)
    st.socket = sockOn
    st.unit = sockOn ? units[1] : units[0]
    const up = r.service.active || r.socket.active
    const on53 = (r.listeners ?? []).filter(takes53)
    // without root ss can't name the proxy's own socket: an unnamed one counts as its while it runs
    const foreign = on53.filter(l => l.program !== "" ? !["dnscrypt-proxy", "systemd"].includes(l.program) : !up)
    const toml = r.toml
    st.serverNames = toml?.serverNames ?? []
    st.listen = toml?.listen ?? []
    const listenOk = sockOn || st.listen.some(a => ["127.0.0.1:53", "0.0.0.0:53", "[::]:53"].includes(a))
    const configured = toml !== null && st.serverNames.length > 0 && listenOk
    for (const id of providerIds) if (st.serverNames.length === 1 && st.serverNames[0] === providers[id].proxyName) st.provider = id
    st.own = configured && st.provider === ""
    if (foreign.length > 0) {
        st.kind = "portTaken"
        st.taker = foreign.find(l => l.program !== "")?.program ?? ""
        return st
    }
    if (toml === null) {
        // config not readable: go by the unit and the socket
        st.detail = r.tomlMissing ? "The config file is missing" : "The config file can't be read"
        st.kind = up && on53.length > 0 ? "running" : "unconfigured"
        return st
    }
    if (!configured) {
        st.kind = "unconfigured"
        st.detail = st.serverNames.length === 0 ? "No server chosen yet" : "It doesn't listen on " + listenAddress
        return st
    }
    st.kind = !up ? "stopped" : on53.length > 0 ? "running" : "deaf"
    return st
}
function proxyRuns(st) { return !!st && st.kind === "running" }
function proxyLabel(st) {
    switch (st?.kind) {
    case "missing": return "Not installed"
    case "portTaken": return "Port 53 is taken"
    case "unconfigured": return "Installed, not set up"
    case "stopped": return st.own ? "Set up (your own config), not running" : "Set up, not running"
    case "deaf": return "Running, but not on " + listenAddress
    case "running": return st.own ? "Running (your own config)" : "Running on " + listenAddress
    }
    return "Checking…"
}
function proxyDesc(st) {
    switch (st?.kind) {
    case "missing":
        return st.taker !== "" ? "dnscrypt-proxy isn't installed, and " + st.taker + " already listens on " + listenAddress + "."
                               : "The proxy (dnscrypt-proxy) sends lookups over HTTPS. It's set up once per computer."
    case "portTaken":
        return (st.taker !== "" ? st.taker : "Another program") + " listens on " + listenAddress + ", so the proxy can't. Stop it first; nothing is changed here."
    case "unconfigured": return st.detail + ": set it up once."
    case "stopped": return "Uses " + serverText(st) + ". Start it to use it."
    case "deaf": return "The service runs, but nothing answers on " + listenAddress + ". Its config may listen somewhere else."
    case "running": return "Lookups sent to it go out over HTTPS to " + serverText(st) + "."
    }
    return ""
}
function serverText(st) {
    if (st.provider !== "") return providers[st.provider].label
    return st.serverNames.length > 0 ? st.serverNames.join(", ") : "its own server list"
}
// the one next step for a state: "install" | "setup" | "start" | ""
function nextStep(st) {
    return st?.kind === "missing" && st.taker === "" ? "install" : st?.kind === "unconfigured" ? "setup" : st?.kind === "stopped" ? "start" : ""
}
// may a root step run? "" = yes, else why not (checked before any pkexec)
function stepRefusal(st, step) {
    if (!st) return "The proxy's state isn't known yet"
    if (st.kind === "portTaken" || (st.kind === "missing" && st.taker !== ""))
        return (st.taker !== "" ? st.taker : "Another program") + " already listens on " + listenAddress
    if (step !== "install" && st.kind === "missing") return "dnscrypt-proxy isn't installed"
    return ""
}

// ── Profiles ─────────────────────────────────────────────────────────────────
var profileKeys = ["ipv4.method", "ipv4.dns", "ipv4.ignore-auto-dns", "ipv6.method", "ipv6.dns", "ipv6.ignore-auto-dns", "connection.dns-over-tls"]
// the batched read: "@@<uuid>" then nmcli's terse "key:value" lines → { uuid: { key: value } }
function parseProfiles(text) {
    const out = {}
    let cur = null
    for (const line of String(text ?? "").split("\n")) {
        if (line.startsWith("@@")) { cur = out[line.slice(2).trim()] = {}; continue }
        const i = line.indexOf(":")
        if (!cur || i <= 0) continue
        const k = line.slice(0, i)
        if (profileKeys.includes(k)) cur[k] = line.slice(i + 1).replace(/\\(.)/g, "$1")
    }
    return out
}
// connection.dns-over-tls in every form nmcli prints → -1 | 0 | 1 | 2
function tlsLevel(v) {
    const s = String(v ?? "").trim().toLowerCase()
    const m = /^(-?\d+)/.exec(s)
    if (m) { const n = Number(m[1]); return n >= -1 && n <= 2 ? n : -1 }
    return s === "yes" ? 2 : s === "opportunistic" ? 1 : s === "no" ? 0 : -1
}
function providerOf(servers) {
    const bare = servers.map(bareAddress)
    for (const id of providerIds) {
        const p = providers[id]
        if (servers.some(s => s.endsWith("#" + p.tlsName)) || (bare.length > 0 && bare.every(a => p.v4.includes(a)))) return id
    }
    return ""
}
// a profile's keys → { mode, on, provider, servers, level }
//   mode: "auto"  the network's own DNS            "proxy"  127.0.0.1, network DNS ignored
//         "dot"   DNS over TLS, strict              "dotOpportunistic"  falls back to plain
//         "own"   hand-set servers, not encrypted
function modeOf(k) {
    k = k ?? {}
    const level = tlsLevel(k["connection.dns-over-tls"])
    const servers = splitList(k["ipv4.dns"]).concat(splitList(k["ipv6.dns"]))
    const st = { mode: "auto", on: false, provider: "", servers: servers, level: level }
    const local = servers.length > 0 && servers.every(s => ["127.0.0.1", "::1"].includes(bareAddress(s)))
    if (local && yes(k["ipv4.ignore-auto-dns"]) && level !== 2) st.mode = "proxy"
    else if (level >= 1 && servers.length > 0 && (servers.some(s => s.includes("#")) || providerOf(servers) !== "")) {
        st.mode = level === 2 ? "dot" : "dotOpportunistic"
        st.provider = providerOf(servers)
    }
    else if (servers.length > 0) st.mode = "own"
    st.on = st.mode === "proxy" || st.mode === "dot" || st.mode === "dotOpportunistic"
    return st
}
function v6Used(k) { return k["ipv6.method"] !== undefined && !["disabled", "ignore", ""].includes(k["ipv6.method"]) }

// what to write to turn a method on; `k` = the profile's keys (IPv6 keys are
// only written when the profile uses IPv6). null for an unknown method / provider.
function onChanges(method, providerId, k) {
    const v6 = !k || v6Used(k)
    const ch = {}
    if (method === "proxy") ch["ipv4.dns"] = "127.0.0.1"
    else if (method === "dot") {
        const p = provider(providerId)
        if (!p) return null
        ch["ipv4.dns"] = p.v4.map(a => a + "#" + p.tlsName).join(",")
    }
    else return null
    ch["ipv4.ignore-auto-dns"] = "yes"
    if (v6) { ch["ipv6.dns"] = ""; ch["ipv6.ignore-auto-dns"] = "yes" }
    ch["connection.dns-over-tls"] = method === "proxy" ? "no" : "yes"
    return ch
}
// back to the network's automatic DNS
function offChanges(k) {
    const v6 = !k || v6Used(k)
    const ch = { "ipv4.dns": "", "ipv4.ignore-auto-dns": "no" }
    if (v6) { ch["ipv6.dns"] = ""; ch["ipv6.ignore-auto-dns"] = "no" }
    ch["connection.dns-over-tls"] = "-1"
    return ch
}
// the current values of the keys in `changes` (safe apply's way back)
function oldOf(k, changes) {
    const old = {}
    for (const key of Object.keys(changes)) {
        if (key === "connection.dns-over-tls") old[key] = String(tlsLevel(k[key]))
        else if (/ignore-auto-dns$/.test(key)) old[key] = yes(k[key]) ? "yes" : "no"
        else old[key] = splitList(k[key]).join(",")
    }
    return old
}

// the networks the section lists: saved Wi-Fi and Ethernet profiles, the
// connected ones first → [{ uuid, name, type, wifi, active, device, keys, st }]
function listRows(connections, profiles) {
    const rows = []
    for (const c of connections ?? []) {
        const wifi = c.type === "802-11-wireless" || c.type === "wifi"
        if (!wifi && c.type !== "802-3-ethernet" && c.type !== "ethernet") continue
        const keys = (profiles ?? {})[c.uuid]
        if (!keys) continue
        rows.push({ uuid: c.uuid, name: c.name, type: c.type, wifi: wifi, active: !!c.active, device: c.active ? (c.device ?? "") : "",
                    keys: keys, st: modeOf(keys) })
    }
    rows.sort((a, b) => (b.active ? 1 : 0) - (a.active ? 1 : 0) || a.name.localeCompare(b.name))
    return rows
}
function rowDesc(st) {
    switch (st.mode) {
    case "proxy": return "Encrypted through the proxy"
    case "dot": return "Encrypted (DNS over TLS" + (st.provider !== "" ? ", " + providers[st.provider].label : "") + ")"
    case "dotOpportunistic": return "DNS over TLS, but it falls back to unencrypted"
    case "own": return "Own DNS servers: " + st.servers.join(", ")
    }
    return "Uses the network's DNS"
}
// the line shown before a switch replaces hand-set servers ("" = nothing to confirm)
function confirmText(st) {
    return st.mode === "own" ? "Replaces " + st.servers.join(", ") + ". Turning it off later goes back to the network's automatic DNS, not to these." : ""
}

// ── resolved's view of a link (resolvectl status --json=short) ───────────────
// → { ok, links: { ifname: { current, name, servers: ["1.1.1.1#name"], tls } }, resolvConfMode }
function parseLinks(text) {
    let d
    try { d = JSON.parse(String(text ?? "").trim()) } catch (e) { return { ok: false, links: {}, resolvConfMode: "" } }
    if (!Array.isArray(d)) d = [d]
    const links = {}
    let mode = ""
    const show = s => s ? (s.addressString ?? "") + (s.name ? "#" + s.name : "") : ""
    for (const e of d) {
        if (e.ifname === undefined) { mode = e.resolvConfMode ?? ""; continue }
        links[e.ifname] = { current: show(e.currentServer), servers: (e.servers ?? []).map(show).filter(x => x !== ""), tls: e.dnsOverTLS ?? "no" }
    }
    return { ok: true, links: links, resolvConfMode: mode }
}
function tlsText(tls) { return tls === "yes" ? "on (strict)" : tls === "opportunistic" ? "opportunistic" : "off" }

// ── Warnings ─────────────────────────────────────────────────────────────────
// ctx: { rows, proxy, globalDnsOn, dnsMode, connectivity, resolvConfMode, fails: { uuid: n } }
// → [{ id, tone, title, text, action, actionText, uuid }], problems of the connected network first
function warnings(ctx) {
    const out = []
    const rows = ctx.rows ?? []
    const anyOn = rows.some(r => r.st.on)
    if (anyOn && ctx.globalDnsOn)
        out.push({ id: "global", tone: "warn", title: "", text: "Global DNS is on (below): it overrides every network, so encrypted DNS has no effect until it's off.", action: "", actionText: "", uuid: "" })
    if (ctx.dnsMode && ctx.dnsMode !== "systemd-resolved") {
        if (rows.some(r => r.st.mode === "dot" || r.st.mode === "dotOpportunistic"))
            out.push({ id: "mode", tone: "warn", title: "", text: "DNS over TLS needs systemd-resolved; NetworkManager uses \"" + ctx.dnsMode + "\". The built-in method won't work.", action: "", actionText: "", uuid: "" })
        else if (rows.some(r => r.st.mode === "proxy"))
            out.push({ id: "mode", tone: "info", title: "", text: "NetworkManager uses \"" + ctx.dnsMode + "\" for DNS: the proxy only works if that puts the network's DNS server into /etc/resolv.conf.", action: "", actionText: "", uuid: "" })
    }
    const proxyUp = proxyRuns(ctx.proxy)
    const canStart = nextStep(ctx.proxy) === "start"
    for (const r of rows) {
        if (r.st.mode === "proxy" && !proxyUp && ctx.proxy)
            out.push({ id: "down:" + r.uuid, tone: r.active ? "error" : "warn", title: r.active ? r.name + " has no DNS right now" : "",
                       text: r.name + " has no DNS while the proxy is off. Nothing falls back to unencrypted DNS.",
                       action: canStart ? "start" : "off", actionText: canStart ? "Start proxy" : "Turn off for this network", uuid: r.uuid,
                       action2: canStart ? "off" : "", action2Text: canStart ? "Turn off for this network" : "" })
        if (r.st.mode === "dotOpportunistic")
            out.push({ id: "opp:" + r.uuid, tone: "warn", title: "", text: r.name + ": opportunistic DNS over TLS falls back to unencrypted DNS without telling you. On a network that blocks DNS it doesn't help.",
                       action: "strict", actionText: "Make it strict", uuid: r.uuid })
        if (r.active && r.st.on && ctx.connectivity === "portal")
            out.push({ id: "portal:" + r.uuid, tone: "warn", title: "Sign in to " + r.name + " first", text: "The sign-in page may need the network's own DNS.",
                       action: "off", actionText: "Turn off until signed in", uuid: r.uuid })
        const fails = (ctx.fails ?? {})[r.uuid] ?? 0
        if (r.active && r.st.on && fails >= 2 && !(r.st.mode === "proxy" && !proxyUp))
            out.push({ id: "fail:" + r.uuid, tone: "error", title: "Lookups on " + r.name + " are failing",
                       text: (r.st.mode === "proxy" ? "The proxy runs, but the last test lookups got no answer: this network may block it."
                                                    : "The last test lookups got no answer: this network may block DNS over TLS (port 853).")
                             + " Nothing falls back to unencrypted DNS.",
                       action: "off", actionText: "Turn off for this network", uuid: r.uuid })
    }
    if (anyOn && ctx.resolvConfMode && ctx.resolvConfMode !== "stub")
        out.push({ id: "stub", tone: "info", title: "", text: "dig and nslookup without @server read /etc/resolv.conf and don't show what apps use. Use Lookup below.", action: "", actionText: "", uuid: "" })
    const rank = w => (w.tone === "error" ? 0 : w.tone === "warn" ? 1 : 2)
    return out.map((w, i) => ({ w: w, i: i })).sort((a, b) => rank(a.w) - rank(b.w) || a.i - b.i).map(x => x.w)
}

// ── "Check this network" ─────────────────────────────────────────────────────
function addresses(text) {
    return String(text ?? "").split(/[\s,]+/).filter(x => ipv4Ok(x) || (x.includes(":") && ipv6Ok(x)))
}
// `resolvectl query` → { ok, answers, error }
function parseResolve(code, out, err) {
    if (code === 124) return { ok: false, answers: [], error: "no answer in time" }
    if (code === 127) return { ok: false, answers: [], error: "resolvectl isn't installed", skipped: true }
    if (code !== 0) return { ok: false, answers: [], error: String(err ?? "").trim().split("\n").pop().replace(/^[^:]*: resolve call failed: /, "") || "failed" }
    const a = addresses(String(out).replace(/--.*$/gm, " ").replace(/^[^:\n]*:/gm, " "))
    return { ok: a.length > 0, answers: a, error: a.length > 0 ? "" : "no address" }
}
// `dig +short` → { ok, answers, error }
function parseDig(code, out) {
    if (code === 127) return { ok: false, answers: [], error: "dig isn't installed", skipped: true }
    const text = String(out ?? "")
    if (code === 124 || /timed out|no servers could be reached/.test(text)) return { ok: false, answers: [], error: "no answer (timed out)" }
    if (/connection refused/.test(text)) return { ok: false, answers: [], error: "refused" }
    if (code !== 0) return { ok: false, answers: [], error: "failed" }
    const a = addresses(text.split("\n").filter(l => !l.startsWith(";")).join("\n"))
    return { ok: a.length > 0, answers: a, error: a.length > 0 ? "" : "the name isn't known there" }
}
// a DNS query for `name` (type A) as the "dns=" value of a DNS-over-HTTPS GET (base64url)
function dohQuery(name) {
    const b = [0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
    for (const label of String(name).replace(/\.$/, "").split(".")) {
        b.push(label.length)
        for (let i = 0; i < label.length; i++) b.push(label.charCodeAt(i) & 0x7f)
    }
    b.push(0, 0, 1, 0, 1)
    const abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    let s = ""
    for (let i = 0; i < b.length; i += 3) {
        const n = (b[i] << 16) | ((b[i + 1] ?? 0) << 8) | (b[i + 2] ?? 0)
        s += abc[(n >> 18) & 63] + abc[(n >> 12) & 63] + (i + 1 < b.length ? abc[(n >> 6) & 63] : "") + (i + 2 < b.length ? abc[n & 63] : "")
    }
    return s
}
// the answer as `od -An -v -tx1` prints it (hex bytes) → { ok, answers, error }
function parseDoh(code, hex) {
    if (code === 127) return { ok: false, answers: [], error: "curl isn't installed", skipped: true }
    const b = String(hex ?? "").trim().split(/\s+/).filter(x => /^[0-9a-fA-F]{2}$/.test(x)).map(x => parseInt(x, 16))
    if (b.length < 12) return { ok: false, answers: [], error: "no answer over HTTPS" }
    const rcode = b[3] & 15, qd = (b[4] << 8) | b[5], an = (b[6] << 8) | b[7]
    if ((b[2] & 0x80) === 0) return { ok: false, answers: [], error: "not a DNS answer" }
    let p = 12
    const skipName = () => {
        while (p < b.length) {
            const l = b[p]
            if (l === 0) { p++; return }
            if ((l & 0xc0) === 0xc0) { p += 2; return }
            p += l + 1
        }
    }
    for (let i = 0; i < qd; i++) { skipName(); p += 4 }
    const a = []
    for (let i = 0; i < an && p < b.length; i++) {
        skipName()
        if (p + 10 > b.length) break
        const type = (b[p] << 8) | b[p + 1], len = (b[p + 8] << 8) | b[p + 9]
        p += 10
        if (type === 1 && len === 4 && p + 4 <= b.length) a.push(b.slice(p, p + 4).join("."))
        p += len
    }
    if (rcode === 3) return { ok: false, answers: [], error: "the name doesn't exist", reached: true }
    if (rcode !== 0) return { ok: false, answers: [], error: "the server refused (code " + rcode + ")", reached: true }
    return { ok: a.length > 0, answers: a, error: a.length > 0 ? "" : "no address for the name", reached: true }
}
// `openssl s_client -brief` to port 853 → { ok, error }
function parseTls(code, out, err) {
    if (code === 127) return { ok: false, answers: [], error: "openssl isn't installed", skipped: true }
    const text = String(out ?? "") + "\n" + String(err ?? "")
    if (!/CONNECTION ESTABLISHED|CONNECTED\(/.test(text)) return { ok: false, answers: [], error: code === 124 ? "port 853 doesn't answer" : "port 853 isn't reachable" }
    if (!/Verification: OK|Verify return code: 0 /.test(text)) return { ok: false, answers: [], error: "port 853 answers, but not with the provider's certificate" }
    return { ok: true, answers: [], error: "" }
}

// the steps of a check, in the order shown
var checkSteps = [
    { id: "normal", label: "The way apps look it up" },
    { id: "own", label: "Unencrypted, this network's server" },
    { id: "outside", label: "Unencrypted, outside server" },
    { id: "proxy", label: "Through the proxy" },
    { id: "doh", label: "DNS over HTTPS" },
    { id: "dot", label: "DNS over TLS (port 853)" }
]
function stepText(r) {
    if (!r) return "…"
    if (r.skipped) return "Skipped: " + r.error
    if (r.notRun) return r.error
    if (!r.ok) return "Failed: " + r.error
    return r.answers.length > 0 ? r.answers.join(", ") : "Reachable"
}
function overlap(a, b) { return a.some(x => b.includes(x)) }
// r: { normal, own, outside, proxy, doh, dot } each { ok, answers, error, skipped, notRun }
// → { id, tone, title, text }
function verdict(r) {
    const ran = x => x && !x.skipped && !x.notRun
    const ok = x => ran(x) && x.ok
    const encRan = ran(r.doh) || ran(r.proxy), plainRan = ran(r.own) || ran(r.outside)
    if (!encRan && !plainRan && !ran(r.normal))
        return { id: "none", tone: "info", title: "Nothing could be tested", text: "The tools for the check aren't installed." }
    const enc = ok(r.doh) || ok(r.proxy)
    const encAnswers = (ok(r.doh) ? r.doh.answers : []).concat(ok(r.proxy) ? r.proxy.answers : [])
    const tlsNote = ran(r.dot) ? (r.dot.ok ? "" : " Port 853 is blocked here, so only the proxy (HTTPS) gets through, not the built-in method.") : ""
    if (!enc && !ok(r.outside) && !ok(r.own) && !ok(r.normal) && !ok(r.dot))
        return { id: "offline", tone: "error", title: "Nothing gets through",
                 text: "No lookup worked, encrypted or not. This network may be offline, or it wants a sign-in first." }
    if (enc && ran(r.outside) && !r.outside.ok)
        return ran(r.dot) && !r.dot.ok
            ? { id: "blocked853", tone: "warn", title: "HTTPS works, port 853 doesn't",
                text: "Unencrypted DNS to an outside server is blocked here, and so is DNS over TLS. Use the proxy (HTTPS) for this network." }
            : { id: "blocked", tone: "warn", title: "Unencrypted DNS is blocked here",
                text: "Lookups to an outside server only work encrypted. Turn on encrypted DNS for this network; both methods get through." }
    if (enc && ok(r.outside) && !overlap(r.outside.answers, encAnswers))
        return { id: "rewritten", tone: "warn", title: "Unencrypted answers differ",
                 text: "The unencrypted answer isn't the one encrypted DNS gives. Big sites can do that by themselves; for your own names it means this network rewrites DNS: use encrypted DNS." + tlsNote }
    if (enc && ran(r.normal) && !r.normal.ok)
        return { id: "plainWorks", tone: "info", title: "The name resolves, but not the way apps ask",
                 text: (ok(r.outside) ? "Unencrypted DNS to an outside server works here, so DNS isn't blocked: an earlier DNS change may not have taken effect. "
                                      : "") + "Apps still use a server that doesn't know the name. Turning on encrypted DNS for this network fixes that." + tlsNote }
    if (enc)
        return { id: "fine", tone: "ok", title: "The name resolves",
                 text: "Lookups work here, encrypted and not. If the VPN still doesn't connect, this network may block the VPN itself; this check can't test that." + tlsNote }
    // nothing encrypted worked
    if (!encRan)
        return { id: "plainOnly", tone: "info", title: ok(r.outside) || ok(r.own) ? "Unencrypted DNS works" : ok(r.normal) ? "The name resolves" : "Unencrypted DNS fails",
                 text: "The encrypted steps couldn't run, so this says nothing about encrypted DNS." }
    if (ok(r.outside) || ok(r.own) || ok(r.normal))
        return { id: "encBlocked", tone: "error", title: "Encrypted DNS is blocked here",
                 text: "Unencrypted lookups work, the encrypted ones don't: this network may block the provider. Try the other provider." }
    return { id: "encBlocked", tone: "error", title: "Encrypted DNS fails too",
             text: "Neither unencrypted nor encrypted lookups got an answer. The provider may be blocked here; try the other one." }
}

// ── The commands shown before a root step ────────────────────────────────────
function shellQuote(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
var installCommand = "sudo pacman -S --needed dnscrypt-proxy"
function startCommand(unit) { return units.includes(unit) ? "sudo systemctl enable --now -- " + unit : "" }
// what "Set up" changes, as lines to read
function setupLines(args) {
    const l = ["server_names = " + args.serverNames]
    if (args.listen !== "") l.push("listen_addresses = " + args.listen)
    return l
}
function currentLines(st, tomlReadable) {
    if (!tomlReadable) return ["(the config can't be read)"]
    return ["server_names = " + (st.serverNames.length > 0 ? tomlList(st.serverNames) : "(not set: the proxy picks from every public server)"),
            "listen_addresses = " + (st.listen.length > 0 ? tomlList(st.listen) : "(not set)")]
}
