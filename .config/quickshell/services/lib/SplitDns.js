.pragma library

// Split DNS for VPN / WireGuard profiles (Settings → Network → a VPN profile →
// VPN tab, modules/settings/network/VpnPane.qml). Pure: the profile comes in as
// an object of nmcli values ({ "ipv4.dns": "192.0.2.1", … }), resolved's state
// as the parsed `resolvectl status --json=short` output.
//
// NetworkManager keeps routed domains as "~name" entries of ipv4.dns-search
// (ipv6.dns-search when IPv4 is off); "~." routes every lookup to the profile's
// DNS. Plain entries (no "~") are search suffixes and are always kept as they
// are, in their stored order.

// ── Lists ────────────────────────────────────────────────────────────────────
function splitList(v) {
    return String(v ?? "").split(",").map(x => x.trim()).filter(x => x !== "" && x !== "--")
}

// "~Example.COM." → "example.com"; "~." and "." → "."
function norm(d) {
    const s = String(d ?? "").trim().replace(/^~/, "").toLowerCase()
    if (s === "." || s === "") return s
    return s.replace(/\.$/, "")
}

function uniq(list) {
    const seen = {}, out = []
    for (const x of list) { const k = norm(x); if (k !== "" && !seen[k]) { seen[k] = true; out.push(x) } }
    return out
}

// stored dns-search list → { routed: [names without ~], plain: [...], all }
function splitSearch(list) {
    const routed = [], plain = []
    let all = false
    for (const raw of list) {
        const s = String(raw).trim()
        if (s === "") continue
        if (s.startsWith("~")) {
            if (norm(s) === "." ) all = true
            else routed.push(s.slice(1))
        } else plain.push(s)
    }
    return { routed: uniq(routed), plain: plain, all: all }
}

// Rebuild a stored list: plain entries stay where they are, routed entries
// that are still wanted keep their place (and spelling), new ones are added
// as "~name" at the end, "~." when `all`.
function mergeSearch(stored, routed, all) {
    const want = {}
    for (const d of routed) { const k = norm(d); if (k !== "" && k !== ".") want[k] = d }
    const done = {}
    const out = []
    let allDone = false
    for (const raw of stored) {
        const s = String(raw).trim()
        if (s === "") continue
        if (!s.startsWith("~")) { out.push(s); continue }
        const k = norm(s)
        if (k === ".") { if (all && !allDone) { out.push(s); allDone = true }; continue }
        if (want[k] !== undefined && !done[k]) { out.push(s); done[k] = true }
    }
    for (const k of Object.keys(want)) if (!done[k]) out.push("~" + String(want[k]).trim().replace(/^~/, ""))
    if (all && !allDone) out.push("~.")
    return out
}

// ── The profile's split DNS state ────────────────────────────────────────────
function yes(v) { return v === "yes" || v === "true" }
function hasIpv6(p) { return p["ipv6.method"] !== undefined }
function domainFamily(p) { return p["ipv4.method"] === "disabled" && hasIpv6(p) ? "ipv6" : "ipv4" }

// { mode: "off" | "domains" | "all", servers, domains, plain, neverDefault, priority }
function state(p) {
    const s4 = splitSearch(splitList(p["ipv4.dns-search"]))
    const s6 = splitSearch(splitList(p["ipv6.dns-search"]))
    const domains = uniq(s4.routed.concat(s6.routed))
    const all = s4.all || s6.all
    const fam = domainFamily(p)
    const prio = parseInt(p[fam + ".dns-priority"])
    return {
        mode: all ? "all" : domains.length > 0 ? "domains" : "off",
        servers: splitList(p["ipv4.dns"]).concat(splitList(p["ipv6.dns"])),
        domains: domains,
        plain: uniq(s4.plain.concat(s6.plain)),
        neverDefault: yes(p["ipv4.never-default"]),
        priority: isNaN(prio) ? 0 : prio
    }
}
function modeOf(p) { return state(p).mode }

// What to store for a new mode / server list / domain list: { key: value },
// only the keys this block owns (the editor drops values equal to the stored
// ones). Off removes only the "~" entries; servers stay unless clearServers.
//   want: { mode, servers, domains, clearServers }
function writeChanges(p, want) {
    const out = {}
    const mode = want.mode
    if (mode !== "off" || want.clearServers) {
        const servers = want.clearServers ? [] : uniq(want.servers ?? [])
        out["ipv4.dns"] = servers.filter(s => !s.includes(":")).join(",")
        const v6 = servers.filter(s => s.includes(":"))
        // only touched when there's something to write or to clear
        if (hasIpv6(p) && (v6.length > 0 || splitList(p["ipv6.dns"]).length > 0)) out["ipv6.dns"] = v6.join(",")
    }
    const fam = domainFamily(p)
    const other = fam === "ipv4" ? "ipv6" : "ipv4"
    const domains = mode === "off" ? [] : (want.domains ?? []).filter(d => norm(d) !== ".")
    out[fam + ".dns-search"] = mergeSearch(splitList(p[fam + ".dns-search"]), domains, mode === "all").join(",")
    // routed entries set by hand on the other family would linger: drop them there
    if (p[other + ".method"] !== undefined) {
        const o = splitList(p[other + ".dns-search"])
        if (o.some(s => s.startsWith("~"))) out[other + ".dns-search"] = mergeSearch(o, [], false).join(",")
    }
    return out
}

// ── Validation ───────────────────────────────────────────────────────────────
// same pattern as Net.domain (modules/settings/network/Net.js); reverse zones
// ("168.192.in-addr.arpa", "8.b.d.0.1.0.0.2.ip6.arpa") pass it as they are
const domainRe = /^(?=.{1,253}$)([a-zA-Z0-9_]([a-zA-Z0-9_-]{0,61}[a-zA-Z0-9_])?\.)*[a-zA-Z0-9_]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.?$/

// "" = fine ("." / "~." too: that's "All lookups"), else what's wrong
function domainOk(s) {
    const t = String(s ?? "").trim().replace(/^~/, "")
    if (t === ".") return ""
    if (t === "") return "empty"
    return domainRe.test(t) ? "" : "not a domain name"
}

// the /24 reverse zone of an IPv4 server: { zone: "2.0.192.in-addr.arpa", net: "192.0.2.0/24" }
function reverseZone(ip) {
    const p = String(ip ?? "").split(".")
    if (p.length !== 4 || !p.every(o => /^\d{1,3}$/.test(o) && Number(o) <= 255)) return null
    return { zone: p[2] + "." + p[1] + "." + p[0] + ".in-addr.arpa", net: p[0] + "." + p[1] + "." + p[2] + ".0/24" }
}

// ── resolved ─────────────────────────────────────────────────────────────────
function linkFrom(e) {
    const doms = e.searchDomains ?? []
    return {
        ifname: e.ifname ?? "",
        defaultRoute: e.defaultRoute === true,
        current: e.currentServer?.addressString ?? "",
        servers: (e.servers ?? []).map(s => s.addressString).filter(x => x),
        routed: doms.filter(d => d.routeOnly).map(d => d.name),
        plain: doms.filter(d => !d.routeOnly).map(d => d.name)
    }
}

// `resolvectl status --json=short` (every link, or one) →
//   { ok, global: { current, resolvConfMode }, links: [link] } | { ok: false, error }
function parseStatus(text) {
    let d
    try { d = JSON.parse(String(text ?? "").trim()) } catch (e) { return { ok: false, error: "unreadable", global: null, links: [] } }
    if (!Array.isArray(d)) d = [d]
    let global = null
    const links = []
    for (const e of d) {
        if (e.ifname === undefined) global = { current: e.currentServer?.addressString ?? "", resolvConfMode: e.resolvConfMode ?? "" }
        else links.push(linkFrom(e))
    }
    return { ok: true, global: global, links: links }
}

// text `resolvectl status` (systemd without --json): same result
function parseStatusText(text) {
    const links = []
    let global = null, cur = null, key = ""
    const put = (k, v) => {
        if (!cur) return
        if (k === "Current DNS Server") cur.current = v.split(/\s+/)[0].replace(/#.*/, "")
        else if (k === "DNS Servers") cur.servers = cur.servers.concat(v.split(/\s+/).filter(x => x).map(x => x.replace(/#.*/, "")))
        else if (k === "DNS Domain") for (const x of v.split(/\s+/).filter(x => x)) {
            if (x.startsWith("~")) cur.routed.push(x.slice(1) === "." ? "." : x.slice(1)); else cur.plain.push(x)
        }
        else if (k === "Default Route") cur.defaultRoute = v === "yes"
        else if (k === "Protocols" && cur.ifname !== undefined && /(^|\s)\+DefaultRoute/.test(v)) cur.defaultRoute = true
        else if (k === "resolv.conf mode") cur.resolvConfMode = v
    }
    for (const line of String(text ?? "").split("\n")) {
        const head = /^(Global|Link \d+ \(([^)]+)\))\s*$/.exec(line)
        if (head) {
            cur = head[2] === undefined ? { current: "", resolvConfMode: "", servers: [], routed: [], plain: [] }
                                        : { ifname: head[2], defaultRoute: false, current: "", servers: [], routed: [], plain: [] }
            if (head[2] === undefined) global = cur; else links.push(cur)
            key = ""
            continue
        }
        const m = /^\s*([A-Za-z.][A-Za-z. ]*?):\s?(.*)$/.exec(line)
        // keys are words; a wrapped value line starts with an address (digits, or hex + ":")
        if (m) { key = m[1].trim(); put(key, m[2].trim()); continue }
        if (line.trim() !== "" && key) put(key, line.trim())
    }
    return { ok: global !== null || links.length > 0, global: global ? { current: global.current, resolvConfMode: global.resolvConfMode } : null, links: links }
}

function findLink(status, ifname) {
    if (!status || !ifname) return null
    return (status.links ?? []).find(l => l.ifname === ifname) ?? null
}

// what resolved uses a link for: "every" | "domains" | "nothing"
function usedFor(link) {
    if (!link) return "nothing"
    if (link.servers.length === 0) return "nothing"
    if (link.defaultRoute || link.routed.some(d => norm(d) === ".")) return "every"
    return link.routed.length > 0 ? "domains" : "nothing"
}
function usedForText(link) {
    const u = usedFor(link)
    if (u === "every") return "every lookup"
    if (u === "domains") return "only " + link.routed.join(", ")
    return "nothing"
}

// saved profile vs what resolved uses now ("" = they agree)
function drift(st, link) {
    if (!link) return ""
    const has = (list, x) => list.some(y => norm(y) === norm(x))
    const want = st.mode === "off" ? [] : st.domains
    const live = link.routed.filter(d => norm(d) !== ".")
    const domainsDiffer = want.some(d => !has(live, d)) || live.some(d => !has(want, d))
    const allDiffers = (st.mode === "all") !== link.routed.some(d => norm(d) === ".")
    const serversDiffer = st.servers.some(s => !link.servers.includes(s))
    return domainsDiffer || allDiffers || serversDiffer ? "Saved, not active yet: reconnect to use it" : ""
}

// `resolvectl query --no-pager <name>` → { ok, addresses: [{ address, link }], links, ms, error }
//   aaaaRefused: resolved.conf refuses AAAA (RefuseRecordTypes=AAAA)
function parseQuery(code, out, err, aaaaRefused) {
    const addresses = []
    let ms = -1
    for (const line of String(out ?? "").split("\n")) {
        const a = /^\s*(?:\S+:\s+)?(\S+)\s+--\s+link:\s+(\S+)\s*$/.exec(line)
        if (a) { addresses.push({ address: a[1], link: a[2] }); continue }
        const t = /acquired via protocol \S+ in ([\d.]+)\s*ms/.exec(line)
        if (t) ms = Number(t[1])
    }
    const links = []
    for (const a of addresses) if (!links.includes(a.link)) links.push(a.link)
    if (code === 0 && addresses.length > 0) return { ok: true, addresses: addresses, links: links, ms: ms, error: "" }
    const raw = (String(err ?? "").trim() || String(out ?? "").trim()).split("\n")[0] ?? ""
    const why = raw.replace(/^.*resolve call failed:\s*/, "")
    let error = why || "No answer"
    if (/not found/i.test(why)) error = "No such name (NXDOMAIN)"
    else if (/does not have any RR/i.test(why)) error = aaaaRefused ? "No IPv4 address; AAAA lookups are refused by this machine's resolved settings" : "The name exists but has no address"
    else if (/time(d)? ?out/i.test(why)) error = "No answer: the DNS server timed out"
    else if (/refused/i.test(why)) error = "The DNS server refused the lookup"
    else if (/no appropriate name servers/i.test(why)) error = "No DNS server to ask for this name"
    else if (/not found|No such file|command not found/i.test(raw)) error = raw
    return { ok: false, addresses: [], links: [], ms: ms, error: error, detail: why }
}

// RefuseRecordTypes= line(s) of resolved.conf (+ .d drop-ins)
function refusesAaaa(confText) {
    let refused = false
    for (const line of String(confText ?? "").split("\n")) {
        const m = /^\s*RefuseRecordTypes\s*=\s*(.*)$/.exec(line)
        if (m) refused = m[1].trim() === "" ? false : refused || /(^|\s)AAAA(\s|$)/i.test(m[1])
    }
    return refused
}

// ── Words ────────────────────────────────────────────────────────────────────
// the plain-words line under the block
function summary(st, name) {
    const servers = st.servers.length > 0 ? st.servers.join(", ") : "the VPN's DNS"
    if (st.mode === "all") return "Every lookup → " + servers + " through " + name + "."
    if (st.mode === "domains")
        return st.domains.map(d => "*." + norm(d)).join(", ") + " → " + servers + " through " + name + ". Everything else: your normal DNS."
    return "Lookups don't use " + name + "'s DNS."
}

// Problems and notes for the block: [{ id, tone: "warn" | "info", text }]
//   ctx: { st (state()), name, dnsMode, globalDnsOn, status (parseStatus), tunnelIf, peerDns: [] }
function warnings(ctx) {
    const st = ctx.st, out = []
    const on = st.mode !== "off"
    if (on && ctx.dnsMode && ctx.dnsMode !== "systemd-resolved")
        out.push({ id: "mode", tone: "warn", text: "Routed domains need systemd-resolved; NetworkManager uses \"" + ctx.dnsMode + "\". Split DNS won't work." })
    if (on && ctx.globalDnsOn)
        out.push({ id: "global", tone: "warn", text: "Global DNS is on (DNS and names tab): it overrides every connection's DNS, so this has no effect until it's off." })
    if (!on && st.servers.length > 0 && st.neverDefault)
        out.push({ id: "unused", tone: "warn", text: "The tunnel's DNS isn't used for anything: add a domain, or choose All lookups." })
    if (on && st.servers.length === 0 && (ctx.peerDns ?? []).length === 0)
        out.push({ id: "noserver", tone: "warn", text: "No server to ask for " + (st.mode === "all" ? "lookups" : "these domains") + ": add a DNS server." })
    if (st.mode === "all" && st.neverDefault)
        out.push({ id: "allnd", tone: "warn", text: "Every name is now looked up through the tunnel, while traffic doesn't go through it (Route all traffic is off)." })
    if (on && ctx.status) {
        for (const l of ctx.status.links ?? []) {
            if (l.ifname === ctx.tunnelIf || l.servers.length === 0) continue
            const both = st.domains.filter(d => l.routed.concat(l.plain).some(x => norm(x) === norm(d)))
            if (both.length > 0)
                out.push({ id: "other:" + l.ifname, tone: "warn",
                           text: both.join(", ") + (both.length === 1 ? " is" : " are") + " also routed via " + l.ifname + ": resolved asks both and takes the first answer." })
        }
    }
    if (st.priority < 0)
        out.push({ id: "prio", tone: "info", text: "DNS priority " + st.priority + " makes this the only DNS while it's connected (IPv4 tab)." })
    const rc = ctx.status?.global?.resolvConfMode ?? ""
    if (on && rc !== "" && rc !== "stub")
        out.push({ id: "stub", tone: "info", text: "Programs that read /etc/resolv.conf directly (dig, nslookup) don't see split DNS; normal apps do." })
    return out
}
