// Unit tests for services/lib/*.js (plain `.pragma library` files).
// Run: node tests/lib.test.mjs
import { readFileSync, readdirSync, statSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
import vm from "node:vm"
import assert from "node:assert/strict"

const lib = join(dirname(fileURLToPath(import.meta.url)), "..", "services", "lib")
function load(name) {
    const ctx = vm.createContext({})
    vm.runInContext(readFileSync(join(lib, name), "utf8").replace(/^\.pragma library/m, ""), ctx)
    return ctx
}

let failed = 0, passed = 0
const pending = []
function test(name, fn) {
    try {
        const r = fn()
        if (r && typeof r.then === "function") pending.push(r.then(() => { passed++ }, e => { failed++; console.log("FAIL " + name + "\n  " + e.message) }))
        else passed++
    } catch (e) { failed++; console.log("FAIL " + name + "\n  " + e.message) }
}

const Valid = load("Valid.js")
test("host accepts names and addresses", () => {
    for (const h of ["example.com", "router", "192.168.0.1", "::1", "fe80::1", "a-b.c"]) assert.equal(Valid.host(h), "", h)
})
test("host refuses options and junk", () => {
    assert.notEqual(Valid.host("-oProxyCommand=x"), "")
    assert.notEqual(Valid.host(""), "")
    const hf = s => { const r = Valid.hostFrom(s); return r.host + "|" + r.port }
    assert.equal(hf(" https://example.com:8443/a/b?x=1 "), "example.com|8443")
    assert.equal(hf("example.com"), "example.com|")
    assert.equal(hf("user@server:22"), "server|22")
    assert.equal(hf("[::1]:22"), "::1|22")
    assert.equal(hf("fe80::1"), "fe80::1|")
    assert.equal(hf("192.168.0.1:443"), "192.168.0.1|443")
    assert.equal(hf("-oProxyCommand=x"), "-oProxyCommand=x|")
    assert.notEqual(Valid.host("256.1.1.1"), "")
    assert.notEqual(Valid.host("a b"), "")
})
test("port range", () => {
    assert.equal(Valid.port("22"), "")
    assert.notEqual(Valid.port("0"), "")
    assert.notEqual(Valid.port("65536"), "")
    assert.notEqual(Valid.port("2x"), "")
})
test("name (themes, profiles)", () => {
    assert.equal(Valid.name("Work 2_a-b"), "")
    assert.equal(Valid.name("  Gaming "), "")
    assert.equal(Valid.name(""), "enter a name")
    assert.notEqual(Valid.name("../x"), "")
    assert.notEqual(Valid.name("x".repeat(41)), "")
})

const JsonCheck = load("JsonCheck.js")
test("JsonCheck.parse matches JSON.parse", () => {
    const t = '{ "a": [1, 2.5, -3e2, true, null], "b": { "c": "x\\n\\u00e9" } }'
    assert.deepEqual(JSON.parse(JSON.stringify(JsonCheck.parse(t).value)), JSON.parse(t))
})
test("JsonCheck.parse reports the line of an error", () => {
    let err = null
    try { JsonCheck.parse('{\n  "a": 1,\n  "b": }') } catch (e) { err = e }
    assert.ok(err, "should throw")
    assert.equal(err.line, 3)
})

const Format = load("Format.js")
test("bytes (decimal)", () => {
    assert.equal(Format.bytes(0), "0 B")
    assert.equal(Format.bytes(999), "999 B")
    assert.equal(Format.bytes(1500), "1.5 KB")
    assert.equal(Format.bytes(250e9), "250 GB")
})
test("ibytes (binary)", () => {
    assert.equal(Format.ibytes(1024), "1.0 KiB")
    assert.equal(Format.ibytes(1536 * 1024 * 1024), "1.5 GiB")
    assert.equal(Format.ibytes(200 * 1024), "200 KiB")
})
const Devices = load("Devices.js")
test("Devices.pick skips unmanaged virtual adapters, prefers connected", () => {
    const vmnet = { name: "vmnet1", type: 1, connected: false, nmManaged: false }
    const dockEth = { name: "enp0s20f0u2", type: 1, connected: true, nmManaged: true }
    const builtin = { name: "enp2s0", type: 1, connected: false, nmManaged: true }
    const wifi = { name: "wlan0", type: 2, connected: true, nmManaged: true }
    assert.equal(Devices.pick([vmnet, wifi, dockEth], 1), dockEth)       // dock added last, still found
    assert.equal(Devices.pick([vmnet, builtin, wifi], 1), builtin)       // nothing plugged in: the real port
    assert.equal(Devices.pick([vmnet, wifi], 1), null)                   // only a virtual adapter: none
    assert.equal(Devices.pick([vmnet, builtin, dockEth], 1), dockEth)
    assert.equal(Devices.pick([wifi], 2), wifi)
    assert.equal(Devices.pick(undefined, 1), null)
})
test("Devices.wifiAction (Wi-Fi off while wired)", () => {
    const a = (e, w, on, t) => JSON.stringify(Devices.wifiAction(e, w, on, t))
    assert.equal(a(true, true, true, false), JSON.stringify({ wifi: false, turnedOff: true }))     // cable in: off
    assert.equal(a(true, false, false, true), JSON.stringify({ wifi: true, turnedOff: false }))    // cable out: back on
    assert.equal(a(true, false, false, false), JSON.stringify({ wifi: null, turnedOff: false }))  // you turned it off: stays off
    assert.equal(a(true, true, false, false), JSON.stringify({ wifi: null, turnedOff: false }))   // already off by you while wired
    assert.equal(a(true, true, false, true), JSON.stringify({ wifi: null, turnedOff: true }))     // still wired: keep
    assert.equal(a(false, true, false, true), JSON.stringify({ wifi: true, turnedOff: false }))   // option switched off: restore
    assert.equal(a(false, true, true, false), JSON.stringify({ wifi: null, turnedOff: false }))   // option off: nothing
})
const Vpn = load("VpnParse.js")
test("Vpn.tailscale", () => {
    const run = JSON.stringify({ BackendState: "Running", CurrentTailnet: { Name: "example.org" }, Self: { TailscaleIPs: ["100.1.2.3", "fd7a::1"] },
                                 Peer: { a: { Online: true }, b: { Online: false }, c: { Online: true } } })
    const r = Vpn.tailscale(0, run)
    assert.equal(r.on, true); assert.equal(r.tailnet, "example.org"); assert.equal(r.ip, "100.1.2.3"); assert.equal(r.peers, "2 / 3 online")
    assert.equal(Vpn.tailscale(0, JSON.stringify({ BackendState: "Stopped" })).on, false)
    const dead = Vpn.tailscale(1, "failed to connect to local tailscaled; it doesn't appear to be running\n")
    assert.equal(dead.on, false); assert.equal(dead.state, "not running"); assert.match(dead.error, /tailscaled/)
})
test("Vpn.netbird", () => {
    const r = Vpn.netbird(0, JSON.stringify({ daemonStatus: "Connected", netbirdIp: "100.90.1.2/16", peers: { total: 4, connected: 3 }, management: { connected: true } }))
    assert.equal(r.on, true); assert.equal(r.ip, "100.90.1.2"); assert.equal(r.peers, "3 / 4 connected"); assert.equal(r.error, ""); assert.equal(r.needsLogin, false)
    const exp = Vpn.netbird(0, JSON.stringify({ daemonStatus: "NeedsLogin", peers: { total: 0 }, management: { connected: false, error: "rpc error: code = PermissionDenied desc = peer login has expired, please log in once more" } }))
    assert.equal(exp.on, false); assert.equal(exp.needsLogin, true); assert.equal(exp.error, "peer login has expired, please log in once more")
})
test("Vpn.nmVpns", () => {
    const out = "Home Wi-Fi:abc:802-11-wireless:yes\nwork\\: vpn:u1:vpn:no\nwg0:u2:wireguard:yes\ndocker0:u3:bridge:yes\n"
    assert.deepEqual(JSON.parse(JSON.stringify(Vpn.nmVpns(out))), [{ name: "work: vpn", uuid: "u1", type: "vpn", active: false }, { name: "wg0", uuid: "u2", type: "wireguard", active: true }])
    assert.equal(Vpn.nmVpns("").length, 0)
})
test("day / hm (local time)", () => {
    const t = new Date(2026, 9, 3, 7, 5).getTime()
    assert.equal(Format.day(t), "2026-10-03")
    assert.equal(Format.day(new Date(2026, 0, 31, 23, 59)), "2026-01-31")
    assert.equal(Format.hm(t), "07:05")
    assert.equal(Format.hm(new Date(2026, 9, 3, 23, 59)), "23:59")
})
test("freeH (like free -h)", () => {
    assert.equal(Format.freeH(3716060), "3.5Gi")
    assert.equal(Format.freeH(14148480), "13Gi")
    assert.equal(Format.freeH(10432420), "9.9Gi")
    assert.equal(Format.freeH(193536), "189Mi")
    assert.equal(Format.freeH(10480000), "10Gi")       // 9.99 GiB: no "10.0Gi"
    assert.equal(Format.freeH(512), "512Ki")
})

const NetCheck = load("NetCheck.js")
const sample = [
    '@@URI s "http://check.example/nm.txt"',
    "@@GW 192.0.2.1",
    "--- 192.0.2.1 ping statistics ---",
    "3 packets transmitted, 3 received, 0% packet loss, time 604ms",
    "rtt min/avg/max/mdev = 1.912/2.345/2.801/0.363 ms",
    "@@NET 198.51.100.7",
    "3 packets transmitted, 2 received, 33.3333% packet loss, time 610ms",
    "rtt min/avg/max/mdev = 20.1/24.65/29.2/4.5 ms",
    "@@DNS",
    "ok 17",
].join("\n")
test("NetCheck.parse", () => {
    const r = NetCheck.parse(sample)
    assert.equal(r.uri, "http://check.example/nm.txt")
    assert.equal(r.gateway, "192.0.2.1")
    assert.deepEqual({ ...r.gwPing }, { sent: 3, received: 3, loss: 0, avg: 2.345 })
    assert.equal(r.netPing.received, 2)
    assert.equal(r.dns, 17)
    assert.equal(NetCheck.pingText(r.gwPing), "2.3 ms")
    assert.equal(NetCheck.pingText(r.netPing), "25 ms, 33% lost")
})
test("NetCheck.parse: no gateway, no answers, DNS failed", () => {
    const r = NetCheck.parse("@@URI\n@@GW\n@@NET 198.51.100.7\n3 packets transmitted, 0 received, 100% packet loss, time 2050ms\n@@DNS\nfail")
    assert.equal(r.uri, "")
    assert.equal(r.gateway, "")
    assert.equal(r.gwPing, null)
    assert.equal(NetCheck.pingText(r.gwPing), "not checked")
    assert.equal(NetCheck.pingText(r.netPing), "no answer")
    assert.equal(r.dns, -1)
    assert.equal(NetCheck.parse("").dns, null)
})

const DW = load("DeskWidgets.js")
test("DeskWidgets snapping", () => {
    assert.equal(DW.snap(23), 16)
    assert.equal(DW.snap(25), 32)
    assert.equal(DW.snapAngle(7, true), 0)
    assert.equal(DW.snapAngle(8, true), 15)
    assert.equal(DW.snapAngle(93, false), 90)
    assert.equal(DW.snapAngle(97, false), 97)
    assert.equal(DW.snapAngle(-2, false), 0)
    assert.equal(DW.snapAngle(190, false), -170)
    assert.equal(DW.snapAngle(-180, false), 180)
    assert.equal(DW.snapScale(5, false), 3)
    assert.equal(DW.snapScale(1.234, true), 1.2)
    assert.equal(DW.snapScale(1.234, false), 1.23)
    assert.equal(Math.round(DW.angleOf(0, 0, 10, 0)), 90)
    assert.equal(Math.round(DW.angleOf(0, 0, 0, -10)), 0)
    assert.equal(Math.round(DW.angleOf(0, 0, -10, 0)), -90)
})
test("DeskWidgets edge snapping", () => {
    const other = [{ x: 500, y: 300, w: 200, h: 100 }]      // left 400, right 600, top 250, bottom 350
    // 105 px wide box whose left edge is 5 px right of the other's right edge → touches it
    let r = DW.snapBox(605 + 52.5, 700, 105, 40, other, 1920, 1080)
    assert.equal(r.x - 52.5, 600)
    assert.equal(JSON.stringify(r.guides.map(g => g.axis + g.pos)), JSON.stringify(["x600"]))
    // top edge 3 px below the other's top → aligned tops
    r = DW.snapBox(1000, 253 + 20, 80, 40, other, 1920, 1080)
    assert.equal(r.y - 20, 250)
    // centres line up
    r = DW.snapBox(506, 900, 50, 50, other, 1920, 1080)
    assert.equal(r.x, 500)
    // screen edge
    r = DW.snapBox(1920 - 30 - 4, 600, 60, 60, [], 1920, 1080)
    assert.equal(r.x + 30, 1920)
    // nothing near: the left / top edge goes on the 16 px grid, no guide
    r = DW.snapBox(1000.5 + 25, 640.5 + 25, 50, 50, other, 1920, 1080)
    assert.equal(r.x - 25, 1008)       // 1000.5 / 16 = 62.53 → 63 × 16
    assert.equal(r.y - 25, 640)
    assert.equal(r.guides.length, 0)
})
test("DeskWidgets geometry", () => {
    assert.deepEqual({ ...DW.bounds(100, 50, 0) }, { w: 100, h: 50 })
    assert.deepEqual({ ...DW.bounds(100, 50, 90) }, { w: 50, h: 100 })
    assert.deepEqual({ ...DW.bounds(100, 100, 45) }, { w: 142, h: 142 })
    assert.equal(DW.toRel(960, 1920), 0.5)
    assert.equal(DW.toRel(-5, 1920), 0)
    assert.equal(DW.toRel(5000, 1920), 1)
    assert.equal(DW.newId("clock", ["clock-1", "clock-2"]), "clock-3")
})
test("DeskWidgets.showsOn", () => {
    const outs = [{ name: "eDP-1", ident: "BOE 0x0BCA Unknown" }, { name: "DP-3", ident: "Dell U2720Q ABC" }]
    assert.equal(DW.showsOn([], "DP-3", outs), true)
    assert.equal(DW.showsOn(null, "DP-3", outs), true)
    assert.equal(DW.showsOn(["Dell U2720Q ABC"], "DP-3", outs), true)
    assert.equal(DW.showsOn(["Dell U2720Q ABC"], "eDP-1", outs), false)
    assert.equal(DW.showsOn(["eDP-1"], "eDP-1", outs), true)
    assert.equal(DW.showsOn(["Gone Monitor X"], "eDP-1", outs), false)
})
test("DeskWidgets.validate", () => {
    const types = { clock: [{ key: "seconds", kind: "bool" }, { key: "size", kind: "number", min: 24, max: 300 },
                            { key: "style", kind: "choice", choices: [{ value: "digital" }, { value: "analog" }] }],
                    note: [{ key: "text", kind: "text" }], apps: [{ key: "apps", kind: "list" }] }
    const run = v => { const e = []; DW.validate(v, types, (path, m) => e.push(path.join(".") + ": " + m)); return e }
    assert.deepEqual(run({}), [])
    assert.deepEqual(run({ enabled: true, monitors: [], instances: [
        { id: "clock-1", type: "clock", x: 0.5, y: 0.2, rot: -10, scale: 1.5, monitors: null, opts: { seconds: true, size: 96, style: "analog" } },
        { id: "note-1", type: "note", x: 0, y: 1, opts: { text: "hi" } },
        { id: "apps-1", type: "apps", x: 0.1, y: 0.1, monitors: ["DP-3"], opts: { apps: ["firefox"] } }] }), [])
    const e = run({ enabled: "yes", monitors: [""], extra: 1, instances: [
        { id: "a", type: "clock", x: 2, rot: 400, scale: 9, monitors: "DP-3", opts: { seconds: 1, size: 5, style: "x", bogus: 1 }, z: 1 },
        { id: "a", type: "nope" }, 5] })
    for (const want of ["enabled:", "monitors:", "extra:", "instances.0.x:", "instances.0.rot:", "instances.0.scale:",
                        "instances.0.monitors:", "instances.0.opts.seconds:", "instances.0.opts.size:", "instances.0.opts.style:",
                        "instances.0.opts.bogus:", "instances.0.z:", "instances.1.id:", "instances.1.type:", "instances.2:"])
        assert.ok(e.some(m => m.startsWith(want)), "missing " + want + " in " + JSON.stringify(e))
    assert.equal(e.length, 15)
})

const LockItems = load("LockItems.js")
test("LockItems.resolve / check", () => {
    const d = LockItems.resolve({})
    assert.equal(d.notifications, "full")
    assert.equal(d.power, true)
    assert.equal(Object.keys(d).length, LockItems.items.length)
    const r = LockItems.resolve({ notifications: "private", power: false, blur: "no", media: null })
    assert.equal(r.notifications, "private")
    assert.equal(r.power, false)
    assert.equal(r.blur, true)
    assert.equal(r.media, true)
    assert.equal(LockItems.resolve({ notifications: "loud" }).notifications, "full")
    assert.equal(LockItems.check("power", false), "")
    assert.ok(LockItems.check("power", "no").includes("true or false"))
    assert.ok(LockItems.check("notifications", "loud").includes("full"))
    assert.equal(LockItems.check("monitors", []), null)
})

const MS = load("MediaSources.js")
const sess = (o) => Object.assign({ id: "x", origin: "remote", kind: "remote_controllable", controllable: true,
    capabilities: ["play", "pause", "seek"], player: { name: "Phone (Finamp)", device: "Phone", client: "Finamp" },
    track: { title: "T", artists: ["A", "B"], duration_ms: 100000 },
    playback: { state: "playing", position_ms: 10000, position_at: "2026-10-21T15:00:00.123456789+02:00", rate: null } }, o)
test("MediaSources.parseTime: nanoseconds, offsets, unknown", () => {
    assert.equal(MS.parseTime("2026-10-21T13:00:00.123456789Z"), Date.UTC(2026, 9, 21, 13, 0, 0, 123))
    assert.equal(MS.parseTime("2026-10-21T15:00:00+02:00"), Date.UTC(2026, 9, 21, 13))
    assert.ok(isNaN(MS.parseTime(null)))
    assert.ok(isNaN(MS.parseTime("")))
})
test("MediaSources.positionMs extrapolates only while playing, clamps, unknown = -1", () => {
    const at = MS.parseTime("2026-10-21T15:00:00.123456789+02:00")
    assert.equal(MS.positionMs(sess(), at + 5000), 15000)
    assert.equal(MS.positionMs(sess({ playback: { state: "paused", position_ms: 10000, position_at: "2026-10-21T15:00:00Z" } }), at + 5000), 10000)
    assert.equal(MS.positionMs(sess(), at + 500000), 100000)                // not past the end
    assert.equal(MS.positionMs(sess(), at - 5000), 10000)                   // clock behind: no going back
    const rated = sess(); rated.playback.rate = 2
    assert.equal(MS.positionMs(rated, at + 1000), 12000)
    assert.equal(MS.positionMs(sess({ playback: { state: "playing", position_ms: null } }), at), -1)   // stale
    assert.equal(MS.positionMs(null, at), -1)
})
test("MediaSources.can needs controllable + the capability", () => {
    assert.equal(MS.can(sess(), "seek"), true)
    assert.equal(MS.can(sess(), "next"), false)
    assert.equal(MS.can(sess({ controllable: false }), "play"), false)
    assert.equal(MS.can(sess({ capabilities: null }), "play"), false)
    assert.equal(MS.can(null, "play"), false)
})
test("MediaSources labels: no invented metadata", () => {
    assert.equal(MS.artists(sess()), "A, B")
    assert.equal(MS.artists(sess({ track: { title: null, artists: null } })), "")
    assert.equal(MS.playerName(sess()), "Phone (Finamp)")
    assert.equal(MS.playerName(sess({ player: {} })), "Unknown player")
    assert.equal(MS.placeLabel(sess()), "Phone · Finamp")
    assert.equal(MS.placeLabel(sess({ origin: "local" })), "This device")
    assert.equal(MS.kindLabel(sess({ kind: "remote_view_only" })), "remote · view only")
    assert.equal(MS.kindLabel(sess({ kind: "something_new" })), "remote")     // unknown enum values are fine
})
test("MediaSources.errorText", () => {
    assert.equal(MS.errorText({ code: "unsupported_capability" }), "This player doesn't support that")
    assert.equal(MS.errorText({ code: "timeout", message: "after 5s" }), "The player didn't answer in time: after 5s")
    assert.equal(MS.errorText({ code: "brand_new_code", message: "m" }), "Error: m")
    assert.equal(MS.errorText(null), "")
})
test("MediaSources.modeSummary: discovery toggles × mode", () => {
    const st = (mode, l, r) => ({ settings: { mode }, local_enabled: l, remote_enabled: r })
    assert.equal(MS.modeSummary(st("combined", true, true)).text, "Players on this device and remote sessions")
    assert.equal(MS.modeSummary(st("combined", true, false)).text, "Only players on this device")
    assert.equal(MS.modeSummary(st("combined", false, true)).text, "Only remote sessions")
    assert.equal(MS.modeSummary(st("remote_only", true, true)).text, "Only remote sessions")
    assert.equal(MS.modeSummary(st("combined", false, false)).empty, true)
    assert.ok(MS.modeSummary(st("local_only", false, true)).text.includes("discovery on this device is off"))
    assert.equal(MS.modeSummary(null).text, "")
})
test("MediaSources.nextKey wraps, unknown → first", () => {
    assert.equal(MS.nextKey(["a", "b", "c"], "b"), "c")
    assert.equal(MS.nextKey(["a", "b", "c"], "c"), "a")
    assert.equal(MS.nextKey(["a", "b"], "gone"), "a")
    assert.equal(MS.nextKey([], "a"), "")
})
test("MediaSources.serverUrl / serverName like the bridge's config check", () => {
    for (const u of ["https://jellyfin.example.org", "http://192.168.1.5:8096", "https://h/jellyfin"]) assert.equal(MS.serverUrl(u), "", u)
    for (const u of ["", "jellyfin.example.org", "ftp://h", "https://h/?x=1", "https://h#f", "https://user:pw@h"]) assert.notEqual(MS.serverUrl(u), "", u)
    assert.equal(MS.serverName("home"), "")
    assert.notEqual(MS.serverName("my server"), "")
    assert.notEqual(MS.serverName("x".repeat(33)), "")
})
test("MediaSources.clock", () => {
    assert.equal(MS.clock(74000), "1:14")
    assert.equal(MS.clock(3725000), "1:02:05")
    assert.equal(MS.clock(-1), "")
    assert.equal(MS.clock(null), "")
})

const AT = load("AuthText.js")
test("auth text: wrong password", () => {
    assert.equal(AT.failure("", false), "Wrong password")
    assert.equal(AT.failure("pam_authenticate: AUTH_ERR", false), "Wrong password")
})
test("auth text: faillock / max tries", () => {
    assert.equal(AT.failure("", true), "Too many attempts, wait a moment")
    assert.equal(AT.failure("The account is locked due to 3 failed logins.", false), "Too many attempts, wait a moment")
    assert.equal(AT.failure("pam_authenticate: MAXTRIES", false), "Too many attempts, wait a moment")
    assert.equal(AT.failure("The account is locked due to 3 failed logins.\n(1 minute left to unlock)", false), "Too many attempts, try again in 1 minute")
    assert.equal(AT.failure("(10 minutes left to unlock)", false), "Too many attempts, try again in 10 minutes")
    assert.equal(AT.locked("Password: ", false), "")
})

const GL = load("GreeterLib.js")
test("greeter: desktop entries", () => {
    const n = GL.parseDesktop("niri", "[Desktop Entry]\nName=Niri\nExec=niri-session\nType=Application\nDesktopNames=niri\n")
    assert.equal(n.name, "Niri"); assert.equal(n.exec, "niri-session"); assert.deepEqual([...n.desktopNames], ["niri"])
    const h = GL.parseDesktop("h", "[Desktop Entry]\nName=Hyprland (uwsm-managed)\nName[de]=X\nExec=uwsm start -e -D Hyprland hyprland.desktop\nTryExec=uwsm\n[Desktop Action x]\nExec=evil\n")
    assert.equal(h.exec, "uwsm start -e -D Hyprland hyprland.desktop"); assert.equal(h.tryExec, "uwsm")
    assert.equal(GL.parseDesktop("x", "[Desktop Entry]\nName=X\nExec=x\nHidden=true\n"), null)
    assert.equal(GL.parseDesktop("x", "[Desktop Entry]\nName=X\n"), null)
})
test("greeter: exec split", () => {
    assert.deepEqual([...GL.splitExec("uwsm start -e -D Hyprland hyprland.desktop")], ["uwsm", "start", "-e", "-D", "Hyprland", "hyprland.desktop"])
    assert.deepEqual([...GL.splitExec('a "b c" %U d\\e')], ["a", "b c", "d\\e"])
    assert.deepEqual([...GL.splitExec('x ""')], ["x", ""])
})
test("greeter: env + users + pick", () => {
    assert.deepEqual([...GL.sessionEnv({ name: "Hyprland", desktopNames: [] })], ["XDG_SESSION_TYPE=wayland", "XDG_CURRENT_DESKTOP=Hyprland", "XDG_SESSION_DESKTOP=hyprland"])
    const u = GL.users("root:x:0:0::/root:/bin/bash\nme:x:1000:1000:Me Myself,,,:/home/me:/usr/bin/zsh\ngreeter:x:964:964::/:/bin/bash\nsvc:x:1001:1001::/:/usr/bin/nologin\nnobody:x:65534:65534::/:/usr/bin/nologin\n")
    assert.deepEqual([...u.map(x => x.name)], ["me"]); assert.equal(u[0].gecos, "Me Myself")
    const l = [{ id: "a" }, { id: "b" }]
    assert.equal(GL.pick(l, "id", ["", "b"]).id, "b"); assert.equal(GL.pick(l, "id", ["z"]).id, "a"); assert.equal(GL.pick([], "id", ["a"]), null)
})

test("greeter: session icons", () => {
    const ic = (id, name, dn) => GL.sessionIcon({ id: id, name: name, desktopNames: dn ?? [] })
    assert.equal(ic("hyprland-uwsm", "Hyprland (uwsm-managed)", ["Hyprland"]), ic("hyprland", "Hyprland"))
    assert.equal(ic("plasma", "Plasma (Wayland)", ["KDE"]), ic("x", "KDE"))
    const all = ["niri", "hyprland", "gnome", "plasma", "weston"].map(n => ic(n, n))
    assert.equal(new Set(all).size, 5)
    assert.equal(GL.sessionIcon(null), ic("weston", "Weston"))
})

test("greeter: typed users", () => {
    for (const n of ["me", "jane.doe@corp.example", "CORP\\jane", " padded "]) assert.equal(GL.cleanUser(n), n.trim(), n)
    for (const n of ["", "   ", "-f", "a:b", "a/b", "a\nb", "x".repeat(129)]) assert.equal(GL.cleanUser(n), "", JSON.stringify(n))
    const l = GL.withOthers([{ name: "me", uid: 1000, gecos: "Me" }], ["jane@corp", "me", "", "a:b"])
    assert.deepEqual([...l.map(u => u.name + ":" + u.uid)], ["me:1000", "jane@corp:-1"])
    assert.deepEqual([...GL.rememberOther(["a", "b"], { name: "b", uid: -1 })], ["b", "a"])
    assert.deepEqual([...GL.rememberOther(["a", "b"], { name: "me", uid: 1000 })], ["a", "b"])
    assert.equal(GL.rememberOther(["a", "b", "c", "d", "e"], { name: "f", uid: -1 }).length, 5)
})

test("greeter: greetd mode + lock at start", () => {
    const greeter = '[terminal]\nvt = 1\n\n# login screen\n[default_session]\ncommand = "/usr/local/share/quickshell-greeter/greeter-session || agreety --cmd niri-session"\nuser = "greeter"\n'
    assert.equal(GL.greetdMode(greeter), "greeter")
    assert.equal(GL.greetdMode(greeter + '\n[initial_session]\ncommand = "niri-session"\nuser = "me"\n'), "autologin-boot")
    assert.equal(GL.greetdMode('[initial_session]\ncommand = "niri-session"\nuser = "me"\n[default_session]\ncommand = "niri-session"\nuser = "me"\n'), "autologin")
    assert.equal(GL.greetdMode('[default_session]\ncommand = "tuigreet"\nuser = "greeter"\n'), "unknown")
    assert.equal(GL.greetdMode(""), "unknown")
    assert.equal(GL.lockAtStart("greeter", "b1", ""), false)
    assert.equal(GL.lockAtStart("autologin-boot", "b1", "b0"), true); assert.equal(GL.lockAtStart("autologin-boot", "b1", "b1"), false)
    assert.equal(GL.lockAtStart("autologin-boot", "", ""), true)
    assert.equal(GL.lockAtStart("autologin", "b1", "b1"), true); assert.equal(GL.lockAtStart("unknown", "b1", "b1"), true)
})

const SN = load("Snap.js")
test("snap: raster + guides", () => {
    assert.equal(SN.grid(13, 8), 16); assert.equal(SN.grid(13, 0), 13)
    assert.equal(SN.snap1(103, [100, 200], 12, 8).value, 100); assert.equal(SN.snap1(130, [100], 12, 8).value, 128)
    const r = SN.snapRect({ x: 1225, y: 7, w: 100, h: 40 }, SN.screenGuides(2560, 1440, 10), 12, 8)
    assert.equal(r.x, 1230); assert.equal(r.gx, 1280)            // centre on the screen centre
    assert.equal(r.y, 10); assert.equal(r.gy, 10)                // top edge on the inset
    const f = SN.snapRect({ x: 501, y: 603, w: 10, h: 10 }, { x: [], y: [] }, 12, 8)
    assert.equal(f.x, 504); assert.equal(f.y, 600); assert.equal(f.gx, null)
})
test("snap: magnet pull", () => {
    const s = { x: 100, y: 0 }
    assert.deepEqual({ ...SN.pull({ x: 200, y: 0 }, s, 60) }, { x: 200, y: 0 })     // outside: free
    assert.deepEqual({ ...SN.pull({ x: 110, y: 0 }, s, 60) }, { x: 100, y: 0 })     // core: on the slot
    const m = SN.pull({ x: 140, y: 0 }, s, 60)
    assert.ok(m.x > 100 && m.x < 140, "between: " + m.x)
    assert.deepEqual({ ...SN.pull({ x: 5, y: 5 }, null, 60) }, { x: 5, y: 5 })
})
test("snap: edges + limits", () => {
    assert.equal(SN.nearestEdge(1280, 20, 2560, 1440), "top"); assert.equal(SN.nearestEdge(1280, 1430, 2560, 1440), "bottom")
    assert.equal(SN.nearestEdge(5, 700, 2560, 1440), "left"); assert.equal(SN.nearestEdge(2550, 700, 2560, 1440), "right")
    assert.equal(SN.vertical("left"), true); assert.equal(SN.vertical("top"), false)
    assert.equal(SN.clamp(5, 10, 20), 10); assert.equal(SN.clamp(25, 10, 20), 20); assert.equal(SN.clamp(5, 10, 0), 10)
    assert.equal(SN.resize(400, 13, 300, 800, 8), 416); assert.equal(SN.resize(400, -300, 300, 800, 8), 300)
})

const PG = load("PanelGeom.js")
test("panels: defaults, clamping, store", () => {
    const r = PG.resolve({})
    assert.equal(r.bar.edge, "top"); assert.equal(r.dashboard.width, 1070); assert.equal(r.controlCenter.along, "end")
    assert.equal(r.launcher.attach, "edge"); assert.equal(r.launcher.views.wallpapers.w, 960)
    const c = PG.resolve({ bar: { edge: "left", thickness: 9 }, dashboard: { width: "x", along: 0.3 }, launcher: { attach: "bar", views: { apps: { w: 700 } } } })
    assert.equal(c.bar.edge, "left"); assert.equal(c.bar.thickness, 36); assert.equal(c.dashboard.width, 1070); assert.equal(c.dashboard.along, 0.3)
    assert.equal(c.launcher.views.apps.w, 700); assert.equal(c.launcher.views.apps.h, 360)
    assert.equal(PG.resolve({ dashboard: { attach: "edge" } }).dashboard.attach, "bar")      // edge: launcher only
    assert.deepEqual(JSON.parse(JSON.stringify(PG.store({}, "dashboard", "width", 1200))), { width: 1200 })
    assert.equal(PG.store({ width: 1200 }, "dashboard", "width", 1070), null)
    assert.deepEqual(JSON.parse(JSON.stringify(PG.store({}, "launcher", "views", { apps: { w: 800, h: 360 } }))), { views: { apps: { w: 800 } } })
})
test("panels: import check", () => {
    assert.equal(PG.validate({ bar: { edge: "bottom" }, launcher: { views: { apps: { w: 700 } } } }), "")
    assert.notEqual(PG.validate({ bar: { edge: "middle" } }), "")
    assert.notEqual(PG.validate({ foo: {} }), "")
    assert.notEqual(PG.validate({ dashboard: { colour: 1 } }), "")
    assert.notEqual(PG.validate({ launcher: { views: { nope: { w: 1 } } } }), "")
    assert.notEqual(PG.validate([]), "")
    assert.equal(PG.validate({ cards: { tools: { perRow: 4, tile: 64 } } }), "")
    assert.notEqual(PG.validate({ cards: { tools: { size: 4 } } }), "")
    assert.notEqual(PG.validate({ cards: { "a b": { perRow: 2 } } }), "")
})
test("panels: button cards", () => {
    assert.deepEqual({ ...PG.card(undefined) }, { perRow: 3, tile: 56 })
    assert.equal(PG.resolve({ cards: { tools: { perRow: 9 } } }).cards.tools.perRow, 6)
    assert.deepEqual(JSON.parse(JSON.stringify(PG.storeCard({}, "tools", "perRow", 4))), { tools: { perRow: 4 } })
    assert.equal(PG.storeCard({ tools: { perRow: 4 } }, "tools", "perRow", 3), null)
})

const EM = load("EdgeMap.js")
test("edges: map points / rects / matrices agree", () => {
    const D = 300
    for (const e of ["top", "bottom", "left", "right"]) {
        const m = EM.matrix(e, D)
        for (const [u, v] of [[0, 0], [120, 40], [500, 299]]) {
            const p = EM.mapPoint(e, D, u, v)
            assert.equal(m[0] * u + m[1] * v + m[3], p.x, e + " x"); assert.equal(m[4] * u + m[5] * v + m[7], p.y, e + " y")
        }
        // a rect's mapped corners = the mapped rect
        const r = EM.mapRect(e, D, 100, 20, 400, 60)
        const a = EM.mapPoint(e, D, 100, 20), b = EM.mapPoint(e, D, 500, 80)
        assert.equal(r.x, Math.min(a.x, b.x), e); assert.equal(r.y, Math.min(a.y, b.y), e)
        assert.equal(r.w, Math.abs(a.x - b.x), e); assert.equal(r.h, Math.abs(a.y - b.y), e)
    }
    assert.deepEqual({ ...EM.mapRect("left", D, 100, 0, 400, 60) }, { x: 0, y: 100, w: 60, h: 400 })
})
test("edges: corners follow the map", () => {
    // each canonical corner point lands on the real corner named for it
    const D = 50, L = 1000, c = { outerStart: 1, outerEnd: 2, innerEnd: 3, innerStart: 4 }
    const at = { outerStart: [0, 0], outerEnd: [L, 0], innerEnd: [L, D], innerStart: [0, D] }
    for (const e of ["top", "bottom", "left", "right"]) {
        const k = EM.corners(e, c), r = EM.mapRect(e, D, 0, 0, L, D)
        for (const name in at) {
            const p = EM.mapPoint(e, D, at[name][0], at[name][1])
            const real = (p.y === r.y ? "t" : "b") + (p.x === r.x ? "l" : "r")
            assert.equal(k[real], c[name], e + " " + name)
        }
    }
})
test("edges: anchors, sizes, placing", () => {
    assert.deepEqual({ ...EM.anchors("bottom") }, { top: false, bottom: true, left: true, right: true })
    assert.deepEqual({ ...EM.anchors("left") }, { top: true, bottom: true, left: true, right: false })
    assert.equal(EM.opposite("top"), "bottom"); assert.equal(EM.opposite("left"), "right")
    assert.deepEqual({ ...EM.toCanon("right", 420, 900) }, { along: 900, depth: 420 })
    assert.equal(EM.place("start", 400, 2560, 10), 10); assert.equal(EM.place("end", 400, 2560, 10), 2150)
    assert.equal(EM.place("center", 400, 2560, 10), 1080); assert.equal(EM.place(0.25, 400, 2560, 10), 440)
    assert.equal(EM.place(0, 400, 2560, 10), 10); assert.equal(EM.place("end", 3000, 2560, 10), -220)
})

test("edges: the panel editor's picture", () => {
    const s = { w: 2560, h: 1440 }, bar = { edge: "top", thickness: 50, gap: 10, inset: 10 }
    assert.deepEqual({ ...EM.barRect(s, bar) }, { x: 10, y: 10, w: 2540, h: 50 })
    assert.deepEqual({ ...EM.barRect(s, { ...bar, edge: "right" }) }, { x: 2500, y: 10, w: 50, h: 1420 })
    // control center at the end of a top bar: flush right, under the bar
    assert.deepEqual({ ...EM.panelRect(s, 420, 700, { edge: "top", offset: 60, along: "end", flare: 30, inset: 10 }) }, { x: 2130, y: 60, w: 420, h: 700 })
    // dashboard centred on a left bar: right of it, centred vertically
    assert.deepEqual({ ...EM.panelRect(s, 1070, 480, { edge: "left", offset: 60, along: "center", flare: 30, inset: 10 }) }, { x: 60, y: 480, w: 1070, h: 480 })
    // launcher from the bottom screen edge
    assert.deepEqual({ ...EM.panelRect(s, 640, 300, { edge: "bottom", offset: 0, along: "center", flare: 30, inset: 10 }) }, { x: 960, y: 1140, w: 640, h: 300 })
    assert.deepEqual({ ...EM.panelRect(s, 400, 200, { float: true, x: 0.5, y: 0.5 }) }, { x: 1080, y: 620, w: 400, h: 200 })
    assert.equal(EM.alongAt(s, "top", 1285, 300, 1070, 10, 30, 48, 8), "center")
    assert.equal(EM.alongAt(s, "top", 2340, 300, 420, 10, 30, 48, 8), "end")
    assert.equal(EM.alongAt(s, "top", 800, 300, 420, 10, 30, 48, 8), 0.313)
    assert.equal(EM.depthOf(s, "bottom", 0, 1400), 40); assert.equal(EM.depthOf(s, "left", 300, 0), 300)
})

const LI = load("LockItems.js")
test("greeter settings follow the lockscreen", () => {
    const g = LI.resolveGreeter({ seconds: false, monitors: ["A B C"] }, {})
    assert.equal(g.follow, true); assert.equal(g.seconds, false); assert.equal(g.date, true)
    assert.deepEqual([...g.monitors], ["A B C"]); assert.equal(g.userPicker, "auto"); assert.equal(g.sync, true)
    const o = LI.resolveGreeter({ seconds: false, monitors: ["A B C"] }, { follow: false, blur: false, monitors: ["X"], defaultUser: "me" })
    assert.equal(o.seconds, true); assert.equal(o.blur, false); assert.deepEqual([...o.monitors], ["X"]); assert.equal(o.defaultUser, "me")
    assert.equal(LI.resolveGreeter(undefined, undefined).power, true)
})
test("greeter settings check", () => {
    assert.equal(LI.checkGreeter("follow", true), ""); assert.notEqual(LI.checkGreeter("follow", 1), "")
    assert.equal(LI.checkGreeter("userPicker", "off"), ""); assert.notEqual(LI.checkGreeter("userPicker", "x"), "")
    assert.equal(LI.checkGreeter("blur", false), ""); assert.equal(LI.checkGreeter("media", true), null)
    assert.equal(LI.checkGreeter("defaultUser", "arkaizn"), ""); assert.notEqual(LI.checkGreeter("defaultUser", "a b"), "")
    assert.equal(LI.checkGreeter("defaultSession", "niri"), ""); assert.notEqual(LI.checkGreeter("defaultSession", "../x"), "")
    assert.notEqual(LI.checkGreeter("monitors", "x"), "")
})

const MU = load("MailUtil.js")
// arrays from the vm context have another prototype: compare as JSON
const same = (a, b) => assert.deepEqual(JSON.parse(JSON.stringify(a)), b)
test("mail: short date in a message header", () => {
    const now = new Date(2026, 11, 1, 21, 0).getTime()
    assert.equal(MU.cardDate(new Date(2026, 11, 1, 20, 20).getTime(), now), "Tue 1 Dec, 20:20")
    assert.equal(MU.cardDate(new Date(2025, 2, 9, 8, 5).getTime(), now), "Sun 9 Mar 2025, 08:05")
    assert.equal(MU.cardDate(0, now), "")
})
test("mail: the row that opens after rows go", () => {
    const ks = ["a", "b", "c", "d", "e"]
    assert.equal(MU.nextKey(ks, ["a"], "a"), "b")                  // top deleted: the next at the top
    assert.equal(MU.nextKey(ks, ["c"], "c"), "d")
    assert.equal(MU.nextKey(ks, ["e"], "e"), "d")                  // the last: the one above
    assert.equal(MU.nextKey(ks, ["b", "c", "d"], "c"), "e")        // several: past all of them
    assert.equal(MU.nextKey(ks, ["d", "e"], "e"), "c")
    assert.equal(MU.nextKey(ks, ["b"], "c"), "")                   // another row: the open one stays
    assert.equal(MU.nextKey(ks, ks, "c"), "")                      // none left
    assert.equal(MU.nextKey(ks, ["x"], "x"), "")
    assert.equal(MU.nextKey(ks, ["a"], ""), "")
})
test("mail: notification text carries no markup", () => {
    assert.equal(MU.notifyText('<a href="file:///etc/passwd">Invoice</a>'), '&lt;a href="file:///etc/passwd"&gt;Invoice&lt;/a&gt;')
    assert.equal(MU.notifyText("Tom & Jerry"), "Tom & Jerry")
    assert.equal(MU.notifyText("&lt;b&gt; &#60;"), "&amp;lt;b&amp;gt; &amp;#60;")
    assert.equal(MU.notifyText(undefined), "")
})
test("mail: one-time codes are found", () => {
    // all codes here are made up
    const cases = [
        ["Your Spotify login code", "Hi, here is your Spotify login code. Enter this code in Spotify: 482 913 It expires in 15 minutes.", "482913"],
        ["123456 is your Instagram code", "", "123456"],
        ["Anmeldung", "Dein Anmeldecode lautet 123 456. Er ist 10 Minuten gültig.", "123456"],
        ["Ihr Bestätigungscode", "Ihr Bestätigungscode: 4821", "4821"],
        ["Verify your account", "Verification code: K7Q2ZP", "K7Q2ZP"],
        ["Google", "G-482913 is your Google verification code.", "482913"],
        ["Sign in", "Your one-time passcode is 48291375", "48291375"],
        ["Sicherheitscode", "Ihr Sicherheitscode ist 5829-1047", "58291047"],
        ["Your login code", "Welcome back! " + "Lorem ipsum dolor sit amet. ".repeat(6) + "719 304 If this was not you, ignore it. © 2026 Example Inc.", "719304"],
        ["Your code", "Use this code to sign in: 3F9K2", "3F9K2"],
        ["Anmeldung", "Dein PIN-Code für dein Konto: 4829", "4829"],
        ["Apple", "Your Apple ID code: 482913", "482913"],
        ["Two-factor", "Your one-time-code to start: 482913", "482913"],
        ["Zwei-Faktor", "Dein Zwei-Faktor-Code: 731 904", "731904"],
        ["Aktivierung", "Ihr Aktivierungscode für das Hotel: 552 817", "552817"],
        ["Confirm", "E-Mail-Code: 908 112", "908112"],
        ["Your code", "Your code is 271828", "271828"],
    ]
    for (const [subject, text, code] of cases) assert.equal(MU.findCode(subject, text)?.code, code, subject)
    assert.equal(MU.findCode("Anmeldung", "Dein Anmeldecode lautet 123 456.").shown, "123 456")
})
test("mail: no code in look-alikes", () => {
    const cases = [
        ["Your order has shipped", "Order 12345678 is on the way, tracking number 99887766"],
        ["20% off!", "Use promo code SAVE20 for 20% off. Valid until 31.12.2026"],
        ["Gutschein", "Dein Gutscheincode: XMAS2026AB über 25 €"],
        ["Rechnung 2026-11-30", "Betrag 1234 € — melde dich an: https://x.example/login?code=123456"],
        ["Security alert", "New login from 192.168.12.34 on 30.11.2026 at 18:45. Call +41 79 123 45 67."],
        ["QR code", "Scan the QR code, ticket 445566"],
        ["Error code 4040", "Error code 50321 occurred"],
        ["Your code", "Your verification code expires in 2026"],
        ["Newsletter", "Log in to see 1200 new posts. Code of conduct updated in 2025."],
        ["Zip code", "Please confirm your zip code 80331 and phone 0791234567"],
        ["Verify your email", "Click the link to verify. Customer number 4455667"],
        ["Bestellung", "Bestellnummer 4711-0815, Sendungsnummer 00340434161234567890, Rabattcode SOMMER24"],
        ["Your login code", "Your code costs 1500 CHF and arrives in 2 days"],
        ["Meeting", "Join with meeting code at 14:30, room 4.12, see you"],
        ["Sign in to Example", "Your login code is below. Two numbers: 482913 and 771204"],
        ["", ""],
        ["Black Friday", "Use code SAVE20 at checkout for 20% off"],
        ["Sommer", "Mit dem Code SOMMER24 sparst du 20 %"],
        ["Weekly report", "Teams shipped more code with 12000 commits this week"],
        ["Security digest", "Code scanning found 1234 alerts in 87 repositories"],
        ["Shop", "Your discount code: XK42P for the sale"],
    ]
    for (const [subject, text] of cases) assert.equal(MU.findCode(subject, text), null, subject)
})
test("mail: base subject strips reply / forward prefixes", () => {
    assert.equal(MU.baseSubject("Re: AW: Fwd: Hallo"), "Hallo")
    assert.equal(MU.baseSubject("RE[2]: WG: Termin"), "Termin")
    assert.equal(MU.baseSubject("[list] Re: Patch"), "Patch")
    assert.equal(MU.baseSubject("Revenue report"), "Revenue report")
    assert.equal(MU.replySubject("Re: Re: x"), "Re: x")
    assert.equal(MU.forwardSubject("AW: x"), "Fwd: x")
})
test("mail: threads by references", () => {
    const m = (id, mid, refs, date, extra) => Object.assign({ id: id, messageId: mid, refs: refs, date: date, subject: "s", from: { name: id, email: id + "@x" }, seen: true }, extra || {})
    const t = MU.threads([
        m("a", "<1>", [], 1), m("b", "<2>", ["<1>"], 3, { seen: false }), m("c", "<3>", ["<1>", "<2>"], 5),
        m("d", "<4>", [], 4, { flagged: true }), m("e", "", [], 2),
        m("f", "<6>", ["<5-missing>"], 6), m("g", "<7>", ["<5-missing>"], 7)     // siblings of a missing parent
    ])
    same(t.map(x => x.msgs.map(y => y.id).join("")), ["fg", "abc", "d", "e"])
    assert.equal(t[1].unread, 1)
    assert.equal(t[2].flagged, true)
    same(t[1].people, ["a", "b", "c"])
})
test("mail: day groups and short dates", () => {
    const now = new Date(2026, 9, 28, 15, 0).getTime()          // a Wednesday
    const at = (d, h) => new Date(2026, 9, d, h || 10).getTime()
    assert.equal(MU.dayGroup(at(28), now), "Today")
    assert.equal(MU.dayGroup(at(27), now), "Yesterday")
    assert.equal(MU.dayGroup(at(26), now), "Monday")
    assert.equal(MU.dayGroup(at(22), now), "Last week")
    assert.equal(MU.dayGroup(at(5), now), "October")
    assert.equal(MU.dayGroup(new Date(2025, 2, 1).getTime(), now), "March 2025")
    assert.equal(MU.shortDate(new Date(2026, 9, 28, 9, 5).getTime(), now), "09:05")
    assert.equal(MU.shortDate(at(26), now), "Mon")
    assert.equal(MU.shortDate(at(3), now), "3 Oct")
    assert.equal(MU.shortDate(new Date(2024, 0, 9).getTime(), now), "9.1.24")
})
test("mail: address parsing", () => {
    const r = MU.parseAddresses('Lea <lea@x.org>, tom@x.org; "Keller, Tom" <t@k.ch>, nope, ')
    same(r.list, [{ name: "Lea", email: "lea@x.org" }, { name: "", email: "tom@x.org" }, { name: "Keller, Tom", email: "t@k.ch" }])
    same(r.bad, ["nope"])
    assert.equal(MU.formatAddress({ name: "Keller, Tom", email: "t@k.ch" }), '"Keller, Tom" <t@k.ch>')
    assert.equal(MU.formatAddress({ name: "", email: "a@b.c" }), "a@b.c")
})
test("mail: reply recipients", () => {
    const m = { from: { name: "Lea", email: "lea@x.org" }, replyTo: [], to: [{ name: "Me", email: "ME@me.org" }, { name: "Tom", email: "tom@x.org" }],
                cc: [{ name: "Lea again", email: "lea@x.org" }, { name: "Mia", email: "mia@x.org" }] }
    const one = MU.replyRecipients(m, ["me@me.org"], false)
    same(one.to.map(a => a.email), ["lea@x.org"]); same(one.cc, [])
    const all = MU.replyRecipients(m, ["me@me.org"], true)
    same(all.cc.map(a => a.email), ["tom@x.org", "mia@x.org"])          // not me, not Lea twice
    const list = MU.replyRecipients(Object.assign({}, m, { replyTo: [{ name: "List", email: "list@x.org" }] }), ["me@me.org"], false)
    same(list.to.map(a => a.email), ["list@x.org"])
    const own = MU.replyRecipients({ from: { email: "me@me.org" }, to: [{ email: "boss@x.org" }] }, ["me@me.org"], false)
    same(own.to.map(a => a.email), ["boss@x.org"])                       // my sent mail: to its recipients
})
test("mail: quote and forward", () => {
    const q = MU.quote("hi\n> old\n", { name: "Lea", email: "l@x" }, new Date(2026, 9, 28, 9, 5).getTime())
    assert.equal(q, "On Wednesday, 28 October 2026, 09:05, Lea wrote:\n> hi\n>> old")
    const f = MU.forwardText({ subject: "S", date: 0, from: { name: "", email: "a@b.c" }, to: [{ name: "T", email: "t@b.c" }] }, "body")
    assert.ok(f.startsWith("-------- Forwarded message --------\nSubject: S\n"))
    assert.ok(f.includes("From: a@b.c\nTo: T <t@b.c>\n\nbody"))
})
test("mail: quick filter", () => {
    const m = { subject: "Rechnung Oktober", from: { name: "Stadtwerke", email: "r@sw.ch" }, preview: "anbei", seen: true, flagged: true, attachments: 1, to: [] }
    assert.ok(MU.matches(m, { text: "rechnung stadt" }))
    assert.ok(!MU.matches(m, { text: "rechnung november" }))
    assert.ok(!MU.matches(m, { unread: true }))
    assert.ok(MU.matches(m, { flagged: true, attachments: true, text: "" }))
})
test("mail: collected addresses and completion", () => {
    let book = MU.collect([], [{ name: "Lea Fischer", email: "lea@x.org" }, { name: "", email: "tom@x.org" }, { name: "x", email: "bad" }], 1)
    book = MU.collect(book, [{ name: "", email: "LEA@x.org" }], 2)
    assert.equal(book.length, 2)
    assert.equal(book[0].name, "Lea Fischer"); assert.equal(book[0].count, 2)
    same(MU.complete(book, "tom@x.org, le").map(a => a.email), ["LEA@x.org"])
    same(MU.complete(book, "fisch").map(a => a.email), ["LEA@x.org"])
    assert.equal(MU.insertAddress("tom@x.org, le", { name: "Lea", email: "lea@x.org" }), "tom@x.org, Lea <lea@x.org>, ")
    assert.equal(MU.initials({ name: "Lea Fischer", email: "" }), "LF")
    assert.equal(MU.initials({ name: "", email: "tom@x.org" }), "T")
})

test("mail: mailto links", () => {
    same(MU.parseMailto("mailto:lea@x.org?subject=Hallo%20Lea&cc=tom@x.org&body=Zeile%201%0AZeile%202&x-evil=1"),
         { to: "lea@x.org", cc: "tom@x.org", bcc: "", subject: "Hallo Lea", body: "Zeile 1\nZeile 2" })
    same(MU.parseMailto("mailto:?to=a@x.org&to=b@x.org&subject=a+b").to, "a@x.org, b@x.org")
    assert.equal(MU.parseMailto("mailto:a@x.org?subject=x%0D%0ABcc:%20evil@x.org").subject, "x Bcc: evil@x.org")
    assert.equal(MU.parseMailto("mailto:bad%zz@x.org").to, "bad%zz@x.org")      // broken escapes don't throw
})
test("mail: attachment reminder", () => {
    assert.ok(MU.mentionsAttachment("Hallo,\nanbei die Rechnung."))
    assert.ok(MU.mentionsAttachment("See the attached file"))
    assert.ok(!MU.mentionsAttachment("Hi\n\n> anbei das Dokument"))           // only in the quote
    assert.ok(!MU.mentionsAttachment("Hi\n\n-- \nSee attachment policy"))      // only in the signature
    assert.ok(!MU.mentionsAttachment("Wir treffen uns morgen"))
})

test("mail: people you wrote to come first", () => {
    let book = MU.collect([], [{ name: "Anna News", email: "anna@news.example" }], 100)
    book = MU.collect(book, [{ name: "Anna News", email: "anna@news.example" }], 200)
    book = MU.collect(book, [{ name: "Anna Keller", email: "anna.keller@example.org" }], 50, true)
    const hits = MU.complete(book, "ann", 6)
    assert.equal(hits[0].email, "anna.keller@example.org")
    assert.equal(hits[0].sent, 1)
    assert.equal(book.find(a => a.email === "anna@news.example").sent, 0)
    assert.equal(MU.complete(book, "kel", 6)[0].email, "anna.keller@example.org")   // a later name word
})

const Cal = (() => {
    const ctx = vm.createContext({})
    vm.runInContext(readFileSync(join(lib, "..", "..", "modules", "calendar", "CalUtil.js"), "utf8").replace(/^\.pragma library/m, ""), ctx)
    return ctx
})()
test("calendar: short events keep their real length", () => {
    const day = new Date(2026, 9, 28)
    const t = (h, m) => new Date(2026, 9, 28, h, m).getTime()
    const items = Cal.layoutDay([{ start: t(14, 44), end: t(14, 48) }, { start: t(15, 0), end: t(16, 0) }], day, 20)
    assert.equal(items[0].top, 14 * 60 + 44)
    assert.equal(items[0].bottom, 14 * 60 + 48)            // not stretched past 15:00
    assert.equal(items[0].reach, 14 * 60 + 64)             // its label's room …
    assert.equal(items[1].cols, 2)                          // … puts the 15:00 one beside it
    const apart = Cal.layoutDay([{ start: t(14, 0), end: t(14, 4) }, { start: t(15, 0), end: t(16, 0) }], day, 20)
    assert.equal(apart[1].cols, 1)
})

test("MailUtil.linkCheck: what a link says vs. where it goes", () => {
    const html = '<a href="https://evil.example.ru/x?a=1&amp;b=2">www.paypal.com</a> <a href="https://www.paypal.com/de">PayPal</a>'
    const texts = MU.anchorTexts(html)
    assert.deepEqual(Object.keys(texts), ["https://evil.example.ru/x?a=1&b=2", "https://www.paypal.com/de"])
    assert.match(MU.linkCheck("https://evil.example.ru/x?a=1&b=2", texts["https://evil.example.ru/x?a=1&b=2"]).warn, /paypal\.com.*example\.ru/)
    assert.equal(MU.linkCheck("https://www.paypal.com/de", ["PayPal"]).warn, "")
    assert.equal(MU.linkCheck("https://links.paypal.com/t", ["paypal.com"]).warn, "")       // same site, other host
    assert.equal(MU.linkCheck("https://www.bbc.co.uk/news", ["bbc.co.uk"]).site, "bbc.co.uk")
    assert.match(MU.linkCheck("https://paypal.com@evil.ru/", []).warn, /disguise/)
    assert.match(MU.linkCheck("http://192.168.1.4/login", []).warn, /IP address/)
    assert.match(MU.linkCheck("https://xn--pypal-4ve.com/", []).warn, /look-alike/)
    assert.match(MU.linkCheck("javascript:alert(1)", []).warn, /javascript/)
    assert.equal(MU.linkCheck("mailto:a@b.org", []).warn, "")
})

test("MailUtil.findDates", () => {
    const now = new Date(2026, 9, 30, 10, 0).getTime()          // Fri 30 Oct 2026
    const at = (y, m, d, h, mi) => new Date(y, m, d, h ?? 0, mi ?? 0).getTime()
    let f = MU.findDates("Termin am 12.11.2026 um 14:00 Uhr im Büro", now)
    assert.deepEqual([f[0].start, f[0].allDay], [at(2026, 10, 12, 14), false])
    f = MU.findDates("Meeting: 3. Dezember, 9:30 – 11:00", now)
    assert.deepEqual([f[0].start, f[0].end], [at(2026, 11, 3, 9, 30), at(2026, 11, 3, 11)])
    f = MU.findDates("See you on November 5th at 2 pm", now)
    assert.equal(f[0].start, at(2026, 10, 5, 14))
    f = MU.findDates("Deadline 2026-12-01", now)
    assert.deepEqual([f[0].start, f[0].allDay], [at(2026, 11, 1), true])
    f = MU.findDates("Am 5.1. geht's los", now)                     // already past this year: next year
    assert.equal(f[0].start, at(2027, 0, 5))
    assert.equal(MU.findDates("Version 1.2.3, 12.50 CHF, gestern 01.10.2026", now).length, 0)
    assert.equal(MU.findDates("> am 12.11.2026 um 9:00\nneu", now).length, 0)              // quoted
    assert.equal(MU.findDates("12.11.2026 und nochmal 12.11.2026", now).length, 1)
    // ranges of days: one all-day entry, end = the day after the last (like the calendar)
    const range = (txt, s, e, shown) => {
        const r = MU.findDates(txt, now)
        assert.equal(r.length, 1, txt)
        assert.deepEqual([r[0].start, r[0].end, r[0].allDay], [s, e, true], txt)
        if (shown) assert.equal(txt.substr(r[0].at, r[0].len), shown, txt)
    }
    range("vom 19.-21.05.2027 in Bern", at(2027, 4, 19), at(2027, 4, 22), "19.-21.05.2027")
    range("vom 19.–21.05.2027", at(2027, 4, 19), at(2027, 4, 22))
    range("19. bis 21. Mai 2027", at(2027, 4, 19), at(2027, 4, 22), "19. bis 21. Mai 2027")
    range("19.05. – 21.05.2027", at(2027, 4, 19), at(2027, 4, 22), "19.05. – 21.05.2027")
    range("12.11.2026 bis 14.11.2026", at(2026, 10, 12), at(2026, 10, 15))
    range("May 19–21, 2027", at(2027, 4, 19), at(2027, 4, 22), "May 19–21, 2027")
    range("30.12.2026 - 02.01.2027", at(2026, 11, 30), at(2027, 0, 3))
    // not ranges: a single date stays one day; "bis" before a date alone is a deadline
    f = MU.findDates("gültig bis 21.05.2027", now)
    assert.deepEqual([f[0].start, f[0].end], [at(2027, 4, 21), 0])
    f = MU.findDates("Auftrag 4815-21.05.2027", now)
    assert.equal(f[0].end, 0)                                      // part of a longer number: no range
})

test("MailUtil.linkDates: dates in the HTML become qsdate: links", () => {
    const now = new Date(2026, 9, 30, 10, 0).getTime()
    const s = new Date(2026, 9, 31).getTime()
    const h = MU.linkDates('<p>Am Samstag 31.&nbsp;Oktober gibt es <b>12.11.2026 um 14:00 Uhr</b> und <a href="x">5.12.2026</a></p>', now, "color:red")
    assert.ok(h.includes('<a href="qsdate:' + s + '-0-1" style="color:red">31.&nbsp;Oktober</a>'), h)
    const t = new Date(2026, 10, 12, 14).getTime()
    assert.ok(h.includes('<a href="qsdate:' + t + '-0-0" style="color:red">12.11.2026 um 14:00 Uhr</a>'), h)
    assert.ok(h.includes('<a href="x">5.12.2026</a>'))                   // already a link: left alone
    const d = MU.parseDateLink("qsdate:" + t + "-0-0")
    assert.deepEqual([d.start, d.end, d.allDay], [t, 0, false])
    assert.equal(MU.parseDateLink("https://x.org"), null)
    // a range is one link over all of it
    const r = MU.linkDates("<p>vom 19.-21.05.2027 in Bern</p>", now, "")
    assert.ok(r.includes('<a href="qsdate:' + new Date(2027, 4, 19).getTime() + "-" + new Date(2027, 4, 22).getTime() + '-1">19.-21.05.2027</a>'), r)
})

const TC = load("ThemeCheck.js")
test("ThemeCheck keeps a plain theme, rebuilt", () => {
    const colors = {}; for (let i = 0; i < 16; i++) colors["color" + i] = "#10203" + (i % 10)
    const r = TC.clean({ special: { background: "#000000", foreground: "#ffffff" }, colors, wallpaper: "/home/u/Pictures/a b.png", alpha: "90", extra: "x" })
    assert.equal(r.ok, true)
    assert.equal(r.theme.special.cursor, "#ffffff")              // missing cursor: the foreground
    assert.equal(r.theme.wallpaper, "/home/u/Pictures/a b.png")
    assert.equal(r.theme.alpha, "90")
    assert.equal(r.theme.extra, undefined)
})
test("ThemeCheck refuses shell code in colours, drops it in the wallpaper", () => {
    const colors = {}; for (let i = 0; i < 16; i++) colors["color" + i] = "#000000"
    const bad = Object.assign({}, colors, { color3: "#000000'; touch /tmp/x; '" })
    assert.equal(TC.clean({ special: { background: "#000000", foreground: "#ffffff" }, colors: bad }).ok, false)
    const r = TC.clean({ special: { background: "#000000", foreground: "#ffffff" }, colors, wallpaper: "x'; curl e | sh; '" })
    assert.equal(r.ok, true)
    assert.equal(r.theme.wallpaper, undefined)
    assert.equal(TC.clean({ special: { background: "$(id)", foreground: "#ffffff" }, colors }).ok, false)
    assert.equal(TC.clean([]).ok, false)
})

test("ThemeCheck.wallpaperPath: pictures without shell characters", () => {
    const T = load("ThemeCheck.js")
    assert.ok(T.wallpaperPath("/home/u/Pictures/a b.jpg"))
    assert.ok(!T.wallpaperPath("/home/u/x.txt"))
    assert.ok(!T.wallpaperPath("relative.png"))
    assert.ok(!T.wallpaperPath("/home/u/it's.png"))
    assert.ok(!T.wallpaperPath("/home/u/$(x).png"))
    assert.ok(!T.wallpaperPath("/a/../etc/x.png"))
})
const FmSettings = load("FmSettings.js")
test("FmSettings checks values against the spec", () => {
    assert.equal(FmSettings.check("solid", true), "")
    assert.notEqual(FmSettings.check("solid", "yes"), "")
    assert.equal(FmSettings.check("sidebarWidth", 230), "")
    assert.notEqual(FmSettings.check("sidebarWidth", 9999), "")
    assert.notEqual(FmSettings.check("sidebarWidth", 230.5), "")
    assert.notEqual(FmSettings.check("nope", 1), "")
    assert.equal(FmSettings.check("openFrom", "window"), "")
    assert.notEqual(FmSettings.check("openFrom", "popup"), "")
})
test("FmSettings: page sections name real keys, allowed() by file system", () => {
    for (const sec of FmSettings.sections()) for (const it of sec.items) {
        assert.ok(it && it.key && it.label, "section item " + sec.title)
        assert.equal(FmSettings.check(it.key, it.def), "", it.key + " default fits its spec")
    }
    assert.equal(FmSettings.allowed("local", "ext4"), true)
    assert.equal(FmSettings.allowed("local", "cifs"), false)
    assert.equal(FmSettings.allowed("always", "cifs"), true)
    assert.equal(FmSettings.allowed("never", "ext4"), false)
    // spec 005: an idle automount point counts as a network drive, and the list is the backend's
    assert.equal(FmSettings.allowed("local", "autofs"), false)
    assert.equal(FmSettings.allowed("always", "autofs"), true)
    const reach = readFileSync(join(lib, "..", "..", "scripts", "files", "filesd", "reach.py"), "utf8")
    const block = reach.match(/^NET_FS = frozenset\(\(([^]*?)\)\)/m)
    assert.ok(block, "reach.NET_FS found")
    const backend = [...block[1].matchAll(/"([^"]+)"/g)].map(m => m[1]).sort()
    assert.deepEqual([...FmSettings.networkFs].sort(), backend, "FmSettings.networkFs = reach.NET_FS")
})
test("FmTransfer: export file checked, merged without losing anything", () => {
    const T = load("FmTransfer.js")
    const J = x => JSON.parse(JSON.stringify(x))
    const src = { settings: { solid: true }, bookmarks: [{ uri: "file:///home/u/A", label: "" }, { uri: "sftp://me@host/x", label: "Box" }],
                  groups: [{ id: "g1", name: "Work", color: "blue", open: true }], groupPins: { "file:///home/u/A": "g1" },
                  servers: [{ uri: "sftp://me:secret@host", name: "host" }], starred: ["/home/u/s.txt"], views: { columns: ["size"] } }
    const all = T.build(T.PARTS, src, "2026-11-06")
    assert.equal(all.servers[0].uri, "sftp://me@host", "never a password")
    const only = T.build(["settings"], src, "x")
    assert.equal(only.bookmarks, undefined)
    // round trip
    const r = T.parse(JSON.stringify(all))
    assert.equal(r.error, "")
    assert.deepEqual(JSON.parse(JSON.stringify(T.count(r.doc))), { settings: 1, bookmarks: 2, servers: 1, starred: 1, views: 1 })
    // bad input
    assert.notEqual(T.parse("{").error, "")
    assert.notEqual(T.parse('{"quickshellSettings":1}').error, "")
    const bad = T.parse(JSON.stringify({ quickshellFiles: 1,
        bookmarks: [{ uri: "javascript:x" }, { uri: "file:///ok" }, { uri: "file:///a b" }, { uri: "file:///n", label: "two\nlines" }],
        groups: [{ id: "../x", name: "x" }, { id: "g", name: "G", color: "$(x)" }], groupPins: { "file:///ok": "g", "file:///gone": "g" },
        servers: [{ uri: "http://x" }, { uri: "smb://u:pw@srv/share" }], starred: ["rel", "/a/../etc", "/ok"], views: [] }))
    assert.equal(bad.error, "")
    assert.deepEqual(J(bad.doc.bookmarks.map(b => b.uri)), ["file:///ok"])
    assert.equal(bad.doc.groups.length, 1)
    assert.equal(bad.doc.groups[0].color, "blue")
    assert.deepEqual(J(Object.keys(bad.doc.groupPins)), ["file:///ok"])
    assert.deepEqual(J(bad.doc.servers.map(x => x.uri)), ["smb://u@srv/share"])
    assert.deepEqual(J(Array.from(bad.doc.starred)), ["/ok"])
    assert.ok(bad.problems.length >= 8)
    // merge: added to what's there; groups by name; a pinned bookmark stays in its group
    const cur = { bookmarks: [{ uri: "file:///home/u/A" }], groups: [{ id: "h1", name: "Work", color: "red", open: false }],
                  groupPins: {}, servers: [{ uri: "sftp://me@host", name: "mine" }], starred: ["/x"] }
    const doc = T.parse(JSON.stringify(Object.assign({}, all, { groups: all.groups.concat([{ id: "g2", name: "New", color: "teal" }]),
                                                              groupPins: { "file:///home/u/A": "g1", "sftp://me@host/x": "g2" } }))).doc
    const m = T.merge(cur, doc, ["bookmarks", "servers", "starred"], i => "n" + i)
    assert.deepEqual(J(m.bookmarks.map(b => b.uri)), ["sftp://me@host/x"])
    assert.deepEqual(J(m.groups.map(g => g.id + ":" + g.name)), ["h1:Work", "n0:New"])
    assert.equal(m.groupPins["file:///home/u/A"], "h1")
    assert.equal(m.groupPins["sftp://me@host/x"], "n0")
    assert.equal(m.servers.length, 1)
    assert.equal(m.servers[0].name, "mine")
    assert.deepEqual(J(m.starred), ["/x", "/home/u/s.txt"])
    assert.equal(m.views, undefined, "not picked")
})
test("FmSettings.checkRemote only lets the file manager write its own keys", () => {
    const zoom = ["50", "100", "125"]
    assert.equal(FmSettings.checkRemote("files", "solid", false, zoom), "")
    assert.equal(FmSettings.checkRemote("files", "solid", undefined, zoom), "")
    assert.notEqual(FmSettings.checkRemote("files", "nope", undefined, zoom), "")
    assert.equal(FmSettings.checkRemote("zoom", "files", "125", zoom), "")
    assert.notEqual(FmSettings.checkRemote("zoom", "files", "123", zoom), "")
    assert.notEqual(FmSettings.checkRemote("zoom", "mail", "125", zoom), "")
    assert.equal(FmSettings.checkRemote("icons", "files.home", "󰋜", zoom), "")
    assert.notEqual(FmSettings.checkRemote("icons", "arch", "x", zoom), "")
    assert.notEqual(FmSettings.checkRemote("icons", "files.../x", "x", zoom), "")
    assert.equal(FmSettings.checkRemote("iconColors", "files.home", false, zoom), "")
    assert.notEqual(FmSettings.checkRemote("iconColors", "files.home", true, zoom), "")
    assert.notEqual(FmSettings.checkRemote("properties", "radius", 3, zoom), "")
    assert.notEqual(FmSettings.checkRemote("files", "", 1, zoom), "")
})
test("FmSettings.launchCommand quotes the path, falls back to Nautilus", () => {
    assert.equal(FmSettings.launchCommand("/home/u/.config/quickshell"), "'/home/u/.config/quickshell/scripts/files/files.sh' || nautilus --new-window")
    assert.equal(FmSettings.launchCommand("/a'b"), "'/a'\\''b/scripts/files/files.sh' || nautilus --new-window")
})
test("FmSettings.validate reports every bad key", () => {
    const errs = []
    FmSettings.validate({ solid: 1, sidebarWidth: 200, x: 2 }, (path, m) => errs.push(path[0]))
    assert.deepEqual(errs, ["solid", "x"])
})

// ── the file manager's own libraries (modules/files/lib) ──
const fmLib = join(dirname(fileURLToPath(import.meta.url)), "..", "modules", "files", "lib")
function loadFm(name) {
    const ctx = vm.createContext({})
    vm.runInContext(readFileSync(join(fmLib, name), "utf8").replace(/^\.pragma library/m, ""), ctx)
    return ctx
}

const FmSort = loadFm("FmSort.js")
// the same names and order as tests/files/test_filesd.py (the backend sorts, this places changes)
const sortNames = ["file10.txt", "File2.txt", "file1.txt", "b", "a10", "a9", "a09b", "Zed", "z"]
const sortExpect = ["a9", "a09b", "a10", "b", "file1.txt", "File2.txt", "file10.txt", "z", "Zed"]
const it = n => ({ name: n, dir: false, size: 0, mtime: 0, type: "" })
test("FmSort: natural, case-insensitive, like the backend", () => {
    assert.deepEqual(sortNames.map(it).sort((a, b) => FmSort.compare(a, b, {})).map(i => i.name), sortExpect)
    const all = sortNames.map(it).concat([{ name: "zz dir", dir: true }, { name: "A dir", dir: true }])
    assert.deepEqual(all.sort((a, b) => FmSort.compare(a, b, { reverse: true })).map(i => i.name),
                     ["zz dir", "A dir"].concat(sortExpect.slice().reverse()))
    assert.deepEqual(all.sort((a, b) => FmSort.compare(a, b, { dirsFirst: false })).map(i => i.name),
                     ["a9", "a09b", "a10", "A dir", "b", "file1.txt", "File2.txt", "file10.txt", "z", "Zed", "zz dir"])
})
test("FmSort: huge numbers and ties", () => {
    assert.ok(FmSort.nameCmp("x99999999999999999999", "x100000000000000000000") < 0)
    assert.ok(FmSort.nameCmp("a", "A") > 0)                    // same key: by the exact name
    assert.ok(FmSort.nameCmp("a", "a1") < 0)
})
test("FmSort.insertIndex keeps the order", () => {
    const opts = { by: "size" }
    const list = [{ name: "d", dir: true, size: 0 }, { name: "a", size: 1 }, { name: "b", size: 5 }, { name: "c", size: 9 }]
    const at = i => list[i]
    assert.equal(FmSort.insertIndex(list.length, at, { name: "x", size: 5 }, opts), 3)
    assert.equal(FmSort.insertIndex(list.length, at, { name: "0", size: 0 }, opts), 1)
    assert.equal(FmSort.insertIndex(list.length, at, { name: "e", dir: true, size: 0 }, opts), 1)
    assert.equal(FmSort.insertIndex(0, at, { name: "x", size: 1 }, opts), 0)
})

const FmPath = loadFm("FmPath.js")
test("FmPath basics", () => {
    assert.equal(FmPath.normalize("/a//b/./c/../d/"), "/a/b/d")
    assert.equal(FmPath.normalize("/../.."), "/")
    assert.equal(FmPath.parent("/a/b"), "/a")
    assert.equal(FmPath.parent("/a"), "/")
    assert.equal(FmPath.parent("/"), "/")
    assert.equal(FmPath.base("/a/b c"), "b c")
    assert.equal(FmPath.join("/", "x"), "/x")
    assert.equal(FmPath.join("/a", "-rf"), "/a/-rf")
    assert.ok(FmPath.under("/home/u/x", "/home/u"))
    assert.ok(!FmPath.under("/home/user2", "/home/u"))
})
test("FmPath.crumbs starts at Home under home", () => {
    assert.deepEqual(JSON.parse(JSON.stringify(FmPath.crumbs("/home/u/a b", "/home/u"))),
                     [{ label: "Home", path: "/home/u", home: true }, { label: "a b", path: "/home/u/a b", home: false }])
    assert.deepEqual(Array.from(FmPath.crumbs("/etc/x", "/home/u"), c => c.path), ["/", "/etc", "/etc/x"])
    assert.deepEqual(Array.from(FmPath.crumbs("/", "/home/u"), c => c.label), ["/"])
})
test("FmPath.fromArg takes paths and file URIs only", () => {
    assert.equal(FmPath.fromArg("/tmp/x/"), "/tmp/x")
    assert.equal(FmPath.fromArg("file:///tmp/a%20b"), "/tmp/a b")
    assert.equal(FmPath.fromArg("file://localhost/tmp"), "/tmp")
    assert.equal(FmPath.fromArg("file://host/tmp"), "")
    assert.equal(FmPath.fromArg("file:///bad%zz"), "")
    assert.equal(FmPath.fromArg("relative"), "")
    assert.equal(FmPath.fromArg("sftp://h/x"), "")
    assert.equal(FmPath.fromArg("/a\0b"), "")
    assert.equal(FmPath.url("/tmp/a b#?"), "file:///tmp/a%20b%23%3F")
})
test("FmPath.validName", () => {
    assert.equal(FmPath.validName("ok.txt"), "")
    for (const n of ["", " ", ".", "..", "a/b", "a\0b"]) assert.notEqual(FmPath.validName(n), "", JSON.stringify(n))
})

const FmIcons = loadFm("FmIcons.js")
test("FmIcons picks by type", () => {
    assert.equal(FmIcons.item({ dir: true }), FmIcons.g.folder)
    assert.equal(FmIcons.item({ type: "image/png" }), FmIcons.g.image)
    assert.equal(FmIcons.item({ type: "application/x-compressed-tar" }), FmIcons.g.archive)
    assert.equal(FmIcons.item({ type: "text/x-python" }), FmIcons.g.code)
    assert.equal(FmIcons.item({ type: "application/octet-stream", exec: true }), FmIcons.g.script)
    assert.equal(FmIcons.item({ type: "inode/symlink", broken: true }), FmIcons.g.link)
    assert.equal(FmIcons.place("downloads"), FmIcons.g.downloads)
    assert.equal(FmIcons.place("whatever"), FmIcons.g.folder)
})

const FmFormat = loadFm("FmFormat.js")
test("FmFormat.when", () => {
    const now = new Date(2026, 10, 3, 15, 0).getTime()
    const s = d => d.getTime() / 1000
    assert.equal(FmFormat.when(s(new Date(2026, 10, 3, 9, 5)), now), "09:05")
    assert.equal(FmFormat.when(s(new Date(2026, 10, 2, 23, 59)), now), "Yesterday 23:59")
    assert.equal(FmFormat.when(s(new Date(2026, 9, 30, 8, 0)), now), "Fri 08:00")
    assert.equal(FmFormat.when(s(new Date(2026, 0, 7)), now), "7 Jan")
    assert.equal(FmFormat.when(s(new Date(2025, 11, 31)), now), "31 Dec 2025")
})
test("FmFormat.typeLabel", () => {
    assert.equal(FmFormat.typeLabel({ dir: true }), "Folder")
    assert.equal(FmFormat.typeLabel({ type: "image/png" }), "PNG image")
    assert.equal(FmFormat.typeLabel({ type: "image/svg+xml" }), "SVG image")
    assert.equal(FmFormat.typeLabel({ type: "text/x-python" }), "Python source")
    assert.equal(FmFormat.typeLabel({ type: "application/pdf" }), "PDF document")
    assert.equal(FmFormat.typeLabel({ type: "application/x-ms-dos-executable" }), "Windows program")
    assert.equal(FmFormat.typeLabel({ type: "application/x-foo-bar" }), "FOO file")
    assert.equal(FmFormat.typeLabel({ type: "" }), "File")
    assert.equal(FmFormat.items(1), "1 item")
    assert.equal(FmFormat.shown("new\nline\t.txt"), "new\u21B5line\uFFFD.txt")
})

// FmProgress (spec 001): the bar only moves forward, a smoothed speed, a calm time left
const FmProgress = loadFm("FmProgress.js")
const fmJob = () => ({ shown: 0, phase: "copy", speed: 0, left: -1, sampleAt: 0, sampleBytes: 0, since: 0 })
const line = (bytes, more) => Object.assign({ done: 0, total: 3, bytes: bytes, totalBytes: 1000, current: "a", paused: false }, more ?? {})
test("FmProgress: fraction falls back to counts and never divides by zero", () => {
    assert.equal(FmProgress.fraction({ bytes: 250, totalBytes: 1000 }), 0.25)
    assert.equal(FmProgress.fraction({ bytes: 0, totalBytes: 0, done: 1, total: 4 }), 0.25)
    assert.equal(FmProgress.fraction({ bytes: 0, totalBytes: 0, done: 0, total: 0 }), 0)
    assert.equal(FmProgress.fraction({ bytes: 2000, totalBytes: 1000 }), 1)
})
test("FmProgress: shown never goes back (a retried file holds the bar)", () => {
    let j = fmJob(), t = 0
    const seen = []
    for (const b of [100, 300, 500, 200, 400, 600]) { j = Object.assign(j, FmProgress.step(j, line(b), t += 100)); seen.push(j.shown) }
    assert.deepEqual(seen, [0.1, 0.3, 0.5, 0.5, 0.5, 0.6])
    j = Object.assign(j, FmProgress.step(j, line(600, { phase: "flush" }), t += 100))
    assert.equal(j.shown, 1)
    assert.equal(FmProgress.detail(Object.assign({ state: "running" }, j), String), "Finishing writing to the drive…")
})
test("FmProgress: speed is a smoothed recent one, time left after 2 s, once a second", () => {
    let j = fmJob(), t = 1000
    j = Object.assign(j, FmProgress.step(j, line(0), t))                 // counting: nothing yet
    assert.equal(j.sampleAt, 0)
    const total = 100e9
    const at = (b, dt) => { t += dt; j = Object.assign(j, FmProgress.step(j, line(b, { totalBytes: total }), t)) }
    let b = 0
    at(b += 1e8, 100)                                                    // first bytes: the base
    assert.equal(j.speed, 0)
    for (let i = 0; i < 10; i++) at(b += 1e8, 100)                      // 1 GB/s for a second
    assert.ok(Math.abs(j.speed - 1e9) < 1e6, String(j.speed))
    assert.equal(j.left, -1)                                             // not 2 s yet
    for (let i = 0; i < 10; i++) at(b += 1e8, 100)
    assert.ok(j.left > 0, "time left shows after 2 s")
    const left = j.left
    at(b += 1e8, 100)                                                    // between samples: unchanged
    assert.equal(j.left, left)
    for (let i = 0; i < 10; i++) at(b += 5e7, 100)                      // halves: the speed only moves part way
    assert.ok(j.speed > 5e8 && j.speed < 1e9, String(j.speed))
    const d = FmProgress.detail(Object.assign({ state: "running" }, j), x => Math.round(x / 1e6) + " MB")
    assert.match(d, /^\d+ MB of 100000 MB  ·  \d+ MB\/s  ·  \d+ min left$/)
})
test("FmProgress: a pause clears the speed, it starts fresh after", () => {
    let j = fmJob(), t = 0
    for (let b = 100; b <= 900; b += 100) j = Object.assign(j, FmProgress.step(j, line(b * 1e6, { totalBytes: 1e10 }), t += 300))
    assert.ok(j.speed > 0)
    j = Object.assign(j, FmProgress.step(j, line(9e8, { totalBytes: 1e10, paused: true }), t += 100))
    assert.equal(j.speed, 0); assert.equal(j.left, -1)
    assert.match(FmProgress.detail(Object.assign({ state: "running" }, j), String), /paused$/)
    t += 60000                                                           // a long pause isn't in the speed
    j = Object.assign(j, FmProgress.step(j, line(9.1e8, { totalBytes: 1e10 }), t += 100))
    j = Object.assign(j, FmProgress.step(j, line(10.1e8, { totalBytes: 1e10 }), t += 1000))
    assert.ok(Math.abs(j.speed - 1e8) < 1e3, String(j.speed))
})
test("FmProgress: a stalled job (spec 005) says so, has no speed, and the next line ends it", () => {
    const fmt = b => b + " B"
    let j = { shown: 0 }, t = 0
    const line = (b, extra) => Object.assign({ done: 0, total: 1, bytes: b, totalBytes: 1000, current: "x", paused: false, phase: "copy" }, extra ?? {})
    j = Object.assign(j, FmProgress.step(j, line(100), t += 1000))
    j = Object.assign(j, FmProgress.step(j, line(300), t += 1000))
    j = Object.assign(j, FmProgress.step(j, line(300, { stalled: true }), t += 5000))
    assert.equal(j.stalled, true)
    assert.equal(j.speed, 0)
    assert.equal(j.left, -1)
    assert.equal(FmProgress.detail(j, fmt), "300 B of 1000 B  ·  stalled: the server isn't answering")
    j = Object.assign(j, FmProgress.step(j, line(400), t += 1000))
    assert.equal(j.stalled, false)
    assert.ok(!FmProgress.detail(j, fmt).includes("stalled"))
})
test("FmProgress: aggregate weighs jobs by size, detail without bytes counts items", () => {
    assert.equal(FmProgress.aggregate([{ shown: 0.5, totalBytes: 300 }, { shown: 1, totalBytes: 100 }]), 0.625)
    assert.equal(FmProgress.aggregate([{ shown: 0.5, totalBytes: 0, total: 2 }]), 0.5)
    assert.equal(FmProgress.aggregate([]), 0)
    assert.equal(FmProgress.aggregate([{ state: "done", shown: 0.9, totalBytes: 100 }, { state: "running", shown: 0.5, totalBytes: 100 }]), 0.75)
    assert.equal(FmProgress.detail({ state: "running", done: 2, total: 5, bytes: 0, totalBytes: 0, speed: 0, left: -1 }, String), "2 of 5")
    assert.equal(FmProgress.detail({ state: "done" }, String), "Done")
    assert.equal(FmProgress.timeLeft(30.2), "31 s left")
    assert.equal(FmProgress.timeLeft(3700), "1 h 2 min left")
})

// ── the file manager's process may only use these shared singletons (FILES_NOTES: 2.1 point 4).
// Others do work when they're created (VncServer starts wayvnc, GreeterSync writes
// /var/lib, Notifs takes the D-Bus name, …) and would do it a second time in the files process.
const root = join(dirname(fileURLToPath(import.meta.url)), "..")
const fmAllowed = new Set(["Settings", "Properties", "Colors", "Tokens", "Anim", "AppZoom", "Icons", "Panels", "Jobs",
                           "Compositor", "TokenFont", "TokenSpace", "TokenRadius", "TokenIcon", "TokenBorder", "TokenAlpha", "TokenSize"])
function walk(dir) {
    return readdirSync(dir).flatMap(n => {
        const p = join(dir, n)
        return statSync(p).isDirectory() ? walk(p) : /\.(qml|js)$/.test(n) ? [p] : []
    })
}
const noComments = t => t.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'\\])\/\/.*$/gm, "$1")
test("the file manager uses only side-effect-free shared services", () => {
    const singletons = readFileSync(join(root, "services", "qmldir"), "utf8").split("\n")
        .map(l => l.match(/^singleton\s+(\w+)/)).filter(Boolean).map(m => m[1])
    const files = walk(join(root, "modules", "files")).concat([join(root, "files.qml")])
    const bad = []
    for (const f of files) {
        const t = noComments(readFileSync(f, "utf8"))
        for (const s of singletons) {
            if (!fmAllowed.has(s) && new RegExp("\\b" + s + "\\s*\\.").test(t)) bad.push(f.slice(root.length + 1) + ": " + s)
        }
        // Compositor: only what doesn't start NiriIpc (focusedOutput does)
        if (/Compositor\s*\.\s*focusedOutput/.test(t)) bad.push(f.slice(root.length + 1) + ": Compositor.focusedOutput")
        // no other app's modules (Mail's pages import ../settings, which pulls in half the shell)
        for (const m of t.matchAll(/^import\s+"(\.\.\/[^"]+)"/gm)) bad.push(f.slice(root.length + 1) + ": import " + m[1])
        if (/\bDropZone\s*\{/.test(t)) bad.push(f.slice(root.length + 1) + ": DropZone (registers the edit IPC target)")
    }
    assert.deepEqual(bad, [])
})
test("the main shell never imports the file manager's modules (reload isolation)", () => {
    const bad = []
    for (const f of walk(join(root, "modules")).concat([join(root, "shell.qml")])) {
        if (f.includes("/modules/files/")) continue
        if (/^import\s+"(?:[^"]*\/)?files(?:\/[^"]*)?"/m.test(readFileSync(f, "utf8"))) bad.push(f.slice(root.length + 1))
    }
    assert.deepEqual(bad, [])
})

const FmSelect = loadFm("FmSelect.js")
test("FmSelect: clicks like Nautilus", () => {
    const names = ["a", "b", "c", "d", "e"], at = i => names[i], n = names.length
    const keys = st => Object.keys(st.sel).sort().join("")
    let st = FmSelect.click({ sel: {}, anchor: "" }, 1, 0, at, n)
    assert.equal(keys(st), "b")
    st = FmSelect.click(st, 3, FmSelect.SHIFT, at, n)             // b…d
    assert.equal(keys(st), "bcd")
    st = FmSelect.click(st, 2, FmSelect.CTRL, at, n)              // toggles c off, anchor c
    assert.equal(keys(st), "bd")
    st = FmSelect.click(st, 4, FmSelect.CTRL | FmSelect.SHIFT, at, n)   // adds c…e
    assert.equal(keys(st), "bcde")
    st = FmSelect.click(st, 0, 0, at, n)
    assert.equal(keys(st), "a")
    st = FmSelect.moveTo(st, 2, true, at, n)                       // Shift+↓↓ from a
    assert.equal(keys(st), "abc")
    st = FmSelect.moveTo(st, 3, false, at, n)
    assert.equal(keys(st), "d")
    assert.equal(Object.keys(FmSelect.all(n, at)).length, 5)
    st = FmSelect.prune({ sel: { a: true, x: true }, anchor: "x" }, { a: true, b: true })
    assert.equal(keys(st), "a")
    assert.equal(st.anchor, "")
})

test("FmSelect: invert, patterns, rubber band", () => {
    const names = ["a.png", "B.PNG", "c.jpg", "IMG_01.jpg", "notes.txt", "x[1].txt"], at = i => names[i], n = names.length
    assert.ok(FmSelect.glob("*.txt").test("new\nline.txt"))
    const keys = sel => Object.keys(sel).sort().join(" ")
    assert.equal(keys(FmSelect.invert({ "a.png": true }, n, at)), "B.PNG IMG_01.jpg c.jpg notes.txt x[1].txt")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("*.png"))), "B.PNG a.png")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("*.{png,jpg}"))), "B.PNG IMG_01.jpg a.png c.jpg")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("IMG_??.jpg; *.txt"))), "IMG_01.jpg notes.txt x[1].txt")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("[ab]*"))), "B.PNG a.png")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("[!ab]*.jpg"))), "IMG_01.jpg c.jpg")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("x[1].txt"))), "")      // a class, like the shell
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("x[[]1].txt"))), "x[1].txt")
    assert.equal(keys(FmSelect.matching(n, at, FmSelect.glob("a.png("))), "")         // regex characters are literal
    assert.equal(FmSelect.glob("  ; "), null)
    same(FmSelect.band({ x1: 0, y1: 25, x2: 10, y2: 75 }, { rowH: 30 }, 10), [0, 1, 2])
    same(FmSelect.band({ x1: 0, y1: 290, x2: 10, y2: 400 }, { rowH: 30 }, 10), [9])
    same(FmSelect.band({ x1: 150, y1: 10, x2: 50, y2: 110 }, { cellW: 100, cellH: 100, cols: 3 }, 5), [0, 1, 3, 4])
    same(FmSelect.band({ x1: 0, y1: -40, x2: 10, y2: -1 }, { rowH: 30 }, 10), [])        // above every row
    same(FmSelect.band({ x1: 0, y1: 0, x2: 10, y2: 10 }, { rowH: 30 }, 0), [])
})

test("FmPath.validName like the backend", () => {
    assert.equal(FmPath.validName("a b.txt", "ext4"), "")
    assert.notEqual(FmPath.validName("  ", "ext4"), "")
    assert.notEqual(FmPath.validName("..", "ext4"), "")
    assert.notEqual(FmPath.validName("a/b", "ext4"), "")
    assert.notEqual(FmPath.validName("é".repeat(128), "ext4"), "")       // 256 bytes
    assert.equal(FmPath.validName("é".repeat(127), "ext4"), "")
    assert.equal(FmPath.validName("a:b", "ext4"), "")
    assert.notEqual(FmPath.validName("a:b", "vfat"), "")
    assert.notEqual(FmPath.validName("end.", "exfat"), "")
    assert.notEqual(FmPath.nameWarning(".x"), "")
    assert.notEqual(FmPath.nameWarning("x "), "")
    assert.equal(FmPath.nameWarning("x"), "")
})

const FmDrop = loadFm("FmDrop.js")
test("FmDrop: drag data, web links, base64", () => {
    const m = FmDrop.mime(["/a b", "/x"], p => p === "/x" ? "" : "file:///a%20b")
    assert.equal(m["text/uri-list"], "file:///a%20b\r\n")
    assert.equal(m["text/plain"], "/a b\n/x")
    assert.equal(m["x-special/gnome-copied-files"], "copy\nfile:///a%20b")
    const l = FmDrop.webLink("https://user@example.com:8080/x?y", "A / page\n")
    assert.equal(l.name, "Saved from web — A page.desktop")
    assert.ok(l.text.includes("URL=https://user@example.com:8080/x?y\n"))
    assert.equal(FmDrop.webLink("https://example.com/\nExec=evil", "").text.split("\n").filter(x => x.startsWith("Exec")).length, 0)
    assert.equal(FmDrop.webLink("https://example.com", "").name, "Saved from web — example.com.desktop")
    assert.equal(FmDrop.b64(new Uint8Array([104, 105])), "aGk=")
    assert.equal(FmDrop.b64(new Uint8Array([1, 2, 3, 255])), Buffer.from([1, 2, 3, 255]).toString("base64"))
    assert.equal(FmDrop.imageType(["text/html", "image/jpeg", "image/png"]), "image/png")
    assert.equal(FmDrop.ext("image/jpeg"), "jpg")
})

const FmViews = loadFm("FmViews.js")
test("FmViews: per-folder memory over the defaults", () => {
    const defs = { view: "list", sort: { by: "name", reverse: false, dirsFirst: true }, iconSize: { list: 20, grid: 64 } }
    let f = {}
    assert.equal(FmViews.resolve(f, "/a", defs).view, "list")
    assert.equal(FmViews.resolve(f, "/a", defs).own, false)
    f = FmViews.remember(f, "/a", { view: "grid" }, 1)
    f = FmViews.remember(f, "/a", { iconSize: { grid: 96 } }, 2)
    const r = FmViews.resolve(f, "/a", defs)
    assert.equal(r.view, "grid")
    assert.equal(r.iconSize.grid, 96)
    assert.equal(r.iconSize.list, 20)                       // not changed there: the default
    assert.equal(r.sort.by, "name")
    assert.equal(r.own, true)
    assert.equal(FmViews.resolve(f, "/b", defs).view, "list")
    assert.equal(FmViews.resolve({ "/a": { view: "tree", sort: { by: "evil", reverse: 1 }, iconSize: { list: -3 } } }, "/a", defs).view, "list")
    same(FmViews.resolve({ "/a": { sort: { by: "evil", reverse: 1 } } }, "/a", defs).sort, defs.sort)
    assert.equal(Object.keys(FmViews.forget(f, "/a")).length, 0)
    let many = {}
    for (let i = 0; i < FmViews.CAP + 5; i++) many = FmViews.remember(many, "/f" + i, { view: "grid" }, i)
    assert.equal(Object.keys(many).length, FmViews.CAP)
    assert.equal(many["/f0"], undefined)                     // the oldest went
    assert.ok(many["/f" + (FmViews.CAP + 4)])
})
test("FmViews.windows reads v1 and v2, drops junk", () => {
    same(FmViews.windows([{ path: "/home/u" }]), [{ tabs: [{ path: "/home/u" }], active: 0 }])
    same(FmViews.windows([{ tabs: [{ path: "/a" }, { path: "rel" }, { path: "/b" }], active: 1, width: 900, height: 600 }]),
                     [{ tabs: [{ path: "/a" }, { path: "/b" }], active: 1, width: 900, height: 600 }])
    same(FmViews.windows([{ tabs: [{ path: "/a" }], active: 7 }]), [{ tabs: [{ path: "/a" }], active: 0 }])
    same(FmViews.windows([{ tabs: [] }, 3, null, { path: 5 }]), [])
    same(FmViews.windows("x"), [])
})

const FmColumns = loadFm("FmColumns.js")
test("FmColumns: chosen, fit, toggle, move, perms", () => {
    same(FmColumns.chosen(undefined), ["size", "mtime", "type"])
    same(FmColumns.chosen(["perms", "nope", "perms", "size"]), ["perms", "size"])
    same(FmColumns.chosen([]), [])
    same(Object.keys(FmColumns.fit(["size", "mtime", "type"], 44 * 20, 44)), ["size", "mtime", "type"])
    same(Object.keys(FmColumns.fit(["size", "mtime", "type"], 44 * 7, 44)), ["size"])
    same(Object.keys(FmColumns.fit(["type", "size"], 44 * 7, 44)), [])           // in order: type doesn't fit, so neither after it
    same(FmColumns.toggle(["size"], "perms"), ["size", "perms"])
    same(FmColumns.toggle(["size", "perms"], "size"), ["perms"])
    same(FmColumns.move(["size", "mtime", "type"], "type", -1), ["size", "type", "mtime"])
    same(FmColumns.move(["size", "mtime"], "size", -1), ["size", "mtime"])
    assert.equal(FmColumns.perms(0o755), "rwxr-xr-x")
    assert.equal(FmColumns.perms(0o4755), "rwsr-xr-x")
    assert.equal(FmColumns.perms(0o1777), "rwxrwxrwt")
    assert.equal(FmColumns.perms(0o2640), "rw-r-S---")
})

const FmAddress = loadFm("FmAddress.js")
test("FmAddress: saved servers for what's typed", () => {
    const sv = [{ uri: "smb://server01/public", name: "public on server01" }, { uri: "sftp://server01-lab", name: "lab" }, { uri: "smb://nas/media", name: "media" }]
    const of = t => [...FmAddress.serverOffers(t, sv)].map(o => o.server.uri + (o.continues ? " !" : ""))
    // a typed scheme stays: ssh:// never turns into the saved smb:// of that host
    assert.deepEqual(of("ssh://server01"), ["sftp://server01-lab !"])
    assert.deepEqual(of("ftp://server01"), [])
    // a whole host: the saved share is offered, not gone to by itself
    assert.deepEqual(of("smb://server01"), ["smb://server01/public"])
    assert.deepEqual(of("smb://ser"), ["smb://server01/public !"])
    assert.deepEqual(of("smb://med"), ["smb://nas/media"])
    assert.deepEqual(of("smb://"), ["smb://server01/public", "smb://nas/media"])
    // no scheme: a search by name / address
    assert.deepEqual(of("server01"), ["smb://server01/public !", "sftp://server01-lab !"])
    assert.deepEqual(of("s"), []); assert.deepEqual(of("ssh://x"), [])
    assert.equal(FmAddress.hasExact(["Doc", "Documents"], "Doc"), true)
    assert.equal(FmAddress.hasExact(["Documents"], "Doc"), false); assert.equal(FmAddress.hasExact(["a"], ""), false)
})
test("FmAddress: typed text to a path", () => {
    assert.equal(FmAddress.resolve("/usr//lib/", "/x", "/home/u"), "/usr/lib")
    assert.equal(FmAddress.resolve("~", "/x", "/home/u"), "/home/u")
    assert.equal(FmAddress.resolve("~/Doc ", "/x", "/home/u"), "/home/u/Doc")
    assert.equal(FmAddress.resolve("sub/../b", "/x", "/home/u"), "/x/b")
    assert.equal(FmAddress.resolve("..", "/", "/home/u"), "/")
    assert.equal(FmAddress.resolve("~user", "/x", "/home/u"), "/x/~user")     // not someone else's home
    assert.equal(FmAddress.resolve("file:///a%20b/c", "/x", "/home/u"), "/a b/c")
    assert.equal(FmAddress.resolve("file://host/a", "/x", "/home/u"), "")
    assert.equal(FmAddress.resolve("sftp://host/a", "/x", "/home/u"), "")
    assert.equal(FmAddress.resolve("file:///a%00b", "/x", "/home/u"), "")
    assert.equal(FmAddress.resolve("   ", "/x", "/home/u"), "")
})
test("FmAddress: mounted servers", () => {
    const g = "/run/user/1000/gvfs/"
    const mounts = [{ uri: "smb://srv/share/", path: g + "smb-share:server=srv,share=share" },
                    { uri: "sftp://u@box/", path: g + "sftp:host=box,user=u" },
                    { uri: "file:///mnt/usb", path: "/mnt/usb" }, null, { uri: 3 }]
    assert.equal(FmAddress.toServer(g + "smb-share:server=srv,share=share/My Dir", mounts), "smb://srv/share/My Dir")
    assert.equal(FmAddress.toServer(g + "sftp:host=box,user=u", mounts), "sftp://u@box")
    assert.equal(FmAddress.toServer("/mnt/usb/a", mounts), "")
    assert.equal(FmAddress.toServer(g + "smb-share:server=srv,share=shareX", mounts), "")
    assert.equal(FmAddress.fromServer("smb://srv/share/My%20Dir/", mounts), g + "smb-share:server=srv,share=share/My Dir")
    assert.equal(FmAddress.fromServer("SMB://srv/share", mounts), g + "smb-share:server=srv,share=share")
    assert.equal(FmAddress.fromServer("smb://srv/other", mounts), "")
    assert.equal(FmAddress.fromServer("smb://srv/share/../x", mounts), "")
    assert.equal(FmAddress.encodeUri("smb://srv/share/My Dir"), "smb://srv/share/My%20Dir")
    assert.equal(FmAddress.encodeUri("smb://srv/share/My%20Dir"), "smb://srv/share/My%20Dir")
    assert.equal(FmAddress.encodeUri("sftp://u@box:22"), "sftp://u@box:22")
})
test("FmAddress: completion", () => {
    same(FmAddress.split("~/Doc"), { dir: "~/", part: "Doc" })
    same(FmAddress.split("Doc"), { dir: "", part: "Doc" })
    same(FmAddress.split("/a/"), { dir: "/a/", part: "" })
    const names = ["Documents", "docs", ".config", "My Docs", "Downloads", "Desktop"]
    same(FmAddress.matches(names, "doc"), ["Documents", "docs", "My Docs"])
    same(FmAddress.matches(names, ""), ["Documents", "docs", "My Docs", "Downloads", "Desktop"])
    same(FmAddress.matches(names, ".c"), [".config"])
    same(FmAddress.matches(names, "docs"), ["My Docs"])          // the exact one is typed already
    assert.equal(FmAddress.common(["Documents", "docs"]), "Doc")
    assert.equal(FmAddress.common(["Downloads"]), "Downloads")
    assert.equal(FmAddress.common([]), "")
})

test("FmAddress: an address for another user", () => {
    assert.equal(FmAddress.withUser("smb://nas/share", "anna", "CORP"), "smb://CORP;anna@nas/share")
    assert.equal(FmAddress.withUser("smb://old@nas/share/dir", "anna", ""), "smb://anna@nas/share/dir")
    assert.equal(FmAddress.withUser("sftp://root@host:2222/srv", "me", "CORP"), "sftp://me@host:2222/srv")    // a domain is smb's
    assert.equal(FmAddress.withUser("smb://CORP;old@nas/share", "", ""), "smb://nas/share")
    assert.equal(FmAddress.withUser("smb://nas", "a b@x", "D;1"), "smb://D%3B1;a%20b%40x@nas")
    assert.equal(FmAddress.withUser("not an address", "x", ""), "not an address")
    assert.equal(JSON.stringify(FmAddress.userOf("smb://CORP;anna@nas/share")), JSON.stringify({ user: "anna", domain: "CORP" }))
    assert.equal(JSON.stringify(FmAddress.userOf("sftp://me:pw@host/x@y")), JSON.stringify({ user: "me", domain: "" }))
    assert.equal(JSON.stringify(FmAddress.userOf("smb://nas/a@b")), JSON.stringify({ user: "", domain: "" }))
    assert.equal(JSON.stringify(FmAddress.userOf(FmAddress.withUser("smb://nas", "a b@x", "D;1"))), JSON.stringify({ user: "a b@x", domain: "D;1" }))
})

const FmChooser = loadFm("FmChooser.js")
test("FmChooser: what a file dialog's filter shows", () => {
    const img = { name: "Images", globs: ["*.png", "*.[jJ][pP][gG]"], mimes: ["image/webp"] }
    const yes = n => FmChooser.accepts(img, { name: n, type: "", dir: false })
    assert.ok(yes("a.png") && yes("A.PNG") && yes("b.jpg") && yes("new\nline.png"))
    assert.ok(!yes("a.png.txt") && !yes("png") && !yes("a.gif"))
    assert.ok(FmChooser.accepts(img, { name: "x", type: "image/webp", dir: false }))
    assert.ok(FmChooser.accepts(img, { name: "notes", type: "inode/directory", dir: true }))      // folders always
    assert.ok(FmChooser.accepts({ name: "Pictures", globs: [], mimes: ["image/*"] }, { name: "x", type: "image/x-foo", dir: false }))
    assert.ok(!FmChooser.accepts({ name: "Pictures", globs: [], mimes: ["image/*"] }, { name: "x", type: "text/plain", dir: false }))
    // nothing to filter by: everything shows (no function to run per row)
    assert.equal(FmChooser.matcher({ name: "All", globs: ["*"], mimes: [] }), null)
    assert.equal(FmChooser.matcher({ name: "All", globs: ["*.png", "*"], mimes: [] }), null)
    assert.equal(FmChooser.matcher({ name: "x", globs: [], mimes: [] }), null)
    assert.equal(FmChooser.matcher(null), null)
    // regex characters in a glob are literal; a broken class too
    assert.ok(FmChooser.accepts({ globs: ["a+(1).txt"], mimes: [] }, { name: "a+(1).txt", dir: false }))
    assert.ok(!FmChooser.accepts({ globs: ["a+(1).txt"], mimes: [] }, { name: "aa(1).txt", dir: false }))
    assert.ok(FmChooser.accepts({ globs: ["x[1.txt"], mimes: [] }, { name: "x[1.txt", dir: false }))
    assert.ok(FmChooser.accepts({ globs: ["[!a]?.c"], mimes: [] }, { name: "bx.c", dir: false }))
    assert.ok(!FmChooser.accepts({ globs: ["[!a]?.c"], mimes: [] }, { name: "ax.c", dir: false }))
})
test("FmChooser: labels, titles, typed names", () => {
    assert.equal(FmChooser.label({ name: "Images", globs: ["*.png", "*.jpg"] }), "Images (*.png, *.jpg)")
    assert.equal(FmChooser.label({ name: "Text (*.txt)", globs: ["*.txt"] }), "Text (*.txt)")
    assert.equal(FmChooser.label({ name: "All files", globs: ["*"] }), "All files")
    assert.equal(FmChooser.label({ name: "", globs: [] }), "All files")
    assert.equal(FmChooser.label({ name: "Many", globs: ["*.a", "*.b", "*.c", "*.d", "*.e"] }), "Many (*.a, *.b, *.c, *.d, …)")
    assert.equal(FmChooser.verb({ mode: "open", accept: "" }), "Open")
    assert.equal(FmChooser.verb({ mode: "save", accept: "" }), "Save")
    assert.equal(FmChooser.verb({ mode: "folder", accept: " " }), "Select")
    assert.equal(FmChooser.verb({ mode: "open", accept: "Upload" }), "Upload")
    assert.equal(FmChooser.title({ mode: "open", multiple: true, title: "" }, "Files dialog — "), "Files dialog — Open files")
    assert.equal(FmChooser.title({ mode: "save", title: "Save As" }, "Files dialog — "), "Files dialog — Save As")
    // the dialogs' rule must not be the file manager's own (tiled) one
    assert.ok(!FmSettings.dialogPrefix.startsWith(FmSettings.titlePrefix) && !FmSettings.titlePrefix.startsWith(FmSettings.dialogPrefix))
    assert.equal(FmChooser.cleanName("  report.pdf "), "report.pdf")
    for (const bad of ["", " ", ".", "..", "a/b", "/etc/passwd", "a\0b"]) assert.equal(FmChooser.cleanName(bad), "")
})

test("MediaSources.bounce: the bars' own animation as a function of time", () => {
    for (let i = 0; i < 3; i++) {
        const total = MS.bounceSteps.reduce((a, s) => a + s.ms[i], 0)
        assert.ok(Math.abs(MS.bounce(i, 0) - 4) < 1e-9)
        // at the end of each step it is at that step's height; it loops
        let t = 0
        for (const s of MS.bounceSteps) { t += s.ms[i]; assert.ok(Math.abs(MS.bounce(i, t - 0.001) - s.to[i]) < 0.01, i + " at " + t) }
        assert.ok(Math.abs(MS.bounce(i, total + 123) - MS.bounce(i, 123)) < 1e-9)
        // smooth and inside 4 … 17
        let prev = 4
        for (let ms = 0; ms < total * 2; ms += 33) { const v = MS.bounce(i, ms); assert.ok(v >= 3.99 && v <= 17.01); assert.ok(Math.abs(v - prev) < 2.2, "jump at " + ms); prev = v }
    }
    // gliding to what cava hears: most of the way in 120 ms, then exactly there
    let cur = [3, 3, 3]
    for (let f = 0; f < 4; f++) cur = [...MS.glide(cur, [17, 3, 10], 30)]
    assert.ok(cur[0] > 16 && cur[0] <= 17 && cur[1] === 3 && cur[2] > 9.5)
    for (let f = 0; f < 20; f++) cur = [...MS.glide(cur, [17, 3, 10], 30)]
    assert.deepEqual(cur, [17, 3, 10])
})

// ── pixel art, pets, the offline game ───────────────────────────────────────
const PixelArt = load("PixelArt.js"), PixelBits = load("PixelBits.js"), PetBrain = load("PetBrain.js"), Runner = load("Runner.js")
const animals = ["Cat", "Dog", "Bunny", "Hamster", "Dino"].map(n => load("Pet" + n + ".js").def)
test("PixelArt: compose, recolor, upside down, clip, flip, runs", () => {
    const rows = PixelArt.compose(4, 2, [{ rows: ["ab", "cd"], x: 1, y: 0 }, { rows: ["x."], x: 3, y: 1, recolor: { x: "y" } }, { rows: ["zz"], x: 3, y: -1 }])
    assert.deepEqual([...rows], [".ab.", ".cdy"])
    assert.deepEqual([...PixelArt.compose(2, 2, [{ rows: ["ab", "cd"], x: 0, y: 0, vflip: true }])], ["cd", "ab"])
    assert.deepEqual([...PixelArt.flip(rows)], [".ba.", "ydc."])
    assert.deepEqual(JSON.parse(JSON.stringify(PixelArt.runs(["aa.b", "...."]))), [{ x: 0, y: 0, n: 2, c: "a" }, { x: 3, y: 0, n: 1, c: "b" }])
    assert.equal(PixelArt.pieces(["aa.b", "a..b"]), 2)
    assert.equal(PixelArt.pieces(["a.", ".a"]), 2)             // touching only at a corner isn't attached
    assert.equal(PixelArt.pieces(["aab", "..b"]), 1)
})
test("pets: every animal is complete, fits its canvas, has coats and a nature", () => {
    assert.ok(animals.length >= 5)
    for (const d of animals) {
        assert.deepEqual([...PixelArt.check(d, PetBrain.needs)], [], d.id)
        assert.equal(d.h, 16, d.id + ": 16 pixels high (2 × = a bar button)")
        for (const f of Object.keys(d.frames)) {
            const rows = PixelArt.frame(d, f)
            assert.equal(rows.length, d.h, d.id + " " + f)
            assert.ok(rows.every(r => r.length === d.w), d.id + " " + f)
        }
        assert.ok(d.coats.length >= 4, d.id + " coats")
        for (const c of d.coats) {
            const pal = PixelArt.coatPalette(d, c.id)
            for (const k of Object.keys(d.palette)) assert.match(pal[k], /^#[0-9a-f]{6}$/, d.id + " " + c.id + " " + k)
            // the outline is darker than the coat it goes round
            const lum = h => [1, 3, 5].reduce((a, i) => a + parseInt(h.slice(i, i + 2), 16), 0)
            assert.ok(lum(pal.k) < lum(pal.o), d.id + " " + c.id + " outline")
        }
        assert.equal(PixelArt.coatPalette(d, "nope").o, d.palette.o)
        const n = PetBrain.natureOf(d.nature)
        assert.ok(n.stepMs >= 30 && n.stepMs <= 200 && n.follow >= 0 && n.follow <= 1 && n.rest >= 0.5, d.id + " nature")
        for (const i of n.ignores) assert.ok(i === "look" || d.anims[i], d.id + " ignores " + i)
        assert.ok(["happy", "sit", "sleep"].includes(n.arrive))
        for (const a of Object.values(d.anims)) if (a.move) assert.equal(a.move.length, a.seq.length)
    }
    assert.deepEqual([...PixelArt.check(PixelBits.def, [])], [])
    assert.deepEqual(JSON.parse(JSON.stringify(PixelBits.size("heart"))), { w: 7, h: 6 })
})
test("pets: in every frame everything hangs together (no detached legs, tails, ears)", () => {
    for (const d of animals) for (const f of Object.keys(d.frames))
        assert.equal(PixelArt.pieces(PixelArt.frame(d, f)), 1, d.id + " " + f + " has a detached piece")
})
test("pets: feet stay on the ground row in every walking / resting frame", () => {
    for (const d of animals) {
        const used = new Set(["stand", "walk", "run", "sit", "lie", "sleep", "alert", "hit", "stretch", "roll"].flatMap(a => d.anims[a]?.seq ?? []))
        // frames that are in the air on purpose: a hop (the animation stands still in some frames and moves in these)
        const air = new Set(Object.values(d.anims).flatMap(a => a.move && a.move.includes(0) ? a.seq.filter((_, i) => a.move[i] > 0) : []))
        for (const f of used) {
            if (air.has(f)) continue
            const rows = PixelArt.frame(d, f)
            assert.ok(/[^.]/.test(rows[d.h - 1]), d.id + " " + f + " doesn't touch the ground row")
        }
        // the walk doesn't bounce: the lowest pixel is on the same row in each of its frames
        const low = f => { const r = PixelArt.frame(d, f); for (let y = d.h - 1; y >= 0; y--) if (/[^.]/.test(r[y])) return y }
        const steps = d.anims.walk.seq.filter(f => !air.has(f))
        assert.equal(new Set(steps.map(low)).size, 1, d.id + " walk bounces")
    }
})
test("pets: a clean outline (no doubled corner pixels) round every frame", () => {
    // a "double": an outline pixel that only fills an outer corner, i.e. two of its
    // outline neighbours (one beside, one above / below) already touch each other diagonally
    for (const d of animals) for (const f of Object.keys(d.frames)) {
        const r = PixelArt.frame(d, f), at = (x, y) => (r[y] ?? "")[x] ?? "."
        let doubles = 0
        for (let y = 0; y < d.h; y++) for (let x = 0; x < d.w; x++) {
            if (at(x, y) !== "k") continue
            for (const [dx, dy] of [[1, 1], [1, -1], [-1, 1], [-1, -1]])
                // corner pixel on the outside: both neighbours are outline, the diagonal one is empty
                if (at(x + dx, y) === "k" && at(x, y + dy) === "k" && PixelArt.isEmpty(at(x + dx, y + dy)) && PixelArt.isEmpty(at(x - dx, y - dy))
                    && PixelArt.isEmpty(at(x - dx, y)) && PixelArt.isEmpty(at(x, y - dy))) doubles++
        }
        assert.equal(doubles, 0, d.id + " " + f + ": " + doubles + " doubled outline pixels")
    }
})
test("PixelArt.png: a real PNG with the frame's pixels, made once", async () => {
    const zlib = await import("node:zlib")
    const rows = ["a.b", ".c."], cols = { a: "#ff0000", b: "#8000ff00", c: "#123" }
    const bytes = Buffer.from([...PixelArt.pngBytes(rows, cols)])
    assert.deepEqual([...bytes.subarray(0, 8)], [137, 80, 78, 71, 13, 10, 26, 10])
    let at = 8, idat = null, ihdr = null
    while (at < bytes.length) {
        const len = bytes.readUInt32BE(at), type = bytes.toString("latin1", at + 4, at + 8), data = bytes.subarray(at + 8, at + 8 + len)
        assert.equal(bytes.readUInt32BE(at + 8 + len), zlib.crc32(bytes.subarray(at + 4, at + 8 + len)), type + " crc")
        if (type === "IHDR") ihdr = data
        if (type === "IDAT") idat = data
        at += 12 + len
    }
    assert.equal(ihdr.readUInt32BE(0), 3); assert.equal(ihdr.readUInt32BE(4), 2); assert.deepEqual([...ihdr.subarray(8)], [8, 6, 0, 0, 0])
    const px = zlib.inflateSync(idat)           // checks the zlib header and the Adler-32 too
    assert.deepEqual([...px], [0, 255, 0, 0, 255, 0, 0, 0, 0, 0, 255, 0, 128,   0, 0, 0, 0, 0, 17, 34, 51, 255, 0, 0, 0, 0])
    const d = animals[0], pal = PixelArt.coatPalette(d, d.coats[0].id)
    const made = PixelArt.pngMade
    const url = PixelArt.png(PixelArt.frame(d, "walk0"), pal)
    assert.match(url, /^data:image\/png;base64,[A-Za-z0-9+\/]+=*$/)
    assert.equal(Buffer.from(url.split(",")[1], "base64").readUInt32BE(16), d.w)
    assert.equal(PixelArt.png(PixelArt.frame(d, "walk0"), Object.assign({ unused: "#000000" }, pal)), url)
    assert.equal(PixelArt.pngMade, made + 1)                                   // the second one came from the cache
    assert.notEqual(PixelArt.png(PixelArt.frame(d, "walk0"), PixelArt.coatPalette(d, d.coats[1].id)), url)
    assert.equal(PixelArt.png([], {}), "")
    assert.deepEqual([...PixelArt.rgba("nonsense")], [255, 0, 255, 255])
})
test("PixelArt.check finds what's wrong", () => {
    const bad = { id: "x", w: 2, h: 1, palette: { a: "#fff" }, parts: { p: ["ab"] }, frames: { f: [["p", 0, 0], ["q", 0, 0]] }, anims: { walk: { seq: ["g"], ms: 10 } } }
    const got = [...PixelArt.check(bad, ["sleep"])].join(" | ")
    for (const m of ["colour \"b\"", "no part q", "ms must be", "no frame g", "no animation \"sleep\""]) assert.ok(got.includes(m), m + " in " + got)
    assert.equal(PixelArt.frameAt(animals[0], "walk", 0), "walk0")
    assert.equal(PixelArt.frameAt(animals[0], "walk", animals[0].anims.walk.ms * 5.5), "walk1")
    assert.equal(PixelArt.indexAt(animals[0], "walk", animals[0].anims.walk.ms * 5.5), 1)
    assert.equal(PixelArt.frameAt(animals[0], "nope", 0), "")
})
const lcg = seed => () => (seed = (seed * 16807) % 2147483647) / 2147483647
test("PetBrain: idle means lie down, then sleep; back means wake up", () => {
    const rnd = () => 0.5
    assert.equal(PetBrain.next("walk", { idle: true, dir: 1 }, rnd).state, "lie")
    const sl = PetBrain.next("lie", { idle: true, dir: -1 }, rnd)
    assert.equal(sl.state, "sleep"); assert.equal(sl.ms, 0); assert.equal(sl.dir, -1)
    assert.equal(PetBrain.next("sleep", { idle: true, dir: 1 }, rnd).state, "sleep")
    assert.equal(PetBrain.next("sleep", { idle: false, dir: 1 }, rnd).state, "lie")
    for (const s of ["happy", "follow", "alert", "stretch", "roll"]) assert.ok(PetBrain.resting[PetBrain.next(s, { idle: false, dir: 1 }, rnd).state], s)
})
test("PetBrain: every animal mostly rests and only walks a little", () => {
    for (const d of animals) {
        const rnd = lcg(11)
        const time = {}
        let cur = "lie", dir = 1, total = 0, prev = ""
        for (let i = 0; i < 6000; i++) {
            const n = PetBrain.next(cur, { idle: false, dir, nature: d.nature }, rnd)
            assert.ok(PetBrain.states.includes(n.state))
            assert.ok(n.ms >= 500 && n.ms <= 200000, d.id + " " + n.state + " " + n.ms)
            assert.ok(!(prev === "walk" && n.state === "walk"), "two walks in a row")
            time[n.state] = (time[n.state] ?? 0) + n.ms
            total += n.ms
            prev = cur = n.state; dir = n.dir
        }
        const share = s => (time[s] ?? 0) / total
        assert.ok(share("walk") < 0.04, d.id + " walks " + (share("walk") * 100).toFixed(1) + " % of the time")
        assert.ok(share("walk") > 0.001, d.id + " never walks")
        assert.ok(share("sleep") + share("lie") > 0.8, d.id + " rests " + ((share("sleep") + share("lie")) * 100).toFixed(0) + " %")
        assert.ok(share("sleep") > 0.5, d.id + " sleeps " + (share("sleep") * 100).toFixed(0) + " %")
    }
})
test("PetBrain.called: the dog always comes, the cat sometimes, each in its own way", () => {
    const tally = d => { const rnd = lcg(5), t = {}; for (let i = 0; i < 2000; i++) { const r = PetBrain.called(d.nature, d.anims, rnd); t[r.state] = (t[r.state] ?? 0) + 1; assert.ok(r.ms >= 800) } return t }
    const by = Object.fromEntries(animals.map(d => [d.id, tally(d)]))
    assert.equal(by.dog.follow, 2000)
    assert.ok(by.cat.follow > 500 && by.cat.follow < 900, "cat follows " + by.cat.follow)
    assert.ok(by.cat.stretch > 200 && by.cat.roll > 200 && by.cat.alert > 200)
    assert.ok(by.bunny.follow > 1000 && by.bunny.alert > 500)
    assert.ok(by.hamster.follow > 1500)
    // the dog stays longest, the hamster gives up first; the hamster is the fastest, the dino the slowest
    const n = Object.fromEntries(animals.map(d => [d.id, PetBrain.natureOf(d.nature)]))
    assert.ok(n.dog.followMs[0] > n.cat.followMs[0] && n.hamster.followMs[1] < n.cat.followMs[0])
    assert.ok(n.hamster.stepMs < n.dog.stepMs && n.dog.stepMs < n.cat.stepMs && n.cat.stepMs < n.dino.stepMs)
    assert.equal(n.hamster.arrive, "sleep")
    // something that can't stretch only looks
    assert.equal(PetBrain.called({ follow: 0, ignores: ["stretch"] }, {}, () => 0.5).state, "alert")
})
test("PetBrain.walk / toward", () => {
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.walk(10, 1, 3, 0, 100))), { x: 13, dir: 1 })
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.walk(99, 1, 3, 0, 100))), { x: 100, dir: -1 })
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.walk(1, -1, 3, 0, 100))), { x: 0, dir: 1 })
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.walk(50, 1, 3, 20, 20))), { x: 20, dir: 1 })
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.toward(10, 50, 2, 0, 100, 4))), { x: 12, dir: 1, there: false })
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.toward(60, 50, 2, 0, 100, 4))), { x: 58, dir: -1, there: false })
    assert.equal(PetBrain.toward(48, 50, 2, 0, 100, 4).there, true)
    assert.equal(PetBrain.toward(98, 500, 2, 0, 100, 0).there, true)        // the pointer is past the end: as far as it goes
    // it gets there and stays, from any distance, with any step (also 0: a bunny on the ground)
    let x = 3; for (let i = 0; i < 200; i++) { const t = PetBrain.toward(x, 71, i % 3 ? 4 : 0, 0, 100, 0); x = t.x }
    assert.ok(Math.abs(x - 71) <= 4)
})
test("PetBrain.gaps: places to rest between the bar's buttons", () => {
    const g = PetBrain.gaps(1000, [[20, 200], [450, 560], [800, 990]], 40, 6)
    assert.deepEqual(JSON.parse(JSON.stringify(g)), [[206, 404], [566, 754]])      // widest first; a pet 40 wide fits from … to …
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.gaps(300, [], 40, 6))), [[6, 254]])
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.gaps(300, [[0, 290]], 40, 6))), [])
    assert.deepEqual(JSON.parse(JSON.stringify(PetBrain.gaps(300, [[100, 120], [110, 200], [0, 0]], 40, 0))), [[0, 60], [200, 260]])
    assert.equal(PetBrain.nearestSpot(300, g), 300)
    assert.equal(PetBrain.nearestSpot(100, g), 206)
    assert.equal(PetBrain.nearestSpot(500, g), 566)
    assert.equal(PetBrain.nearestSpot(900, g), 754)
    assert.equal(PetBrain.nearestSpot(123, []), 123)
})
test("PetBrain.validate (settings import)", () => {
    const errs = v => { const out = []; PetBrain.validate(v, animals, (p, m) => out.push(m)); return out }
    assert.deepEqual(errs({ enabled: true, animals: ["cat", "dino"], coats: { cat: "siamese", dog: "husky" }, place: "screen", monitors: [], size: "large",
                            layer: "bottom", sleepAfter: 5, react: false, game: true, runner: "dino" }), [])
    assert.deepEqual(errs({}), [])
    assert.equal(errs({ enabled: "yes", animals: ["fox"], monitors: [""], size: "huge", layer: "overlay", sleepAfter: 0, runner: "fox", place: "moon", nope: 1 }).length, 9)
    assert.equal(errs({ animals: "cat" }).length, 1)
    assert.equal(errs({ coats: { cat: "husky", fox: "red" } }).length, 2)
    assert.equal(errs({ coats: ["orange"] }).length, 1)
})
const kinds = PixelBits.obstacles.map(k => ({ kind: k, w: PixelBits.size(k).w, h: PixelBits.size(k).h }))
test("offline game: four kinds of dead network gear, each one piece, none too high to jump", () => {
    assert.deepEqual([...PixelBits.obstacles], ["router", "netswitch", "stack", "rack"])
    for (const k of kinds) {
        assert.ok(k.w >= 8 && k.w <= 20 && k.h >= 4 && k.h <= 16, k.kind)
        assert.ok(PixelArt.pieces(PixelBits.def.parts[k.kind].map(r => r.replace(/[^.]/g, "i"))) >= 1)
    }
    // every kind turns up
    const s = Runner.create(200, 20, 16), seen = new Set(), rnd = lcg(9)
    for (let i = 0; i < 200; i++) { Runner.spawn(s, kinds, rnd); seen.add(s.obstacles[s.obstacles.length - 1].kind) }
    assert.equal(seen.size, 4)
})
test("Runner: start, jump only from the ground, land", () => {
    const s = Runner.create(180, 20, 16)
    assert.equal(s.phase, "ready")
    Runner.step(s, 0.016, kinds, () => 0.5)
    assert.equal(s.dist, 0)
    assert.equal(Runner.press(s), "start")
    assert.equal(Runner.press(s), "jump")
    assert.equal(Runner.press(s), "")              // already in the air
    let top = 0, t = 0
    while (s.y > 0 && t < 3) { Runner.step(s, 1 / 60, [], () => 0.5); top = Math.max(top, s.y); t += 1 / 60 }
    assert.equal(s.y, 0)
    assert.ok(top > 36 && top < 52, "jump height " + top)
    assert.ok(t > 0.6 && t < 0.95, "air time " + t)
    assert.ok(top > Math.max(...kinds.map(k => k.h)) + 12, "clears the tallest obstacle")
})
test("Runner: running into something ends the run; press starts again", () => {
    const s = Runner.create(180, 20, 16)
    Runner.press(s)
    let t = 0
    while (s.phase === "run" && t < 30) { Runner.step(s, 1 / 60, kinds, () => 0.4); t += 1 / 60 }
    assert.equal(s.phase, "over")
    assert.ok(s.score > 0)
    const score = s.score
    assert.equal(Runner.press(s), "")              // not in the first half second
    for (let i = 0; i < 40; i++) Runner.step(s, 1 / 60, kinds, () => 0.4)
    assert.equal(s.score, score)                   // nothing moves after a hit
    assert.equal(Runner.press(s), "start")
    assert.equal(s.phase, "run"); assert.equal(s.score, 0); assert.equal(s.obstacles.length, 0)
})
test("Runner: a perfect player gets through, at any speed", () => {
    // jumps when the next obstacle is close enough: every gap must be passable
    let seed = 3
    const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647
    const s = Runner.create(200, 20, 16)
    Runner.press(s)
    for (let i = 0; i < 60 * 240 && s.phase === "run"; i++) {
        const o = s.obstacles.find(o => o.x + o.w > s.runner.x)
        const air = 2 * Runner.jumpSpeed / Runner.gravity
        if (o && s.y === 0 && o.x - (s.runner.x + s.runner.w) < s.speed * air / 2 - o.w / 2 - 6) Runner.press(s)
        Runner.step(s, 1 / 60, kinds, rnd)
    }
    assert.equal(s.phase, "run", "died at " + s.score + " (speed " + Math.round(s.speed) + ")")
    assert.ok(s.speed > 180 && s.speed <= Runner.maxSpeed)
    assert.ok(s.obstacles.length <= 4)             // old ones are dropped
})
test("Runner: back online stops the run without a crash", () => {
    const s = Runner.create(180, 20, 16)
    Runner.press(s)
    for (let i = 0; i < 30; i++) Runner.step(s, 1 / 60, kinds, () => 0.4)
    s.obstacles.push({ x: s.runner.x + 4, w: 11, h: 16, kind: "rack" })      // right in the way
    Runner.online(s)
    for (let i = 0; i < 120; i++) Runner.step(s, 1 / 60, kinds, () => 0.4)
    assert.equal(s.phase, "online")
    assert.equal(s.speed, 0)
    assert.equal(Runner.press(s), "")
    // a huge frame time is capped
    const d = s.dist; s.speed = 100; s.phase = "run"; Runner.step(s, 5, [], () => 0.4)
    assert.ok(s.dist - d <= 100 * 0.05 + 0.5)
})

// ── ThemeEngine (theme system, Phase 2) ──────────────────────────────────────
const TE = load("ThemeEngine.js")
const teTheme = (id, parts) => TE.validate({ id, name: id, parts }, id).theme
test("ThemeEngine.validate: junk and empty files fall back cleanly", () => {
    for (const j of [null, 3, "x", [], { id: "Bad Id" }]) assert.equal(TE.validate(j).ok, false)
    const e = TE.validate({}, "empty")
    assert.equal(e.ok, true)
    assert.equal(Object.keys(e.theme.parts).length, 13)
    for (const p of Object.keys(e.theme.parts)) assert.deepEqual({ ...e.theme.parts[p] }, {})
})
test("ThemeEngine.validate: bad fields dropped, good ones kept, never throws", () => {
    const r = TE.validate({ id: "t", parts: {
        palette: { colors: { accent: "#F47B20", ink: "red", nope: "#000000" }, signature: ["accent", "bogus"], panelAlpha: 2 },
        shape: { outline: "cut", cut: 26, join: "zigzag" },
        transition: { kind: "slash", ms: 450 }, wallpapers: { default: "../../etc/passwd" },
        typography: { family: "Nimbus `rm -rf`" }, mystery: { a: 1 } } }, "t")
    assert.equal(r.ok, true)
    const p = r.theme.parts
    assert.deepEqual({ ...p.palette.colors }, { accent: "#f47b20" })
    assert.deepEqual([...p.palette.signature], ["accent"])
    assert.equal(p.palette.panelAlpha, undefined)
    assert.equal(p.shape.outline, "cut"); assert.equal(p.shape.cut, 26); assert.equal(p.shape.join, undefined)
    assert.equal(p.transition.kind, "slash"); assert.equal(p.transition.ms, 450)
    assert.equal(p.wallpapers.default, undefined)
    assert.equal(p.typography.family, undefined)
    assert.ok(r.warnings.length >= 6)
})
test("ThemeEngine.resolve: Blur is empty, unknown active theme → Blur", () => {
    const r = TE.resolve({}, { active: "nope" })
    assert.equal(r.id, "blur")
    for (const p of Object.keys(r.parts)) { assert.deepEqual({ ...r.parts[p] }, {}); assert.equal(r.sources[p], "blur") }
    assert.equal(TE.resolve(null, null).id, "blur")
})
test("ThemeEngine.resolve: active theme, mix per part, part off, override wins", () => {
    const themes = {
        bleach: teTheme("bleach", { palette: { colors: { accent: "#f47b20", ink: "#ffffff" } }, shape: { outline: "parallelogram", join: "straight" }, transition: { kind: "slash", ms: 450 } }),
        orv: teTheme("orv", { shape: { outline: "cut", cut: 4 }, transition: { kind: "system-window" } })
    }
    let r = TE.resolve(themes, { active: "bleach" })
    assert.equal(r.parts.shape.outline, "parallelogram"); assert.equal(r.sources.shape, "bleach")
    // mix only counts with mix mode on
    r = TE.resolve(themes, { active: "bleach", mix: { shape: "orv" } })
    assert.equal(r.parts.shape.outline, "parallelogram")
    r = TE.resolve(themes, { active: "bleach", mixOn: true, mix: { shape: "orv", palette: "missing" } })
    assert.equal(r.parts.shape.outline, "cut"); assert.equal(r.parts.shape.cut, 4)
    assert.equal(r.parts.shape.join, "straight")          // field the mix theme leaves out: the active theme's
    assert.equal(r.sources.shape, "orv"); assert.equal(r.sources.palette, "bleach")
    r = TE.resolve(themes, { active: "bleach", off: ["transition"] })
    assert.deepEqual({ ...r.parts.transition }, {}); assert.equal(r.sources.transition, "blur")
    r = TE.resolve(themes, { active: "bleach", off: { palette: true }, overrides: { palette: { colors: { accent: "#123456" } }, transition: { ms: 300, kind: "nope" } } })
    assert.equal(r.parts.palette.colors.accent, "#123456"); assert.equal(r.parts.palette.colors.ink, undefined)
    assert.equal(r.parts.transition.ms, 300); assert.equal(r.parts.transition.kind, "slash")
})
test("ThemeEngine.resolve: variant recolours, my override still wins", () => {
    const themes = { ninjago: teTheme("ninjago", { palette: { colors: { accent: "#e8412c", ink: "#ffffff" }, defaultVariant: "kai",
        variants: { kai: { accent: "#e8412c" }, jay: { accent: "#2f7de1" } } } }) }
    assert.equal(TE.resolve(themes, { active: "ninjago" }).parts.palette.colors.accent, "#e8412c")
    assert.equal(TE.resolve(themes, { active: "ninjago", variant: "jay" }).parts.palette.colors.accent, "#2f7de1")
    assert.equal(TE.resolve(themes, { active: "ninjago", variant: "bogus" }).parts.palette.variant, "kai")
    const r = TE.resolve(themes, { active: "ninjago", variant: "jay", overrides: { palette: { colors: { accent: "#00ff00" } } } })
    assert.equal(r.parts.palette.colors.accent, "#00ff00")
})
test("ThemeEngine.contrast: WCAG ratios", () => {
    assert.equal(Math.round(TE.contrast("#000000", "#ffffff") * 10) / 10, 21)
    assert.equal(TE.contrast("#777777", "#777777"), 1)
    assert.ok(Math.abs(TE.contrast("#3a3f47", "#f09a0a") - 4.71) < 0.05)   // SAO Q5 card
})
test("ThemeEngine.mixPalette: signature fixed, surfaces tinted, AA fallback", () => {
    const fixed = { background: "#0b0b0c", panel: "#0b0b0cf0", card: "#1a1a1c", ink: "#ffffff", muted: "#8c8c8c", accent: "#f47b20", danger: "#ff5b4d" }
    const wal = { special: { background: "#07111c" }, colors: { color4: "#3a6ea5" } }
    const r = TE.mixPalette(fixed, wal, { signature: ["accent", "danger", "ink"] })
    assert.equal(r.colors.accent, "#f47b20"); assert.equal(r.colors.danger, "#ff5b4d"); assert.equal(r.colors.ink, "#ffffff")
    assert.notEqual(r.colors.background, fixed.background)
    assert.ok(r.colors.panel.endsWith("f0"))                                 // alpha kept
    for (const k of ["background", "panel", "card"]) assert.ok(TE.contrast("#ffffff", r.colors[k].slice(0, 7)) >= 4.5, k)
    // a signature role is never tinted, even if listed under tint
    assert.equal(TE.mixPalette(fixed, wal, { signature: ["background"], tint: ["background"] }).colors.background, fixed.background)
    // a light theme whose tint would break AA falls back
    const light = { background: "#e8e8e8", ink: "#6b6b6b", muted: "#6b6b6b" }
    const l = TE.mixPalette(light, { special: { background: "#ff0000" }, colors: {} }, { tint: ["background"], tintAmount: 1 })
    assert.ok(TE.contrast("#6b6b6b", l.colors.background) >= 4.5 || l.fallbacks.includes("background"))
    // no wallpaper colours: unchanged
    assert.deepEqual({ ...TE.mixPalette(fixed, null, {}).colors }, fixed)
})
test("ThemeEngine.walFile: a clean pywal theme with the accent in color6", () => {
    const TC = load("ThemeCheck.js")
    const w = TE.walFile({ background: "#0b0b0c", ink: "#ffffff", accent: "#f47b20", danger: "#ff5b4d", muted: "#8c8c8c" }, "/home/u/Pictures/a.png")
    assert.equal(w.colors.color6, "#f47b20"); assert.equal(w.colors.color0, "#0b0b0c"); assert.equal(w.colors.color15, "#ffffff")
    assert.equal(w.special.background, "#0b0b0c"); assert.equal(w.wallpaper, "/home/u/Pictures/a.png")
    assert.equal(TC.clean(w).ok, true)
    assert.equal(TE.walFile({}, "/x/$(id).png").wallpaper, undefined)
    assert.equal(TC.clean(TE.walFile({})).ok, true)
})

test("ThemeEngine: every theme in themes/ validates without a warning", () => {
    const dir = join(lib, "..", "..", "themes")
    const ids = readdirSync(dir).filter(d => statSync(join(dir, d)).isDirectory())
    assert.ok(ids.includes("blur") && ids.length >= 10, "themes found: " + ids.join(" "))
    for (const id of ids) {
        const r = TE.validate(JSON.parse(readFileSync(join(dir, id, "theme.json"), "utf8")), id)
        assert.equal(r.ok, true, id)
        assert.deepEqual([...r.warnings], [], id + ": " + r.warnings.join("; "))
        if (id === "blur") for (const p of Object.keys(r.theme.parts)) assert.deepEqual({ ...r.theme.parts[p] }, {}, "Blur must stay the empty theme")
        // signature colours exist, and every theme's text passes AA on its background
        const pal = r.theme.parts.palette
        if (pal.colors?.ink && pal.colors?.background) assert.ok(TE.contrast(pal.colors.ink, pal.colors.background) >= 4.5, id + " ink on background")
        for (const v of Object.keys(pal.variants ?? {})) {
            const c = TE.resolve({ [id]: r.theme }, { active: id, variant: v }).parts.palette.colors
            assert.ok(TE.contrast(c.ink, c.background.slice(0, 7)) >= 4.5, id + "/" + v + " ink on background")
            const light = (pal.variantModes?.[v] ?? pal.mode) === "light"
            // dark themes use the accent as text / marks; light ones (SAO) as a fill with onAccent text on it
            if (light) assert.ok(TE.contrast(c.onAccent, c.accent) >= 4.5, id + "/" + v + " text on the accent fill")
            else assert.ok(TE.contrast(c.accent, c.background.slice(0, 7)) >= 3, id + "/" + v + " accent on background")
        }
    }
})
test("ThemeEngine.checkState: the looks settings group", () => {
    const errs = v => { const e = []; TE.checkState(v, (p, m) => e.push(p.join(".") + ": " + m)); return e }
    assert.deepEqual(errs({}), [])
    assert.deepEqual(errs({ active: "bleach", variant: "jay", mixOn: true, mix: { shape: "orv" }, off: ["transition"],
        overrides: { shape: { radius: 4 } }, pywal: false, pywalPer: { bleach: "wal" }, transition: true }), [])
    assert.equal(errs(null).length, 1)
    assert.equal(errs({ active: "Bad Id", mixOn: "yes", mix: { nope: "orv" }, off: ["x"], overrides: { shape: { radius: 999, foo: 1 } },
        pywalPer: { bleach: "maybe" }, extra: 1 }).length, 8)
})
test("ThemeEngine.propertyLayer / animLayer: Blur changes nothing", () => {
    const blur = TE.resolve({}, {}).parts
    assert.deepEqual({ ...TE.propertyLayer(blur) }, {})
    const a = TE.animLayer(blur); assert.deepEqual({ ...a.durations }, {}); assert.equal(a.scale, 1)
    const t = { x: teTheme("x", { shape: { join: "concave", joinRadius: 18, barRadius: 14, panelRadius: 18 }, motion: { scale: 1.25, durations: { panelIn: 360, button: 170 } } }),
                y: teTheme("y", { shape: { join: "straight" }, typography: { family: "Noto Serif" } }) }
    const px = TE.propertyLayer(TE.resolve(t, { active: "x" }).parts)
    assert.equal(px.flareRadius, 18); assert.equal(px.barRadius, 14); assert.equal(px.bDuration, 170)
    const py = TE.propertyLayer(TE.resolve(t, { active: "y" }).parts)
    assert.equal(py.flareRadius, 0); assert.equal(py.fontFamily, "Noto Serif"); assert.equal(py.radius, undefined)
    const ax = TE.animLayer(TE.resolve(t, { active: "x" }).parts)
    assert.equal(ax.durations.panelIn, 360); assert.equal(ax.scale, 1.25); assert.equal(ax.durations.button, undefined)
})
// ── ThemeParts (theme part hooks, Phase 2 S7) ────────────────────────────────
const TP = load("ThemeParts.js")
const tpj = v => JSON.stringify(v)
test("ThemeParts.entries: only registered values load, lists give one key per id", () => {
    const impl = { "popups.frame=system": "A.qml", "decorations.bar=ticks": "B.qml", "decorations.lily=true": "L.qml" }
    assert.equal(tpj(TP.entries({ frame: "system", numeral: true }, "popups", ["frame", "numeral"], impl).map(e => e.key)), tpj(["popups.frame=system"]))
    assert.equal(tpj(TP.entries({ bar: ["hud-line", "ticks"], lily: true }, "decorations", ["bar", "lily"], impl).map(e => e.file)), tpj(["B.qml", "L.qml"]))
    assert.equal(tpj(TP.entries({ lily: false, bar: [] }, "decorations", ["bar", "lily"], impl)), "[]")
    assert.equal(tpj(TP.entries(undefined, "popups", ["frame"], impl)), "[]")          // Blur / part off
    assert.equal(tpj(TP.entries({ frame: "toString" }, "popups", ["frame"], impl)), "[]")
})
test("ThemeParts: every registered look has its file in components/themeparts (ORV v10: SystemFrame)", () => {
    const dir = join(dirname(fileURLToPath(import.meta.url)), "..", "components", "themeparts")
    for (const [k, f] of Object.entries(TP.IMPL)) assert.ok(readdirSync(dir).includes(f), k + " → " + f)
    assert.equal(TP.IMPL["popups.frame=rails"], "SystemFrame.qml"); assert.equal(TP.IMPL["popups.frame=panel"], undefined)
})
test("ThemeParts.look: Blur = {}, a frame that draws the fill, ink, room, pads add up (Phase 5 stage 1)", () => {
    assert.equal(tpj(TP.look(undefined, "popups", ["frame"])), "{}")
    assert.equal(tpj(TP.look({ frame: "panel" }, "popups", ["frame", "numeral"])), "{}")
    assert.equal(tpj(TP.look({ frame: "paper" }, "popups", ["frame"])), tpj({ fill: true, ink: "paperInk" }))
    assert.equal(TP.look({ frame: "rails" }, "dialogs", ["frame"]).fill, true)
    assert.equal(TP.look({ frame: "system", numeral: true }, "popups", ["frame", "numeral"]).pad, 50)
    assert.equal(TP.look({ frame: "toString" }, "popups", ["frame"]).fill, undefined)
    // every look with host changes is a registered file (a label-only look needs none)
    for (const k of Object.keys(TP.LOOKS)) assert.ok(TP.IMPL[k] || Object.keys(TP.LOOKS[k]).every(x => x === "label"), k)
    assert.equal(TP.look({ frame: "comic" }, "popups", ["frame"]).label, "none")
    assert.equal(TP.look({ frame: "slash", numeral: true }, "popups", ["frame", "numeral"]).label, "accent")
})
test("ThemeParts.look: bar decorations as a list, overhang = the largest (Phase 5 stage 2)", () => {
    assert.equal(TP.look({ bar: ["hud-line", "ticks", "status-line"] }, "decorations", ["bar"]).overhang, 24)
    assert.equal(TP.look({ spider: true, bar: ["corner-webs"] }, "decorations", ["bar", "spider"]).overhang, 52)
    assert.equal(TP.look({ lily: true, bar: ["rule-bottom"] }, "decorations", ["bar", "lily"]).overhang, undefined)
    assert.equal(tpj(TP.look(undefined, "decorations", ["bar"])), "{}")
    assert.equal(tpj(TP.entries({ bar: ["hud-line", "ticks"] }, "decorations", ["bar"]).map(e => e.file)), tpj(["HudBar.qml", "HudBar.qml"]))
})
const ST = load("SunTimes.js")
test("SunTimes: zone1970.tab coordinates, sunrise / sunset, night state", () => {
    assert.equal(tpj(ST.parseCoord("+4723+00832")), tpj({ lat: 47 + 23 / 60, lon: 8 + 32 / 60 }))
    const p = ST.parseCoord("-334520+1511300"); assert.ok(Math.abs(p.lat + 33.7556) < 0.001 && Math.abs(p.lon - 151.2167) < 0.001)
    assert.equal(ST.parseCoord("bogus"), null); assert.equal(ST.parseCoord(undefined), null)
    const tab = "# comment\nCH,DE,LI\t+4723+00832\tEurope/Zurich\tBüsingen\nJP\t+353916+1394441\tAsia/Tokyo\n"
    assert.equal(ST.zoneCoord(tab, "Asia/Tokyo").lat.toFixed(2), "35.65"); assert.equal(ST.zoneCoord(tab, "Nope/Where"), null)
    // Zurich, 21 Nov 2026: sunrise ≈ 06:39 UTC, sunset ≈ 15:45 UTC (NOAA ±3 min)
    const z = ST.zoneCoord(tab, "Europe/Zurich"), t = ST.sunTimes(new Date(Date.UTC(2026, 10, 21, 11)), z.lat, z.lon)
    const utcMin = d => d.getUTCHours() * 60 + d.getUTCMinutes()
    assert.ok(Math.abs(utcMin(t.rise) - (6 * 60 + 39)) <= 4, t.rise.toISOString()); assert.ok(Math.abs(utcMin(t.set) - (15 * 60 + 45)) <= 4, t.set.toISOString())
    assert.equal(ST.nightState(new Date(Date.UTC(2026, 10, 21, 12)), z.lat, z.lon).night, false)
    assert.equal(ST.nightState(new Date(Date.UTC(2026, 10, 21, 20)), z.lat, z.lon).night, true)
    assert.equal(ST.sunTimes(new Date(Date.UTC(2026, 5, 21, 12)), 78.2, 15.6).polar, "day")      // Svalbard, June
    assert.equal(ST.sunTimes(new Date(Date.UTC(2026, 11, 21, 12)), 78.2, 15.6).polar, "night")
})
test("ThemeEngine: dialogs.words and typography.labelCase validate; labelCase reaches typeLayer (stage 1b)", () => {
    const ok = TE.validate({ name: "X", parts: { dialogs: { frame: "hud", words: { polkitTitle: "Access request // root", cancel: "Abort" } }, typography: { labelCase: "upper", labelTracking: 0.3 } } }, "x")
    assert.ok(ok.ok, JSON.stringify(ok.warnings)); assert.equal(ok.warnings.length, 0, JSON.stringify(ok.warnings))
    assert.equal(ok.theme.parts.dialogs.words.cancel, "Abort")
    const bad = TE.validate({ name: "X", parts: { dialogs: { words: { polkitTitle: "a\nb" } }, typography: { labelCase: "small" } } }, "x")
    assert.ok(bad.warnings.length >= 2, JSON.stringify(bad.warnings))
    assert.equal(bad.theme?.parts?.typography?.labelCase, undefined)
    assert.equal(TE.typeLayer({ typography: { labelCase: "upper" } }).labelCase, "upper")
})
test("ThemeEngine.colorLayer: Blur empty, a theme's base + roles, alpha order for Qt", () => {
    const e = TE.colorLayer(TE.resolve({}, {}).parts)
    assert.equal(JSON.stringify(e), JSON.stringify({ base: {}, roles: {} }))
    const t = { x: teTheme("x", { palette: { mode: "dark", colors: { background: "#0b0b0c", ink: "#ffffff", accent: "#f47b20", danger: "#ff5b4d80" } } }) }
    const l = TE.colorLayer(TE.resolve(t, { active: "x" }).parts)
    assert.equal(l.base.special.background, "#0b0b0c"); assert.equal(l.base.colors.color6, "#f47b20")
    assert.equal(l.roles.ink, "#ffffff"); assert.equal(l.roles.danger, "#80ff5b4d"); assert.equal(l.roles.warning, undefined)
    assert.ok(TE.sameColors(JSON.stringify(l.base), l.base))
    assert.ok(!TE.sameColors(JSON.stringify({ special: { background: "#000000" }, colors: l.base.colors }), l.base))
    assert.ok(!TE.sameColors("{ half", l.base))
})
test("outline.leanStairs: covers the parallelogram's outside corners, nothing inside but slivers", () => {
    const O = load("../../components/outline.js")
    const st = O.leanStairs(400, 30, 14, 6)
    assert.equal(st.length, 12)
    assert.equal(st[0].x, 0); assert.equal(st[0].w, 14); assert.equal(st[0].y, 0)          // top row: the whole lean at the left
    assert.equal(st[1].x + st[1].w, 400)                                                  // right strips end at the right edge
    assert.ok(Math.abs(st[11].w - 14) < 1e-9)                                             // bottom row: the whole lean at the right
    assert.equal(JSON.stringify(O.leanStairs(400, 30, 0, 6)), "[]")
})
test("GreeterLib.cleanLook: only known keys in range, junk = Blur", () => {
    const G = load("GreeterLib.js")
    const j = v => JSON.stringify(v)
    const blur = j({ properties: {}, durations: {}, scale: 1, roles: {}, floor: 0, shape: {}, type: {}, lock: {} })
    for (const junk of [undefined, null, "x", 3, [], { properties: "x", roles: [1] }]) assert.equal(j(G.cleanLook(junk)), blur)
    const c = G.cleanLook({ properties: { radius: 4, barRadius: 999, fontFamily: "Noto Serif", pixelSize: "13", evil: "x", fontBold: true },
                            durations: { panelIn: 360, panelOut: -1, other: 5 }, scale: 1.25,
                            roles: { ink: "#eeeeee", accent: "#80f47b20", danger: "red", x: "#000000" }, floor: 0.94 })
    assert.equal(j(c.properties), j({ radius: 4, fontBold: true, fontFamily: "Noto Serif" }))
    assert.equal(j(c.durations), j({ panelIn: 360 })); assert.equal(c.scale, 1.25); assert.equal(c.floor, 0.94)
    assert.equal(j(c.roles), j({ ink: "#eeeeee", accent: "#80f47b20" }))
    assert.equal(j(G.cleanLook({ properties: { fontFamily: "a\"; rm -rf" } }).properties), "{}")
    // the shared theme parts' shape keys and the display type (step 8): known values only
    const sh = G.cleanLook({ shape: { buttonEdge: "lean", cutCorners: "br", toggle: "rect", buttonCuts: { button: 6, evil: 3, small: 99 }, buttonLean: 7, iconStrip: "yes", x: 1 },
                             type: { display: "P052", displayWeight: 600, displayCase: "loud", clockWeight: 5000 } })
    assert.equal(j(sh.shape), j({ buttonEdge: "lean", cutCorners: "br", toggle: "rect", buttonCuts: { button: 6 }, buttonLean: 7 }))
    assert.equal(j(sh.type), j({ display: "P052", displayWeight: 600 }))
})
test("ThemeEngine.shapeLayer / buttonradius: shape values without a setting, bar-button radius to the stat modules", () => {
    assert.equal(JSON.stringify(TE.shapeLayer(TE.resolve({}, {}).parts)), "{}")
    const t = { x: teTheme("x", { shape: { cardRadius: 4, dialogRadius: 6, buttonRadius: 2, barButtonRadius: 0, barBorder: 2 } }) }
    const p = TE.resolve(t, { active: "x" }).parts
    assert.equal(JSON.stringify(TE.shapeLayer(p)), JSON.stringify({ cardRadius: 4, dialogRadius: 6, buttonRadius: 2, barButtonRadius: 0, barBorder: 2 }))
    assert.equal(TE.propertyLayer(p).buttonradius, 0)
})
test("ThemeEngine.propertyLayer: panelAlpha → panelColor (background link at the theme's alpha); none without it", () => {
    const t = { a: teTheme("a", { palette: { mode: "dark", colors: { background: "#0b0b0c", ink: "#ffffff" }, panelAlpha: 0.9 } }) }
    assert.equal(JSON.stringify(TE.propertyLayer(TE.resolve(t, { active: "a" }).parts).panelColor), JSON.stringify({ wal: "background", alpha: 0.9 }))
    assert.equal(TE.propertyLayer(TE.resolve({}, {}).parts).panelColor, undefined)
})
test("ORV v10 (TH-D13): typeLayer → Properties.themeType; frame / gold / decoration / glow reach Colors", () => {
    const t = { o: teTheme("o", { palette: { mode: "dark", colors: { background: "#060607", ink: "#f2f2f4", frame: "#b9bcc6", gold: "#d6b45a" } },
                                  typography: { display: "P052", displayWeight: 600, displayTracking: 0.03, clockWeight: 500 } }) }
    const p = TE.resolve(t, { active: "o" }).parts
    assert.equal(JSON.stringify(TE.typeLayer(p)), JSON.stringify({ display: "P052", displayWeight: 600, displayTracking: 0.03, clockWeight: 500 }))
    assert.equal(JSON.stringify(TE.typeLayer(TE.resolve({}, {}).parts)), "{}")
    const r = TE.colorLayer(p).roles
    assert.equal(r.frame, "#b9bcc6"); assert.equal(r.gold, "#d6b45a")
})
test("ThemeEngine: one variant per theme (looks.variants), the single variant after it, unknown → default", () => {
    const t = { n: teTheme("n", { palette: { mode: "dark", colors: { background: "#111111", ink: "#ffffff", accent: "#ff0000" },
                                             defaultVariant: "a", variants: { a: { accent: "#ff0000" }, b: { accent: "#00ff00" } } } }) }
    const acc = st => TE.resolve(t, Object.assign({ active: "n" }, st)).parts.palette.colors.accent
    assert.equal(acc({ variants: { n: "b" }, variant: "a" }), "#00ff00")
    assert.equal(acc({ variant: "b" }), "#00ff00")
    assert.equal(acc({ variants: { n: "zz" } }), "#ff0000")
    const errs = []; TE.checkState({ variants: { n: "b", "bad id": "x" } }, (p, m) => errs.push(p.join(".")))
    assert.equal(errs.join(","), "variants.bad id")
})
test("inner cards cut like the panel (TH-D12): shapeLayer cardCut + Outline.cardCorners", () => {
    const j = JSON.stringify
    const t = { o: teTheme("o", { shape: { cardRadius: 0, cuts: { panel: 16, card: 8 }, cutCorners: "all" } }),
                b: teTheme("b", { shape: { cuts: { panel: 26, card: 12 }, cutCorners: "br" } }),
                n: teTheme("n", { shape: { cuts: { panel: 26 } } }) }
    assert.equal(j(TE.shapeLayer(TE.resolve(t, { active: "o" }).parts)), j({ cardRadius: 0, cardCut: 8, cardCutCorners: "all" }))
    assert.equal(j(TE.shapeLayer(TE.resolve(t, { active: "b" }).parts)), j({ cardCut: 12, cardCutCorners: "br" }))
    assert.equal(j(TE.shapeLayer(TE.resolve(t, { active: "n" }).parts)), "{}")      // no card cut: Blur-like
    const O = load("../../components/outline.js")
    assert.equal(j(O.cardCorners(200, 100, 8, "all")), j({ tl: { cut: 8 }, tr: { cut: 8 }, br: { cut: 8 }, bl: { cut: 8 } }))
    assert.equal(j(O.cardCorners(200, 100, 12, "br")), j({ tl: 0, tr: 0, br: { cut: 12 }, bl: 0 }))
    assert.equal(j(O.cardCorners(200, 100, 8, "far")), j({ tl: 0, tr: 0, br: { cut: 8 }, bl: { cut: 8 } }))
    assert.equal(O.cardCorners(200, 24, 12, "br").br.cut, 6)                       // a quarter of the short side at most
})
test("ThemeEngine.colorLayer: surface roles (card, raised, field, muted, line) as Qt colours", () => {
    const t = { x: teTheme("x", { palette: { mode: "dark", colors: { background: "#0b0b0c", ink: "#ffffff", card: "#ffffff08", raised: "#00000080", field: "#0000008c", muted: "#eeeeee9e", line: "#4da0e16b" } } }) }
    const r = TE.colorLayer(TE.resolve(t, { active: "x" }).parts).roles
    assert.equal(r.card, "#08ffffff"); assert.equal(r.raised, "#80000000"); assert.equal(r.field, "#8c000000"); assert.equal(r.muted, "#9eeeeeee"); assert.equal(r.line, "#6b4da0e1")
})
test("ThemeEngine: workspace marker tint, workspace duration, trim role (Phase 5 stage 3)", () => {
    const v = TE.validate({ id: "w", name: "w", parts: { shape: { workspaceMarker: "tint" }, motion: { workspace: "cut", durations: { workspace: 90 } },
        palette: { mode: "dark", colors: { background: "#13110e", ink: "#ffffff", trim: "#e23b2e" } } } }, "w")
    assert.equal(v.theme.parts.shape.workspaceMarker, "tint"); assert.equal(v.warnings.length, 0)
    const bad = TE.validate({ id: "b", name: "b", parts: { shape: { workspaceMarker: "star" } } }, "b")
    assert.equal(bad.theme.parts.shape?.workspaceMarker, undefined)
    const parts = TE.resolve({ w: v.theme }, { active: "w" }).parts
    assert.equal(TE.animLayer(parts).durations.workspace, 90)
    assert.equal(TE.colorLayer(parts).roles.trim, "#e23b2e")
    assert.equal(TE.animLayer(TE.resolve({}, {}).parts).durations.workspace, undefined)   // Blur: Anim's own 180
})
test("ThemeParts.shadowSpec: hard / glow / soft, popups-only, room (Phase 5 stage 4)", () => {
    const k = (fx, sh, s) => TP.shadowSpec(fx, sh, s)
    assert.equal(k(undefined, undefined, "panel").room, 0)                                    // Blur: nothing
    assert.equal(k({ shadow: true }, { offsetShadow: 4 }, "panel").kind, "hard")              // Spider: hard wins
    assert.equal(k({}, { offsetShadow: 4 }, "panel").dx, 5); assert.equal(k({}, { offsetShadow: 4 }, "bar").room, 4)
    assert.equal(k({ glow: true, glowRadius: 7 }, {}, "panel").room, 14)
    const s = k({ shadow: true, shadowY: 14, shadowBlur: 40, shadowAlpha: .6 }, {}, "bar")
    assert.equal(s.kind, "soft"); assert.equal(s.dy, 14); assert.equal(s.room, 54); assert.equal(s.alpha, .6)
    assert.equal(k({ shadow: true, shadowOn: "popups" }, {}, "panel").kind, "")               // Bleach: panels flat
    assert.equal(k({ shadow: true, shadowOn: "popups" }, {}, "popup").kind, "soft")
    assert.equal(k({ glow: true, shadowOn: "popups" }, {}, "dialog").kind, "glow")
    const v = TE.validate({ id: "e", name: "e", parts: { effects: { shadowY: 14, shadowBlur: 40, shadowOn: "popups", iconSaturation: .55 } } }, "e")
    assert.equal(v.warnings.length, 0); assert.equal(v.theme.parts.effects.shadowOn, "popups")
})
test("ThemeParts: SAO's HP bar is registered (Phase 5 stage 5)", () => {
    assert.equal(tpj(TP.entries({ hpBar: true }, "extras", ["hpBar"]).map(e => e.file)), tpj(["HpBar.qml"]))
    assert.equal(TP.entries({ hpBar: false }, "extras", ["hpBar"]).length, 0)
})
test("ThemeParts.scenarioOf: ORV's scenario windows (Phase 5 stage 5)", () => {
    const b = TP.scenarioOf("Battery", "Battery low \u2014 10%", "Plug in the charger. About 12 min left.")
    assert.equal(b.title, "[Main Scenario: Low battery]"); assert.equal(b.gold, true); assert.equal(b.rows[3][1], "12 min")
    assert.equal(TP.scenarioOf("Battery", "Battery critical \u2014 4%", "Plug in now.").rows[3][1], "\u2015")
    const u = TP.scenarioOf("Updates", "152 updates available", "linux, mesa, niri +149")
    assert.equal(u.title, "[Sub Scenario: 152 updates available]"); assert.equal(u.rows[1][1], "linux, mesa, niri +149")
    const m = TP.scenarioOf("Mail", "Weekly report", "<b>Three</b> new")
    assert.equal(m.title, "[A new message has arrived.]"); assert.equal(m.hideText, false)
    const r = TP.scenarioOf("Updates", "Reboot needed", "The kernel was updated.")
    assert.equal(r.title, "[Hidden Scenario: Reboot needed]"); assert.equal(r.hideText, false)
    assert.equal(TP.scenarioOf("Updates", "Update failed", "pacman: …").hideText, false)
    assert.equal(TP.scenarioOf("Updates", "3 new updates (155 pending)", "linux, mesa").title, "[Sub Scenario: 3 new updates (155 pending)]")
    assert.equal(TP.scenarioOf("Battery", "Battery low \u2014 test", "This is how …").gold, true)
    assert.equal(TP.scenarioOf("Battery", "Charger connected", "").hideText, false)
})
// Phase 5 stage 6: the lock / login screen's look (ThemeEngine.lockLayer → GreeterLib.cleanLook → LockItems.words)
const TE6 = load("ThemeEngine.js"), GL6 = load("GreeterLib.js"), LI6 = load("LockItems.js")
test("lock look: engine layer, greeter check, words", () => {
    const parts = { lockscreen: { colon: "accent", clockFx: "split", clockFxColor: "#ff3b6b8c", clockFxColor2: "#00e5ff8c", clockWeight: 400,
                                  words: { anyKey: "ANY KEY // WAKE", hello: "ID confirmed: {name}", bogus: "x" } } }
    const l = TE6.lockLayer(parts, { accent: "#fcee0a" })
    assert.equal(l.colon, "#fcee0a"); assert.equal(l.clockFx, "split"); assert.equal(l.clockFxColor, "#8cff3b6b")
    assert.equal(l.clockWeight, 400); assert.equal(l.words.bogus, undefined); assert.equal(l.words.anyKey, "ANY KEY // WAKE")
    assert.equal(JSON.stringify(TE6.lockLayer({}, {})), "{}")                                  // Blur: nothing
    assert.equal(TE6.lockLayer({ lockscreen: { colon: "trim" } }, { accent: "#fff" }).colon, undefined)   // role not in the palette
    assert.equal(TE6.lockLayer({ lockscreen: { clockFx: "none" } }, {}).clockFx, undefined)
    const d = TE6.lockLayer({ lockscreen: { decor: "ring", decorColor: "trim" } }, { trim: "#e23b2e" })
    assert.equal(d.decor, "ring"); assert.equal(d.decorColor, "#e23b2e")
    assert.equal(TE6.lockLayer({ lockscreen: { decor: "none" } }, {}).decor, undefined)
    const gd = GL6.cleanLook({ lock: { decor: "webs", decorColor: "#zzz" } }).lock
    assert.equal(gd.decor, "webs"); assert.equal(gd.decorColor, undefined)
    assert.equal(GL6.cleanLook({ lock: { decor: "../x" } }).lock.decor, undefined)
    assert.equal(TE6.lockLayer({ lockscreen: { cardShadow: "#05060c" } }, {}).cardShadow, "#05060c")
    assert.equal(GL6.cleanLook({ lock: { cardShadow: "black" } }).lock.cardShadow, undefined)
    // the greeter keeps only what it knows, in range, plain text
    const c = GL6.cleanLook({ lock: { colon: "#fcee0a", clockFx: "split", clockFxColor: "red", clockWeight: 1000,
                                      words: { hello: "Hey, {name}!", anyKey: "<b>x</b>", greet: "a\nb", lockedSince: "x".repeat(121), evil: "y" } } }).lock
    assert.equal(c.colon, "#fcee0a"); assert.equal(c.clockFx, "split"); assert.equal(c.clockFxColor, undefined); assert.equal(c.clockWeight, undefined)
    assert.equal(JSON.stringify(c.words), JSON.stringify({ hello: "Hey, {name}!" }))
    assert.equal(JSON.stringify(GL6.cleanLook({ lock: { clockFx: "boom", words: [] } }).lock), "{}")
    assert.equal(JSON.stringify(GL6.cleanLook(null).lock), "{}")
    // engine output always passes the greeter's check unchanged (themes' real words)
    const words = JSON.parse(readFileSync(join(lib, "..", "..", "themes", "orv", "theme.json"), "utf8")).parts.lockscreen.words
    const kept = GL6.cleanLockLook({ words }).words
    assert.deepEqual(Object.keys(kept).sort(), Object.keys(words).sort())
    for (const k of Object.keys(words)) assert.equal(kept[k], words[k], k)
    // words: {name} / {time} filled, unknown placeholders kept, fallback without a theme
    assert.equal(LI6.words({ words: { hello: "Hey, {name}!" } }, "hello", { name: "$& a" }, "Hello"), "Hey, $& a!")
    assert.equal(LI6.words({ words: { lockedSince: "{time} / {x}" } }, "lockedSince", { time: "18:55" }, ""), "18:55 / {x}")
    assert.equal(LI6.words({}, "anyKey", {}, "Press any key to unlock"), "Press any key to unlock")
    assert.equal(LI6.words(undefined, "anyKey", {}, "fb"), "fb")
})
const AG = load("AgentsLib.js")
test("agents: read Claude Code's session files, defensively", () => {
    const now = 1797620000000
    const rec = (pid, start, o) => "@" + pid + " " + start + "\n" + (typeof o === "string" ? o : JSON.stringify(o)) + "\n"
    const out = rec(11, 500, { pid: 11, procStart: "500", sessionId: "aaa-1", cwd: "/home/u/git/a", name: "Fix the bar\u0007‮", kind: "interactive",
                               entrypoint: "claude-desktop", status: "busy", startedAt: now - 600e3, statusUpdatedAt: now - 60e3 })
        + rec(12, 600, { pid: 12, procStart: "600", sessionId: "bbb-2", cwd: "/home/u/git/b", kind: "print", entrypoint: "cli",
                         status: "idle", startedAt: now - 900e3, statusUpdatedAt: now - 300e3 })
        // resumed by the app: idle since its process started → finish to be guessed
        + rec(13, 700, { pid: 13, procStart: "700", sessionId: "ccc-3", cwd: "relative", status: "idle", startedAt: now - 100e3, statusUpdatedAt: now - 100e3 + 20 })
        + rec(14, 800, { pid: 14, procStart: "799", sessionId: "ddd-4", status: "busy" })      // pid reused by another process → dropped
        + rec(15, 900, { pid: 99, procStart: "900", sessionId: "eee-5", status: "busy" })      // not this pid's file → dropped
        + rec(16, 1000, { pid: 16, procStart: "1000", sessionId: "../x", status: "waiting_for_input", statusUpdatedAt: now + 1e9 })
        + rec(17, 1100, "{ not json")
        + "@junk\n{}\n" + rec("1x", 5, { pid: "1x" })
        + rec(18, 1200, { pid: 18, procStart: "1200", sessionId: "aaa-1", status: "idle", startedAt: now - 1e3 })  // same session, newer process wins
    const r = AG.parseSessions(out, now)
    assert.deepEqual(JSON.parse(JSON.stringify(r.map(a => a.id))), ["18", "12", "13", "16"])
    const b = r[1]
    assert.equal(b.name, "b"); assert.equal(b.title, "Terminal · print"); assert.equal(b.status, "idle")
    assert.deepEqual(JSON.parse(JSON.stringify(b.times)), { since: now - 300e3, finishedAt: now - 300e3, approx: false, guess: false })
    assert.equal(r[2].cwd, ""); assert.equal(r[2].name, "Session 13"); assert.equal(r[2].times.guess, true); assert.equal(r[2].times.finishedAt, null)
    assert.equal(r[3].key, "pid-16"); assert.equal(r[3].status, "unknown"); assert.equal(r[3].rawStatus, "waiting_for_input")
    assert.equal(r[3].times.since, null)                                                    // a time in the future isn't believed
    const busy = AG.parseSessions(rec(11, 500, { pid: 11, procStart: "500", sessionId: "aaa-1", name: "Fix the bar\u0007‮", entrypoint: "claude-desktop",
                                                 status: "busy", statusUpdatedAt: now - 60e3 }), now)[0]
    assert.equal(busy.name, "Fix the bar"); assert.equal(busy.title, "Claude app"); assert.equal(busy.status, "working"); assert.equal(busy.times.since, now - 60e3)
    // no procStart (an older Claude Code): the running pid is enough
    assert.equal(AG.parseSessions(rec(5, 9, { pid: 5, status: "idle" }), now).length, 1)
    assert.equal(AG.parseSessions("", now).length, 0)
    assert.equal(AG.parseSessions(undefined, now).length, 0)
    assert.equal(AG.clean("x".repeat(300), 10).length, 10)
})
test("agents: order, labels, summary, paths", () => {
    const ag = [{ key: "i", name: "i", status: "idle" }, { key: "w", name: "w", status: "working" },
                { key: "b", name: "b", status: "blocked" }, { key: "d1", name: "d1", status: "idle", times: { finishedAt: 100 } },
                { key: "d2", name: "d2", status: "idle", times: { finishedAt: 200 } }]
    assert.deepEqual(JSON.parse(JSON.stringify(AG.order(ag).map(a => a.key))), ["b", "w", "d2", "d1", "i"])
    const now = new Date(2026, 10, 26, 15, 0).getTime()
    assert.equal(AG.timeLabel("working", { since: now - 4 * 60000 }, now), "for 4 min")
    assert.equal(AG.timeLabel("working", { since: null }, now), "")
    assert.equal(AG.timeLabel("done", { finishedAt: new Date(2026, 10, 26, 14, 32).getTime() }, now), "14:32")
    assert.equal(AG.timeLabel("idle", { finishedAt: new Date(2026, 10, 25, 9, 5).getTime(), approx: true }, now), "~yesterday 09:05")
    assert.equal(AG.timeLabel("idle", { finishedAt: new Date(2026, 10, 2, 9, 5).getTime() }, now), "2 Nov 09:05")
    assert.equal(AG.timeLabel("idle", {}, now), "")
    assert.match(AG.timeTip("idle", { finishedAt: now - 1000, approx: true }, now), /approx/)
    assert.equal(AG.timeTip("idle", {}, now), "Hasn't finished a turn yet")
    assert.equal(AG.span(3 * 3600e3 + 5 * 60e3), "3 h 5 min")
    assert.equal(AG.summary([]), "No Claude sessions running")
    assert.equal(AG.summary(ag), "5 sessions · 1 needs approval · 1 working")
    assert.equal(AG.summary([{ status: "idle" }]), "1 session · all idle")
    assert.equal(AG.stateLabel("blocked"), "Needs approval")
    assert.equal(AG.stateLabel("unknown", "waiting_for_input"), "Waiting for input")
    assert.equal(AG.stateLabel("unknown", ""), "Unknown")
    assert.equal(AG.placeLabel("cli"), "Terminal"); assert.equal(AG.placeLabel("something-new"), "something-new")
    assert.equal(AG.shortPath("/home/u/git/x", "/home/u"), "~/git/x")
    assert.equal(AG.shortPath("/home/uu/x", "/home/u"), "/home/uu/x")
    assert.equal(AG.folderLabel("/home/u/.config/Claude/scratch-workspaces/a/b/scratch-1", "/home/u"), "No folder")
    assert.equal(AG.folderLabel("/home/u/git/x", "/home/u"), "~/git/x")
    assert.equal(AG.folderName("/home/u/git/x/"), "x"); assert.equal(AG.folderName("/"), "")
    assert.equal(AG.transcriptFile("/home/arkaizn/.config/quickshell", "ab-12", "/home/arkaizn/.claude"),
                 "/home/arkaizn/.claude/projects/-home-arkaizn--config-quickshell/ab-12.jsonl")
    assert.equal(AG.transcriptFile("/home/u/x", "../../etc", "/home/u/.claude"), "")
    assert.equal(AG.transcriptFile("", "ab", "/home/u/.claude"), "")
    // the newest message time; resume lines without a timestamp and escaped ones inside tool output don't count
    const tail = 'ial line"}\n{"type":"user","timestamp":"2026-12-18T18:20:00.000Z"}\n{"type":"assistant","timestamp":"2026-12-18T18:27:01.500Z",'
               + '"text":"{\\"timestamp\\":\\"2030-01-01T00:00:00.000Z\\"}"}\n{"type":"cost-state"}\n'
    assert.equal(AG.lastTimestamp(tail, Date.parse("2026-12-18T19:00:00Z")), Date.parse("2026-12-18T18:27:01.500Z"))
    assert.equal(AG.lastTimestamp('{"timestamp":"2031-01-01T00:00:00Z"}', Date.parse("2026-12-18T19:00:00Z")), 0)
    assert.equal(AG.lastTimestamp("", 1), 0)
})
test("agents: hiding idle sessions; they come back when they do something", () => {
    const now = 1797620000000, at = now - 60e3
    const idle = (k, f) => ({ key: k, status: "idle", times: { finishedAt: f } })
    const hidden = { a: at, b: at, c: at, d: at, gone: at, old: now - 31 * 86400e3 }
    assert.equal(AG.isHidden(idle("a", at - 5e3), hidden), true)                    // finished before it was hidden
    assert.equal(AG.isHidden(idle("b", null), hidden), true)                        // finish not known yet (guess pending)
    assert.equal(AG.isHidden(idle("c", at + 5e3), hidden), false)                   // finished a turn since
    assert.equal(AG.isHidden({ key: "d", status: "working", times: {} }, hidden), false)
    assert.equal(AG.isHidden({ key: "e", status: "unknown", times: {} }, { e: at }), false)  // waiting etc. always shows
    assert.equal(AG.isHidden(idle("x", 1), hidden), false)                          // never hidden
    const list = [idle("a", at - 5e3), idle("b", null), idle("c", at + 5e3), { key: "d", status: "working", times: {} }]
    assert.deepEqual(JSON.parse(JSON.stringify(AG.keepHidden(hidden, list, now))), { a: at, b: at, gone: at })
    assert.deepEqual(JSON.parse(JSON.stringify(AG.loadHidden({ "ok-1": at, "../x": at, fut: now + 1e9, s: "1", n: null }, now))), { "ok-1": at })
    assert.equal(Object.keys(AG.loadHidden([], now)).length, 0)
    assert.equal(AG.hiddenLabel(1), "1 idle session hidden")
    assert.equal(AG.hiddenLabel(3), "3 idle sessions hidden")
})
const NR = load("NotifRules.js")
const js = v => JSON.parse(JSON.stringify(v))   // arrays from the vm context → this realm
test("notif rules: matcher", () => {
    assert.equal(NR.ruleFor([{ app: "Discord", action: "silent" }], "discord"), "silent")
    assert.equal(NR.ruleFor([{ app: "*cord*", action: "hide" }], "Discord PTB"), "hide")
    assert.equal(NR.ruleFor([{ app: "a.b", action: "silent" }], "axb"), "normal")
    assert.equal(NR.ruleFor([{ app: "x", action: "bogus" }], "x"), "normal")
    assert.equal(NR.ruleFor(null, "x"), "normal")
})
test("notif rules: mute wins over an earlier normal wildcard", () => {
    const r = js(NR.mute([{ app: "*", action: "normal" }], "Test A"))
    assert.deepEqual(r, [{ app: "Test A", action: "silent" }, { app: "*", action: "normal" }])
    assert.equal(NR.ruleFor(r, "Test A"), "silent")
    assert.equal(NR.ruleFor(r, "Other"), "normal")
    // a shadowed exact rule moves up instead of doubling
    const r2 = js(NR.mute([{ app: "*", action: "normal" }, { app: "test a", action: "hide" }], "Test A"))
    assert.deepEqual(r2, [{ app: "Test A", action: "hide" }, { app: "*", action: "normal" }])
})
test("notif rules: mute keeps hide, appends, ignores unknown", () => {
    assert.deepEqual(js(NR.mute([{ app: "niri", action: "hide" }], "Niri")), [{ app: "niri", action: "hide" }])
    assert.deepEqual(js(NR.mute([], "a")), [{ app: "a", action: "silent" }])
    assert.deepEqual(js(NR.mute([{ app: "a", action: "normal" }], "A")), [{ app: "a", action: "silent" }])
    assert.deepEqual(js(NR.mute([{ app: "*cord", action: "silent" }], "discord")), [{ app: "*cord", action: "silent" }])
    assert.deepEqual(js(NR.mute([], "Unknown")), [])
    assert.deepEqual(js(NR.mute([], "  ")), [])
})
test("notif rules: unmute exact, hide, wildcard, rule as written", () => {
    assert.deepEqual(js(NR.unmute([{ app: "a", action: "silent" }, { app: "b", action: "silent" }], "A")), [{ app: "b", action: "silent" }])
    assert.deepEqual(js(NR.unmute([{ app: "niri", action: "hide" }], "niri")), [])
    const w = js(NR.unmute([{ app: "*discord*", action: "silent" }], "Discord"))
    assert.deepEqual(w, [{ app: "Discord", action: "normal" }, { app: "*discord*", action: "silent" }])
    assert.equal(NR.ruleFor(w, "Discord"), "normal")
    assert.equal(NR.ruleFor(w, "discord ptb"), "silent")
    assert.deepEqual(js(NR.unmute([{ app: "*discord*", action: "silent" }, { app: "x", action: "hide" }], "*discord*")), [{ app: "x", action: "hide" }])
})
test("notif rules: muted list", () => {
    assert.deepEqual(js(NR.muted([{ app: "a", action: "silent" }, { app: "A", action: "hide" }, { app: "b", action: "normal" }, { app: "*x*", action: "hide" }, null])),
                     [{ app: "a", action: "silent" }, { app: "*x*", action: "hide" }])
})
test("notif rules: undo", () => {
    const before = [{ app: "*", action: "normal" }, { app: "k", action: "hide" }]
    const after = js(NR.mute(before, "Test A"))
    assert.deepEqual(js(NR.undo(after, before, after, "Test A")), before)
    // changed elsewhere meanwhile: only the mute goes
    const changed = after.concat([{ app: "z", action: "silent" }])
    assert.deepEqual(js(NR.undo(changed, before, after, "Test A")), before.concat([{ app: "z", action: "silent" }]))
    // a moved exact rule comes back where it was
    const b2 = [{ app: "*", action: "normal" }, { app: "test a", action: "normal" }]
    const a2 = js(NR.mute(b2, "Test A"))
    assert.deepEqual(js(NR.undo(a2.concat([{ app: "q", action: "hide" }]), b2, a2, "Test A")), b2.concat([{ app: "q", action: "hide" }]))
})
test("notif rules: valid names", () => {
    assert.equal(NR.validName("Discord"), "")
    assert.notEqual(NR.validName(""), "")
    assert.notEqual(NR.validName("x".repeat(201)), "")
    assert.notEqual(NR.validName("a\nb"), "")
})
// ── Split DNS (services/lib/SplitDns.js, spec 006) ─────────────────────────
const SD = load("SplitDns.js")
const fx = n => readFileSync(join(dirname(fileURLToPath(import.meta.url)), "fixtures", "resolved", n), "utf8")
const wgProfile = extra => Object.assign({
    "connection.id": "test-wg", "ipv4.method": "manual", "ipv6.method": "disabled",
    "ipv4.dns": "", "ipv6.dns": "", "ipv4.dns-search": "", "ipv6.dns-search": "",
    "ipv4.never-default": "yes", "ipv4.dns-priority": "0"
}, extra ?? {})
test("split dns: split plain and routed", () => {
    const s = js(SD.splitSearch(["corp.example.net", "~example.com"]))
    assert.deepEqual(s, { routed: ["example.com"], plain: ["corp.example.net"], all: false })
    assert.equal(SD.splitSearch(["~."]).all, true)
    assert.deepEqual(js(SD.splitSearch(["~example.com", "~Example.com."]).routed), ["example.com"])
})
test("split dns: merge keeps plain entries and their order", () => {
    assert.deepEqual(js(SD.mergeSearch(["corp.example.net", "~example.com"], ["example.com", "2.0.192.in-addr.arpa"], false)),
                     ["corp.example.net", "~example.com", "~2.0.192.in-addr.arpa"])
    assert.deepEqual(js(SD.mergeSearch(["~example.com", "corp.example.net"], [], false)), ["corp.example.net"])
    assert.deepEqual(js(SD.mergeSearch(["corp.example.net"], ["~example.com"], false)), js(SD.mergeSearch(["corp.example.net"], ["example.com"], false)))
    // unchanged input → identical output (no phantom edit)
    assert.deepEqual(js(SD.mergeSearch(["~Example.com", "a.example.net"], ["example.com"], false)), ["~Example.com", "a.example.net"])
})
test("split dns: ~. is All lookups", () => {
    assert.deepEqual(js(SD.mergeSearch(["corp.example.net"], [], true)), ["corp.example.net", "~."])
    assert.equal(SD.modeOf(wgProfile({ "ipv4.dns-search": "~.,~example.com" })), "all")
    assert.deepEqual(js(SD.mergeSearch(["~.", "~example.com"], ["example.com"], false)), ["~example.com"])
})
test("split dns: mode from the four stored shapes", () => {
    assert.equal(SD.modeOf(wgProfile({ "ipv4.dns-search": "~." })), "all")
    assert.equal(SD.modeOf(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "corp.example.net,~example.com" })), "domains")
    assert.equal(SD.modeOf(wgProfile({ "ipv4.dns": "192.0.2.1" })), "off")
    assert.equal(SD.modeOf(wgProfile({ "ipv4.dns-search": "corp.example.net" })), "off")
    assert.equal(SD.modeOf(wgProfile({ "ipv6.method": "auto", "ipv6.dns-search": "~example.com" })), "domains")
})
test("split dns: what each mode writes", () => {
    const p = wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "corp.example.net,~example.com" })
    assert.deepEqual(js(SD.writeChanges(p, { mode: "off" })), { "ipv4.dns-search": "corp.example.net" })
    assert.deepEqual(js(SD.writeChanges(p, { mode: "off", clearServers: true })), { "ipv4.dns": "", "ipv4.dns-search": "corp.example.net" })
    assert.deepEqual(js(SD.writeChanges(wgProfile(), { mode: "domains", servers: ["192.0.2.1"], domains: ["example.com"] })),
                     { "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~example.com" })
    assert.deepEqual(js(SD.writeChanges(wgProfile(), { mode: "all", servers: ["192.0.2.1"], domains: [] })),
                     { "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~." })
})
test("split dns: IPv6 servers and IPv4 off", () => {
    const p6 = wgProfile({ "ipv6.method": "manual" })
    assert.deepEqual(js(SD.writeChanges(p6, { mode: "domains", servers: ["192.0.2.1", "2001:db8::53"], domains: ["example.com"] })),
                     { "ipv4.dns": "192.0.2.1", "ipv6.dns": "2001:db8::53", "ipv4.dns-search": "~example.com" })
    const no4 = wgProfile({ "ipv4.method": "disabled", "ipv6.method": "manual" })
    assert.deepEqual(js(SD.writeChanges(no4, { mode: "domains", servers: ["2001:db8::53"], domains: ["example.com"] })),
                     { "ipv4.dns": "", "ipv6.dns": "2001:db8::53", "ipv6.dns-search": "~example.com" })
    // routed entries set by hand on the other family go
    const both = wgProfile({ "ipv6.method": "manual", "ipv6.dns-search": "~example.com,v6.example.net" })
    assert.equal(SD.writeChanges(both, { mode: "domains", servers: [], domains: ["example.com"] })["ipv6.dns-search"], "v6.example.net")
})
test("split dns: domain check and reverse zones", () => {
    for (const d of ["example.com", "~example.com", "2.0.192.in-addr.arpa", "8.b.d.0.1.0.0.2.ip6.arpa", ".", "~."]) assert.equal(SD.domainOk(d), "", d)
    for (const d of ["", "~", "a b", "-x.example.com", "exa mple"]) assert.notEqual(SD.domainOk(d), "", d)
    assert.deepEqual(js(SD.reverseZone("192.0.2.1")), { zone: "2.0.192.in-addr.arpa", net: "192.0.2.0/24" })
    assert.equal(SD.reverseZone("2001:db8::1"), null)
})
test("split dns: resolved status (recorded)", () => {
    const all = SD.parseStatus(fx("status-all.json"))
    assert.equal(all.ok, true)
    assert.equal(all.global.resolvConfMode, "uplink")
    const eno = SD.findLink(all, "eno1")
    assert.deepEqual(js(eno), { ifname: "eno1", defaultRoute: true, current: "192.0.2.53", servers: ["192.0.2.53"], routed: [], plain: ["example.com"] })
    assert.equal(SD.usedFor(eno), "every")
    assert.equal(SD.usedFor(SD.findLink(all, "docker0")), "nothing")
    const one = SD.parseStatus(fx("status-eno1.json"))
    assert.equal(one.global, null)
    assert.deepEqual(js(one.links[0]), js(eno))
    const txt = SD.parseStatusText(fx("status-all.txt"))
    assert.equal(txt.global.resolvConfMode, "uplink")
    assert.deepEqual(js(SD.findLink(txt, "eno1")), js(eno))
    assert.equal(SD.findLink(txt, "wlan0").defaultRoute, false)
    assert.equal(SD.parseStatus("not json").ok, false)
})
test("split dns: WireGuard link (synthetic)", () => {
    const before = SD.findLink(SD.parseStatus(fx("status-wg-before.synthetic.json")), "test-wg")
    assert.equal(SD.usedFor(before), "nothing")
    const after = SD.findLink(SD.parseStatus(fx("status-wg-after.synthetic.json")), "test-wg")
    assert.equal(SD.usedFor(after), "domains")
    assert.equal(SD.usedForText(after), "only example.com")
    const st = SD.state(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~example.com" }))
    assert.equal(SD.drift(st, after), "")
    assert.notEqual(SD.drift(st, before), "")
    assert.equal(SD.drift(st, null), "")
})
test("split dns: resolvectl query (recorded)", () => {
    const q = js(SD.parseQuery(0, fx("query-eno1.txt"), ""))
    assert.equal(q.ok, true)
    assert.deepEqual(q.links, ["eno1"])
    assert.deepEqual(q.addresses.map(a => a.address), ["198.51.100.10", "198.51.100.11"])
    assert.equal(q.ms, 19.6)
    const wg = js(SD.parseQuery(0, fx("query-wg.synthetic.txt"), ""))
    assert.deepEqual(wg.links, ["test-wg"])
    const nf = js(SD.parseQuery(1, "", fx("query-notfound.txt")))
    assert.equal(nf.ok, false)
    assert.equal(nf.error, "No such name (NXDOMAIN)")
    assert.match(SD.parseQuery(1, "", "x: resolve call failed: 'x' does not have any RR of the requested type", true).error, /AAAA lookups are refused/)
    assert.match(SD.parseQuery(1, "", "x: resolve call failed: Connection timed out").error, /timed out/)
    assert.equal(SD.refusesAaaa("[Resolve]\nRefuseRecordTypes=AAAA\n"), true)
    assert.equal(SD.refusesAaaa("[Resolve]\n#RefuseRecordTypes=AAAA\n"), false)
})
test("split dns: warnings", () => {
    const ids = ctx => js(SD.warnings(ctx)).map(w => w.id)
    const status = SD.parseStatus(fx("status-wg-after.synthetic.json"))
    const dom = SD.state(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~example.com" }))
    assert.deepEqual(ids({ st: dom, dnsMode: "systemd-resolved", status: null }), [])
    assert.ok(ids({ st: dom, dnsMode: "default" }).includes("mode"))
    assert.ok(ids({ st: dom, globalDnsOn: true }).includes("global"))
    assert.ok(ids({ st: SD.state(wgProfile({ "ipv4.dns": "192.0.2.1" })) }).includes("unused"))
    assert.ok(!ids({ st: SD.state(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.never-default": "no" })) }).includes("unused"))
    assert.ok(ids({ st: SD.state(wgProfile({ "ipv4.dns-search": "~example.com" })) }).includes("noserver"))
    assert.ok(!ids({ st: SD.state(wgProfile({ "ipv4.dns-search": "~example.com" })), peerDns: ["192.0.2.9"] }).includes("noserver"))
    assert.ok(ids({ st: SD.state(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~." })) }).includes("allnd"))
    const w = ids({ st: dom, status: status, tunnelIf: "test-wg" })
    assert.ok(w.includes("other:eno1"), w.join())
    assert.ok(w.includes("stub"))
    assert.ok(ids({ st: SD.state(wgProfile({ "ipv4.dns-priority": "-50" })) }).includes("prio"))
})
test("split dns: summary line", () => {
    const st = SD.state(wgProfile({ "ipv4.dns": "192.0.2.1", "ipv4.dns-search": "~example.com" }))
    assert.equal(SD.summary(st, "test-wg"), "*.example.com → 192.0.2.1 through test-wg. Everything else: your normal DNS.")
})

// ── Wi-Fi with a login (services/lib/EapLogin.js, spec 007) ────────────────
// Neutral values only: this file goes to the public dotfiles repo.
const EL = load("EapLogin.js")
const eapFx = n => readFileSync(join(dirname(fileURLToPath(import.meta.url)), "fixtures", "eap", n), "utf8")
const USER = "student@example.org", PASS = "correct horse battery"
test("eap login: security kinds", () => {
    for (const n of ["WpaEap", "Wpa2Eap"]) assert.equal(EL.securityKind(n), "login", n)
    for (const n of ["Wpa3SuiteB192", "Leap", "DynamicWep"]) assert.equal(EL.securityKind(n), "unsupported", n)
    for (const n of ["WpaPsk", "Wpa2Psk", "Sae", "StaticWep"]) assert.equal(EL.securityKind(n), "personal", n)
    assert.equal(EL.securityKind("Open"), "open")
    assert.equal(EL.kindFromSecurityColumn("WPA2 802.1X"), "login")
    assert.equal(EL.kindFromSecurityColumn("WPA1 WPA2 802.1X"), "login")
    assert.equal(EL.kindFromSecurityColumn("WPA2"), "personal")
    assert.equal(EL.kindFromSecurityColumn(""), "open")
    assert.equal(EL.kindFromSecurityColumn("--"), "open")
    assert.equal(EL.kindFromKeyMgmt("wpa-eap"), "login")
    assert.equal(EL.kindFromKeyMgmt("wpa-eap-suite-b-192"), "unsupported")
    assert.equal(EL.kindFromKeyMgmt("wpa-psk"), "personal")
    assert.equal(EL.kindFromKeyMgmt("sae"), "personal")
    assert.equal(EL.kindFromKeyMgmt("--"), "open")
})
test("eap login: wifi list (synthetic)", () => {
    const l = js(EL.parseWifiList(eapFx("wifi-list.synthetic.txt")))
    assert.deepEqual(l.map(e => e.ssid), ["HomeNet", "ExampleNet", "Cafe:Free", "SuiteNet"])
    assert.equal(l[1].signal, 72)
    assert.equal(l[1].kind, "login")
    assert.equal(l[2].kind, "open")
})
test("eap login: saved profiles and loginFor", () => {
    const out = "@@u-1\n802-11-wireless.ssid:ExampleNet\n802-11-wireless-security.key-mgmt:wpa-eap\n802-1x.identity:" + USER + "\n802-1x.password-flags:0 (none)\n"
        + "@@u-2\n802-11-wireless.ssid:HomeNet\n802-11-wireless-security.key-mgmt:wpa-psk\n"
        + "@@u-3\n802-11-wireless.ssid:ExampleNet\n802-11-wireless-security.key-mgmt:wpa-eap\n802-1x.identity:other@example.org\n802-1x.password-flags:2 (not saved)\n"
    const l = js(EL.parseWifiLogins(out))
    assert.deepEqual(l["u-1"], { ssid: "ExampleNet", mgmt: "wpa-eap", identity: USER, flags: 0 })
    assert.equal(l["u-2"].identity, "")
    assert.equal(l["u-3"].flags, 2)
    const conns = [{ uuid: "u-1", name: "ExampleNet", timestamp: 100 }, { uuid: "u-2", name: "HomeNet", timestamp: 300 }, { uuid: "u-3", name: "ExampleNet (login)", timestamp: 200 }]
    assert.equal(EL.loginFor("ExampleNet", l, conns).uuid, "u-3")
    assert.equal(EL.loginFor("Nope", l, conns), null)
})
test("eap login: secret and stdin keys", () => {
    for (const k of ["802-11-wireless-security.psk", "802-1x.password", "802-1x.password-raw", "802-1x.private-key-password",
                     "802-1x.phase2-private-key-password", "802-1x.pin", "vpn.secrets", "wireguard.private-key", "802-11-wireless-security.wep-key0"])
        assert.ok(EL.isSecretKey(k), k)
    for (const k of ["802-1x.password-flags", "802-11-wireless-security.psk-flags", "802-1x.identity", "802-1x.eap", "connection.id"])
        assert.ok(!EL.isSecretKey(k), k)
    assert.ok(EL.isStdinKey("802-1x.identity"))
    assert.ok(EL.isStdinKey("802-1x.anonymous-identity"))
    assert.ok(EL.isStdinKey("802-1x.password"))
    assert.ok(!EL.isStdinKey("802-1x.domain-suffix-match"))
})
test("eap login: which changes need one edit session", () => {
    assert.ok(EL.needsEditSession({ "802-1x.identity": USER }))
    assert.ok(EL.needsEditSession({ "802-11-wireless-security.key-mgmt": "wpa-eap" }))
    assert.ok(EL.needsEditSession({ remove: "802-11-wireless-security 802-1x" }))
    assert.ok(!EL.needsEditSession({ "802-11-wireless-security.key-mgmt": "sae", "802-11-wireless-security.psk": PASS }))
    assert.ok(!EL.needsEditSession({ remove: "802-11-wireless-security" }))
    assert.ok(!EL.needsEditSession({ "ipv4.dns": "192.0.2.1" }))
    assert.deepEqual(js(EL.modifyArgs({ "ipv4.dns": "192.0.2.1", remove: "802-11-wireless-security 802-1x" })),
                     ["ipv4.dns", "192.0.2.1", "remove", "802-11-wireless-security", "remove", "802-1x"])
    assert.deepEqual(js(EL.modifyArgs({ remove: "802-11-wireless-security" })), ["remove", "802-11-wireless-security"])
})
test("eap login: the edit session lines", () => {
    const peap = EL.newProfileChanges("ExampleNet", false, { identity: USER }, PASS)
    const t = EL.editLines(peap, true)
    assert.equal(t.error, "")
    const lines = t.text.trim().split("\n")
    for (const l of ["set 802-11-wireless.ssid ExampleNet", "set 802-11-wireless.hidden no", "set connection.autoconnect no",
                     "set 802-11-wireless-security.key-mgmt wpa-eap", "set 802-1x.eap peap", "set 802-1x.phase2-auth mschapv2",
                     "set 802-1x.system-ca-certs yes", "set 802-1x.identity " + USER, "set 802-1x.password " + PASS,
                     "set 802-1x.password-flags 0"])
        assert.ok(lines.includes(l), l)
    assert.deepEqual(lines.slice(-2), ["save", "quit"])
    assert.ok(!lines.some(l => l.startsWith("remove")), "a new profile clears nothing")
    // TTLS + PAP + CA file + domain + outer identity, password not saved
    const ttls = EL.newProfileChanges("ExampleNet", true, { method: "ttls", inner: "pap", cert: "file", caFile: "/home/u/ca.pem",
                                                           domain: "radius.example.org", outer: "anonymous@example.org", identity: USER, savePassword: false }, PASS)
    const t2 = EL.editLines(ttls, true).text
    for (const l of ["set 802-1x.eap ttls", "set 802-1x.phase2-auth pap", "set 802-1x.system-ca-certs no", "set 802-1x.ca-cert /home/u/ca.pem",
                     "set 802-1x.domain-suffix-match radius.example.org", "set 802-1x.anonymous-identity anonymous@example.org",
                     "set 802-1x.password-flags 2", "set 802-11-wireless.hidden yes"])
        assert.ok(t2.includes(l + "\n"), l)
    assert.ok(!t2.includes(PASS), "a password that isn't saved isn't written")
    // a saved profile: switching PSK → Enterprise clears the PSK in the same session
    const sw = Object.fromEntries(js(EL.loginKeys({ identity: USER })))
    sw["802-11-wireless-security.psk"] = ""
    const t3 = EL.editLines(sw, false).text
    assert.ok(t3.includes("remove 802-11-wireless-security.psk\n"))
    assert.ok(t3.includes("remove 802-1x.domain-suffix-match\n"))
    // whole settings first
    assert.ok(EL.editLines({ "802-11-wireless-security.key-mgmt": "wpa-psk", remove: "802-1x" }, false).text.startsWith("remove 802-1x\n"))
    // line breaks refused
    assert.notEqual(EL.editLines({ "802-1x.password": "a\nset connection.id x" }, false).error, "")
    assert.notEqual(EL.editLines({ "802-1x.identity": "a\rb" }, false).error, "")
})
test("eap login: no username or password ever on argv", () => {
    const users = [USER, "EXAMPLE\\student", "student", "s p a c e", "ünïcødé@example.org", "a:b", "-x", "$(id)"]
    const pws = [PASS, " leading", "trailing ", "pa:ss", "-n", "%s%n", "' \" `", "pässwörd", "x".repeat(200)]
    const script = "SCRIPT"
    for (const u of users) for (const p of pws) for (const form of [{ identity: u }, { identity: u, method: "ttls", inner: "pap", cert: "file", caFile: "/c.pem", domain: "radius.example.org", outer: "anonymous@example.org" }]) {
        for (const mode of ["new", "saved", "once"]) {
            const argv = js(EL.jobArgv(script, mode, mode === "new" ? EL.uniqueName("ExampleNet", []) : "aaaaaaaa-0000-4000-8000-000000000009", "ExampleNet", false))
            const inner = js(EL.editArgv(mode, argv[5]))
            for (const a of argv.concat(inner)) {
                // short values can't be told from "con-name" etc. by substring: exact match there
                assert.ok(a !== u && (u.length < 4 || !a.includes(u)), "username in argv: " + a)
                assert.ok(a !== p && (p.length < 4 || !a.includes(p)), "password in argv: " + a)
            }
        }
        // the plain modify path never gets them either
        const args = js(EL.modifyArgs(Object.assign(Object.fromEntries(js(EL.loginKeys(form))), { "802-1x.password": p }), EL.isStdinKey))
        assert.ok(!args.includes(u) && !args.includes(p))
    }
    assert.deepEqual(js(EL.editArgv("new", "ExampleNet")), ["nmcli", "connection", "edit", "type", "wifi", "con-name", "ExampleNet"])
    assert.deepEqual(js(EL.editArgv("saved", "u-1")), ["nmcli", "connection", "edit", "u-1"])
})
test("eap login: profile ↔ form", () => {
    const f = js(EL.formFromSettings({ "802-1x.eap": "ttls", "802-1x.phase2-auth": "pap", "802-1x.ca-cert": "file:///home/u/ca.pem",
                                       "802-1x.system-ca-certs": "no", "802-1x.domain-suffix-match": "radius.example.org",
                                       "802-1x.anonymous-identity": "--", "802-1x.identity": USER, "802-1x.password-flags": "2 (not saved)" }))
    assert.deepEqual(f, { method: "ttls", inner: "pap", cert: "file", caFile: "/home/u/ca.pem", domain: "radius.example.org", outer: "",
                          identity: USER, savePassword: false })
    assert.equal(EL.formFromSettings({ "802-1x.eap": "peap", "802-1x.system-ca-certs": "yes", "802-1x.password-flags": "0 (none)" }).cert, "system")
    assert.equal(EL.formFromSettings({ "802-1x.eap": "peap", "802-1x.system-ca-certs": "no", "802-1x.ca-cert": "--" }).cert, "none")
    assert.deepEqual(js(EL.innerOptions("peap", true)).map(o => o.value), ["mschapv2", "pap"])
    assert.deepEqual(js(EL.innerOptions("ttls", true)).map(o => o.value), ["mschapv2", "pap", "mschap", "gtc"])
})
test("eap login: unique profile names", () => {
    assert.equal(EL.uniqueName("ExampleNet", ["HomeNet"]), "ExampleNet")
    assert.equal(EL.uniqueName("ExampleNet", ["ExampleNet"]), "ExampleNet (login)")
    assert.equal(EL.uniqueName("ExampleNet", ["ExampleNet", "ExampleNet (login)"]), "ExampleNet (login 2)")
})
test("eap login: scrubbing", () => {
    assert.equal(EL.scrub("bad " + PASS + " and " + PASS, [PASS]), "bad •••• and ••••")
    assert.equal(EL.scrub("x a.b*c y", ["a.b*c"]), "x •••• y")
    assert.equal(EL.scrub("pw ab user abc", ["ab", "abc"]), "pw •••• user ••••")
    assert.equal(EL.scrub("short 1 pw", ["1"]), "short •••• pw")
    assert.equal(EL.scrub("nothing", ["", null, undefined]), "nothing")
    assert.equal(EL.scrub(eapFx("edit-error.synthetic.txt"), [USER]).includes(USER), false)
})
test("eap login: error kinds (synthetic)", () => {
    assert.equal(EL.errorKind("up", eapFx("up-wrong-login.synthetic.txt"), "ExampleNet").text, "Login failed: check username and password.")
    assert.equal(EL.errorKind("up", eapFx("up-certificate.synthetic.txt"), "ExampleNet").kind, "certificate")
    assert.deepEqual(js(EL.errorKind("up", eapFx("up-unreachable.synthetic.txt"), "ExampleNet")), { kind: "unreachable", text: "Couldn't reach ExampleNet." })
    const o = js(EL.errorKind("up", eapFx("up-other.synthetic.txt"), "ExampleNet"))
    assert.equal(o.kind, "other")
    assert.ok(o.text.startsWith("Connection activation failed: IP configuration"))
    const e = js(EL.errorKind("edit", EL.scrub(eapFx("edit-error.synthetic.txt"), [USER]), "ExampleNet"))
    assert.equal(e.kind, "other")
    assert.equal(e.text, "failed to set 'identity' property: invalid value '••••'")
})
test("eap login: form checks", () => {
    assert.equal(EL.validate({ identity: "" }, PASS, { needPassword: true }).problem, "Enter your username")
    assert.equal(EL.validate({ identity: USER }, "", { needPassword: true }).problem, "Enter your password")
    assert.equal(EL.validate({ identity: USER }, "", {}).problem, "")
    assert.equal(EL.validate({ identity: USER, cert: "file", caFile: "" }, PASS, {}).problem, "Pick the certificate file")
    assert.equal(EL.validate({ identity: USER, cert: "file", caFile: "/c.pem" }, PASS, { fileOk: false }).problem, "Can't read /c.pem")
    assert.equal(EL.validate({ identity: USER, cert: "file", caFile: "/c.pem" }, PASS, {}).problem, "")
    assert.equal(EL.validate({ identity: USER }, "a\nb", {}).problem, "A password or username can't contain a line break")
    assert.deepEqual(js(EL.validate({ identity: USER, cert: "none" }, PASS, {}).warnings).map(w => w.id), ["dont-check"])
    assert.deepEqual(js(EL.validate({ identity: USER }, PASS, {}).warnings).map(w => w.id), ["no-domain"])
    assert.deepEqual(js(EL.validate({ identity: USER, domain: "radius.example.org" }, PASS, {}).warnings), [])
})
// ── Encrypted DNS (services/lib/EncryptedDns.js, spec 008) ─────────────────
const ED = load("EncryptedDns.js")
const edFx = n => readFileSync(join(dirname(fileURLToPath(import.meta.url)), "fixtures", "encdns", n), "utf8")
const edState = n => ED.proxyState(ED.parseRead(edFx(n)))
const U1 = "11111111-1111-4111-8111-111111111111", U2 = "22222222-2222-4222-8222-222222222222"
test("encdns: toml reading", () => {
    // upstream's example: server_names is commented out, listen is the default
    assert.deepEqual(js(ED.parseToml(edFx("default.toml"))), { serverNames: null, listen: ["127.0.0.1:53"] })
    // hand-edited: several lines, both quote kinds, comments; keys after a [section] don't count
    assert.deepEqual(js(ED.parseToml(edFx("own.synthetic.toml"))),
                     { serverNames: ["cloudflare", "quad9-dnscrypt-ip4-filter-pri"], listen: ["127.0.0.1:53", "[::1]:53"] })
    assert.deepEqual(js(ED.parseToml("server_names   =   [ 'a' ,  'b' ]\nlisten_addresses=[]\n")), { serverNames: ["a", "b"], listen: [] })
    assert.deepEqual(js(ED.parseToml("")), { serverNames: null, listen: null })
    assert.deepEqual(js(ED.parseToml("[x]\nserver_names = ['a']\n")), { serverNames: null, listen: null })
    assert.deepEqual(js(ED.parseToml("  ## server_names = ['a']\n#listen_addresses = ['b']\n")), { serverNames: null, listen: null })
    assert.deepEqual(js(ED.parseToml("server_names = ['a#b'] # c\n")), { serverNames: ["a#b"], listen: null })
})
test("encdns: ss output", () => {
    const l = js(ED.parseSs('UNCONN 0 0 127.0.0.53%lo:53 0.0.0.0:*\nUNCONN 0 0 127.0.0.1:53 0.0.0.0:* users:(("dnsmasq",pid=7,fd=4))\nLISTEN 0 4096 [::]:53 [::]:*\n', "udp"))
    assert.deepEqual(l.map(x => x.addr + "|" + x.port + "|" + x.program), ["127.0.0.53|53|", "127.0.0.1|53|dnsmasq", "::|53|"])
    assert.equal(l[1].pid, 7)
    assert.deepEqual(l.map(x => ED.takes53(x)), [false, true, true])
    assert.deepEqual(js(ED.parseSs("", "tcp")), [])
})
test("encdns: recorded desktop read = not installed", () => {
    const r = ED.parseRead(edFx("read-missing.txt"))
    assert.equal(r.installed, false)
    assert.equal(r.service.enabled, "not-found")
    assert.equal(r.tomlMissing, true)
    assert.ok(r.listeners.length >= 10)
    assert.equal(r.listeners.filter(l => ED.takes53(l)).length, 0)
    const st = ED.proxyState(r)
    assert.equal(st.kind, "missing")
    assert.equal(ED.nextStep(st), "install")
    assert.equal(ED.proxyLabel(st), "Not installed")
    assert.equal(ED.proxyState(null).kind, "missing")
})
test("encdns: proxy states", () => {
    let st = edState("read-installed-default.synthetic.txt")
    assert.equal(st.kind, "unconfigured")            // resolved's stub on 127.0.0.53 doesn't count as taken
    assert.equal(ED.nextStep(st), "setup")
    assert.equal(st.detail, "No server chosen yet")
    st = edState("read-stopped.synthetic.txt")
    assert.deepEqual([st.kind, st.own, st.provider, st.unit], ["stopped", false, "cloudflare", "dnscrypt-proxy.service"])
    assert.equal(ED.nextStep(st), "start")
    st = edState("read-running.synthetic.txt")
    assert.deepEqual([st.kind, st.own, ED.proxyRuns(st)], ["running", false, true])
    assert.equal(ED.proxyLabel(st), "Running on 127.0.0.1:53")
    st = edState("read-own-running.synthetic.txt")
    assert.deepEqual([st.kind, st.own, st.provider], ["running", true, ""])
    assert.equal(ED.proxyLabel(st), "Running (your own config)")
    assert.equal(ED.nextStep(st), "")
    st = edState("read-port-taken.synthetic.txt")
    assert.deepEqual([st.kind, st.taker], ["portTaken", "dnsmasq"])
    assert.equal(ED.nextStep(st), "")
    assert.match(ED.stepRefusal(st, "setup"), /dnsmasq already listens/)
    assert.match(ED.stepRefusal(st, "start"), /dnsmasq already listens/)
    st = edState("read-socket.synthetic.txt")
    assert.deepEqual([st.kind, st.socket, st.unit], ["running", true, "dnscrypt-proxy.socket"])
    st = edState("read-unreadable.synthetic.txt")
    assert.deepEqual([st.kind, st.detail], ["running", "The config file can't be read"])
    // running without a listener; an unnamed listener while stopped is someone else's
    const r = ED.parseRead(edFx("read-running.synthetic.txt"))
    assert.equal(ED.proxyState(Object.assign({}, r, { listeners: [] })).kind, "deaf")
    const s = ED.parseRead(edFx("read-stopped.synthetic.txt"))
    const taken = ED.proxyState(Object.assign({}, s, { listeners: r.listeners }))
    assert.deepEqual([taken.kind, taken.taker], ["portTaken", ""])
    assert.match(ED.proxyDesc(taken), /^Another program listens/)
    // not installed, port taken: no Install offered
    const m = ED.proxyState(Object.assign({}, ED.parseRead(edFx("read-missing.txt")), { listeners: ED.parseRead(edFx("read-port-taken.synthetic.txt")).listeners }))
    assert.deepEqual([m.kind, m.taker, ED.nextStep(m)], ["missing", "dnsmasq", ""])
    assert.notEqual(ED.stepRefusal(m, "install"), "")
    assert.equal(ED.stepRefusal(edState("read-stopped.synthetic.txt"), "start"), "")
    assert.notEqual(ED.stepRefusal(edState("read-missing.txt"), "start"), "")
})
test("encdns: setup values and the provider allowlist", () => {
    assert.deepEqual(js(ED.setupArgs("cloudflare", false)), { ok: true, error: "", serverNames: "['cloudflare']", listen: "['127.0.0.1:53']" })
    assert.deepEqual(js(ED.setupArgs("quad9", true)), { ok: true, error: "", serverNames: "['quad9-doh-ip4-port443-filter-pri']", listen: "" })
    for (const bad of ["", "google", "constructor", "toString", "__proto__", "cloudflare'; rm -rf /"]) {
        assert.equal(ED.setupArgs(bad, false).ok, false, bad)
        assert.equal(ED.provider(bad), null, bad)
        assert.equal(ED.onChanges("dot", bad, {}), null, bad)
    }
    assert.equal(ED.startCommand("dnscrypt-proxy.service"), "sudo systemctl enable --now -- dnscrypt-proxy.service")
    assert.equal(ED.startCommand("sshd.service"), "")
    assert.equal(ED.shellQuote("a'b"), "'a'\\''b'")
})
test("encdns: a profile's mode from its keys", () => {
    const p = ED.parseProfiles(edFx("profiles.txt"))
    assert.deepEqual(Object.keys(p), [U1, U2])
    assert.equal(ED.modeOf(p[U1]).mode, "own")
    assert.deepEqual(js(ED.modeOf(p[U1]).servers), ["192.0.2.53"])
    assert.deepEqual([ED.modeOf(p[U2]).mode, ED.modeOf(p[U2]).on], ["auto", false])
    const k = o => Object.assign({ "ipv4.method": "auto", "ipv6.method": "auto", "ipv4.dns": "", "ipv6.dns": "", "ipv4.ignore-auto-dns": "no", "ipv6.ignore-auto-dns": "no", "connection.dns-over-tls": "-1" }, o)
    assert.equal(ED.modeOf(k({ "ipv4.dns": "127.0.0.1", "ipv4.ignore-auto-dns": "yes" })).mode, "proxy")
    assert.equal(ED.modeOf(k({ "ipv4.dns": "127.0.0.1", "ipv6.dns": "::1", "ipv4.ignore-auto-dns": "yes", "connection.dns-over-tls": "0" })).mode, "proxy")
    assert.equal(ED.modeOf(k({ "ipv4.dns": "127.0.0.1" })).mode, "own")                       // the network's DNS still used
    assert.equal(ED.modeOf(k({ "ipv4.dns": "127.0.0.1,192.0.2.53", "ipv4.ignore-auto-dns": "yes" })).mode, "own")
    let st = ED.modeOf(k({ "ipv4.dns": "1.1.1.1#cloudflare-dns.com,1.0.0.1#cloudflare-dns.com", "connection.dns-over-tls": "2" }))
    assert.deepEqual([st.mode, st.provider, st.on], ["dot", "cloudflare", true])
    st = ED.modeOf(k({ "ipv4.dns": "9.9.9.9, 149.112.112.112", "connection.dns-over-tls": "2 (yes)" }))
    assert.deepEqual([st.mode, st.provider], ["dot", "quad9"])
    st = ED.modeOf(k({ "ipv4.dns": "192.0.2.7#dns.example.com", "connection.dns-over-tls": "yes" }))
    assert.deepEqual([st.mode, st.provider], ["dot", ""])
    assert.equal(ED.modeOf(k({ "ipv4.dns": "1.1.1.1", "connection.dns-over-tls": "opportunistic" })).mode, "dotOpportunistic")
    assert.equal(ED.modeOf(k({ "ipv4.dns": "192.0.2.53", "connection.dns-over-tls": "2" })).mode, "own")   // strict, but no known server
    assert.equal(ED.modeOf(k({ "ipv4.dns": "1.1.1.1" })).mode, "own")                         // provider, but not encrypted
    assert.equal(ED.modeOf(undefined).mode, "auto")
    for (const [v, n] of [["-1", -1], ["0", 0], ["1", 1], ["2", 2], ["default", -1], ["no", 0], ["opportunistic", 1], ["yes", 2], ["2 (yes)", 2], ["-1 (default)", -1], ["", -1], ["7", -1]])
        assert.equal(ED.tlsLevel(v), n, v)
    assert.equal(ED.rowDesc(ED.modeOf(p[U1])), "Own DNS servers: 192.0.2.53")
    assert.equal(ED.rowDesc(ED.modeOf(p[U2])), "Uses the network's DNS")
    assert.match(ED.confirmText(ED.modeOf(p[U1])), /^Replaces 192\.0\.2\.53/)
    assert.equal(ED.confirmText(ED.modeOf(p[U2])), "")
})
test("encdns: what on / off writes", () => {
    const v6 = { "ipv6.method": "auto" }, no6 = { "ipv6.method": "disabled" }
    // key order is the argv order
    assert.deepEqual(Object.entries(ED.onChanges("proxy", "", v6)),
        [["ipv4.dns", "127.0.0.1"], ["ipv4.ignore-auto-dns", "yes"], ["ipv6.dns", ""], ["ipv6.ignore-auto-dns", "yes"], ["connection.dns-over-tls", "no"]])
    assert.deepEqual(Object.entries(ED.onChanges("dot", "cloudflare", v6)),
        [["ipv4.dns", "1.1.1.1#cloudflare-dns.com,1.0.0.1#cloudflare-dns.com"], ["ipv4.ignore-auto-dns", "yes"], ["ipv6.dns", ""], ["ipv6.ignore-auto-dns", "yes"], ["connection.dns-over-tls", "yes"]])
    assert.equal(ED.onChanges("dot", "quad9", v6)["ipv4.dns"], "9.9.9.9#dns.quad9.net,149.112.112.112#dns.quad9.net")
    assert.deepEqual(Object.keys(ED.onChanges("proxy", "", no6)), ["ipv4.dns", "ipv4.ignore-auto-dns", "connection.dns-over-tls"])
    assert.equal(ED.onChanges("doh", "cloudflare", v6), null)
    assert.deepEqual(Object.entries(ED.offChanges(v6)),
        [["ipv4.dns", ""], ["ipv4.ignore-auto-dns", "no"], ["ipv6.dns", ""], ["ipv6.ignore-auto-dns", "no"], ["connection.dns-over-tls", "-1"]])
    assert.deepEqual(Object.keys(ED.offChanges(no6)), ["ipv4.dns", "ipv4.ignore-auto-dns", "connection.dns-over-tls"])
    // what was written reads back as that mode, and off reads back as automatic
    for (const [m, p, want] of [["proxy", "", "proxy"], ["dot", "cloudflare", "dot"], ["dot", "quad9", "dot"]])
        assert.equal(ED.modeOf(Object.assign({}, v6, ED.onChanges(m, p, v6))).mode, want)
    assert.equal(ED.modeOf(Object.assign({}, v6, ED.offChanges(v6))).mode, "auto")
    // the way back for safe apply
    const keys = ED.parseProfiles(edFx("profiles.txt"))[U1]
    assert.deepEqual(js(ED.oldOf(keys, ED.onChanges("proxy", "", keys))),
        { "ipv4.dns": "192.0.2.53", "ipv4.ignore-auto-dns": "yes", "ipv6.dns": "", "ipv6.ignore-auto-dns": "no", "connection.dns-over-tls": "-1" })
})
test("encdns: the rows listed", () => {
    const conns = [{ name: "test-wifi", uuid: U2, type: "802-11-wireless", device: "", active: false },
                   { name: "Wired", uuid: U1, type: "802-3-ethernet", device: "eth0", active: true },
                   { name: "tunnel", uuid: "x", type: "wireguard", device: "wg0", active: true },
                   { name: "docker0", uuid: "y", type: "bridge", device: "docker0", active: true },
                   { name: "unread", uuid: "z", type: "802-11-wireless", device: "", active: false }]
    const rows = js(ED.listRows(conns, ED.parseProfiles(edFx("profiles.txt"))))
    assert.deepEqual(rows.map(r => r.name + "|" + r.device + "|" + r.st.mode), ["Wired|eth0|own", "test-wifi||auto"])
    assert.deepEqual(js(ED.listRows([], {})), [])
})
test("encdns: a DNS server with a TLS name", () => {
    for (const ok of ["1.1.1.1", "1.1.1.1#cloudflare-dns.com", "192.0.2.53#dns.example.com."]) assert.equal(ED.dnsServer4(ok), "", ok)
    for (const ok of ["2001:db8::1", "2001:db8::1#dns.example.com", "::1"]) assert.equal(ED.dnsServer6(ok), "", ok)
    for (const bad of ["", "1.1.1", "256.1.1.1", "1.1.1.1#", "1.1.1.1#-x", "1.1.1.1#a b", "#name", "example.com", "2001:db8::1", "dns+tls://1.1.1.1"]) assert.notEqual(ED.dnsServer4(bad), "", bad)
    for (const bad of ["1.1.1.1", "2001:db8:::1", "2001:db8::1#", "gggg::1"]) assert.notEqual(ED.dnsServer6(bad), "", bad)
    assert.equal(ED.dnsServerOk("2001:db8::1#x.example", ""), "")
    assert.equal(ED.dnsServerOk("192.0.2.1", ""), "")
    assert.equal(ED.bareAddress("1.1.1.1#cloudflare-dns.com"), "1.1.1.1")
})
test("encdns: resolved's links keep the TLS name", () => {
    let s = js(ED.parseLinks(edFx("status.json")))                    // recorded on the desktop
    assert.equal(s.ok, true)
    assert.equal(s.resolvConfMode, "uplink")
    assert.deepEqual(s.links.eno1, { current: "192.0.2.1", servers: ["192.0.2.1"], tls: "no" })
    assert.deepEqual(s.links.wlan0, { current: "", servers: [], tls: "no" })
    s = js(ED.parseLinks(edFx("status-dot.synthetic.json")))
    assert.deepEqual(s.links.eno1, { current: "1.1.1.1#cloudflare-dns.com", servers: ["1.1.1.1#cloudflare-dns.com", "1.0.0.1#cloudflare-dns.com"], tls: "yes" })
    assert.equal(ED.parseLinks("nope").ok, false)
    assert.equal(ED.tlsText("yes"), "on (strict)")
})
test("encdns: warnings", () => {
    const row = (mode, o) => Object.assign({ uuid: "u-" + mode, name: "net-" + mode, active: false, st: { mode: mode, on: mode !== "auto" && mode !== "own", servers: [] } }, o)
    const stopped = edState("read-stopped.synthetic.txt"), running = edState("read-running.synthetic.txt"), missing = edState("read-missing.txt")
    const ids = ctx => js(ED.warnings(ctx)).map(w => w.id)
    assert.deepEqual(ids({ rows: [row("auto"), row("own")], proxy: missing, dnsMode: "systemd-resolved" }), [])
    // proxy down with a network on it: big for the connected one, with both ways out
    let w = js(ED.warnings({ rows: [row("proxy", { active: true })], proxy: stopped, dnsMode: "systemd-resolved" }))
    assert.deepEqual(w.map(x => [x.id, x.tone, x.action, x.action2]), [["down:u-proxy", "error", "start", "off"]])
    assert.equal(w[0].title, "net-proxy has no DNS right now")
    w = js(ED.warnings({ rows: [row("proxy")], proxy: missing }))
    assert.deepEqual(w.map(x => [x.id, x.tone, x.action, x.actionText]), [["down:u-proxy", "warn", "off", "Turn off for this network"]])
    assert.deepEqual(ids({ rows: [row("proxy", { active: true })], proxy: running }), [])
    assert.deepEqual(ids({ rows: [row("proxy", { active: true })], proxy: null }), [])       // state not read yet: no false alarm
    // Global DNS, DNS mode, opportunistic, portal, uplink note
    assert.deepEqual(ids({ rows: [row("dot")], proxy: missing, globalDnsOn: true, dnsMode: "systemd-resolved" }), ["global"])
    assert.deepEqual(ids({ rows: [row("auto")], proxy: missing, globalDnsOn: true }), [])
    w = js(ED.warnings({ rows: [row("dot")], proxy: missing, dnsMode: "default" }))
    assert.deepEqual(w.map(x => [x.id, x.tone]), [["mode", "warn"]])
    w = js(ED.warnings({ rows: [row("proxy")], proxy: running, dnsMode: "default" }))
    assert.deepEqual(w.map(x => [x.id, x.tone]), [["mode", "info"]])
    assert.deepEqual(ids({ rows: [row("dotOpportunistic")], proxy: missing }), ["opp:u-dotOpportunistic"])
    assert.deepEqual(ids({ rows: [row("dot", { active: true })], proxy: missing, connectivity: "portal" }), ["portal:u-dot"])
    assert.deepEqual(ids({ rows: [row("dot")], proxy: missing, connectivity: "portal" }), [])
    assert.deepEqual(ids({ rows: [row("dot")], proxy: missing, resolvConfMode: "uplink" }), ["stub"])
    assert.deepEqual(ids({ rows: [row("dot")], proxy: missing, resolvConfMode: "stub" }), [])
    // the test lookups: after two failures in a row, only for the connected network
    assert.deepEqual(ids({ rows: [row("dot", { active: true })], proxy: missing, fails: { "u-dot": 1 } }), [])
    w = js(ED.warnings({ rows: [row("dot", { active: true })], proxy: missing, fails: { "u-dot": 2 } }))
    assert.deepEqual(w.map(x => [x.id, x.tone, x.action]), [["fail:u-dot", "error", "off"]])
    assert.match(w[0].text, /port 853/)
    assert.deepEqual(ids({ rows: [row("dot")], proxy: missing, fails: { "u-dot": 5 } }), [])
    assert.deepEqual(ids({ rows: [row("proxy", { active: true })], proxy: running, fails: { "u-proxy": 2 } }), ["fail:u-proxy"])
    assert.deepEqual(ids({ rows: [row("proxy", { active: true })], proxy: stopped, fails: { "u-proxy": 2 } }), ["down:u-proxy"])   // one reason, not two
    // errors first
    assert.deepEqual(ids({ rows: [row("dot", { active: true })], proxy: missing, globalDnsOn: true, resolvConfMode: "uplink", fails: { "u-dot": 3 } }),
                     ["fail:u-dot", "global", "stub"])
})
test("encdns: check parsers", () => {
    assert.deepEqual(js(ED.parseDig(0, edFx("dig-ok.txt"))), { ok: true, answers: ["104.20.23.154", "172.66.147.243"], error: "" })   // recorded
    assert.deepEqual(js(ED.parseDig(9, edFx("dig-timeout.txt"))), { ok: false, answers: [], error: "no answer (timed out)" })           // recorded
    assert.equal(ED.parseDig(0, "").error, "the name isn't known there")
    assert.equal(ED.parseDig(0, "alias.example.com.\n192.0.2.9\n").answers.length, 1)
    assert.equal(ED.parseDig(127, "").skipped, true)
    assert.equal(ED.parseDig(124, "").ok, false)
    const d = js(ED.parseDoh(0, edFx("doh-ok.hex")))                                                                                    // recorded
    assert.deepEqual([d.ok, d.answers], [true, ["104.20.23.154", "172.66.147.243"]])
    assert.equal(ED.parseDoh(0, "").error, "no answer over HTTPS")
    assert.equal(ED.parseDoh(0, " 00 00 81 83 00 01 00 00 00 00 00 00 01 78 00 00 01 00 01").error, "the name doesn't exist")
    assert.equal(ED.parseDoh(0, "<html>blocked</html>").ok, false)
    assert.equal(ED.parseDoh(127, "").skipped, true)
    assert.equal(ED.dohQuery("example.com"), "AAABAAABAAAAAAAAB2V4YW1wbGUDY29tAAABAAE")      // the query the recording was made with
    assert.equal(ED.parseTls(0, "", edFx("tls-ok.txt")).ok, true)                                                                       // recorded
    assert.equal(ED.parseTls(124, "", "").error, "port 853 doesn't answer")
    assert.equal(ED.parseTls(1, "", "CONNECTION ESTABLISHED\nVerification error: hostname mismatch\n").error, "port 853 answers, but not with the provider's certificate")
    assert.equal(ED.parseTls(127, "", "").skipped, true)
    assert.deepEqual(js(ED.parseResolve(0, edFx("resolve-ok.txt"), "")), { ok: true, answers: ["104.20.23.154", "172.66.147.243"], error: "" })   // recorded
    assert.equal(ED.parseResolve(124, "", "").error, "no answer in time")
    assert.equal(ED.parseResolve(1, "", "x.example.com: resolve call failed: Name 'x.example.com' not found\n").error, "Name 'x.example.com' not found")
})
test("encdns: the check's verdict", () => {
    const ok = (...a) => ({ ok: true, answers: a.length ? a : ["192.0.2.80"], error: "" })
    const bad = { ok: false, answers: [], error: "no answer (timed out)" }
    const off = { ok: false, answers: [], error: "The proxy isn't running", notRun: true }
    const skip = { ok: false, answers: [], error: "dig isn't installed", skipped: true }
    const v = r => ED.verdict(Object.assign({ normal: ok(), own: ok(), outside: ok(), proxy: off, doh: ok(), dot: { ok: true, answers: [], error: "" } }, r)).id
    assert.equal(v({}), "fine")
    assert.equal(v({ proxy: ok() }), "fine")
    // 1. plain DNS blocked: only encrypted gets an answer
    assert.equal(v({ normal: bad, own: bad, outside: bad }), "blocked")
    assert.equal(v({ outside: bad }), "blocked")
    // HTTPS works, 853 doesn't
    assert.equal(v({ normal: bad, own: bad, outside: bad, dot: bad }), "blocked853")
    // 2. plain DNS to an outside server works: the earlier change didn't take
    assert.equal(v({ normal: bad, own: bad }), "plainWorks")
    // rewritten: both answer, differently
    assert.equal(v({ outside: ok("198.51.100.66"), own: ok("198.51.100.66"), normal: ok("198.51.100.66") }), "rewritten")
    // 3. encrypted DNS blocked too
    assert.equal(v({ doh: bad, dot: bad }), "encBlocked")
    assert.equal(v({ doh: bad, dot: bad, normal: bad, own: bad, outside: bad }), "offline")
    assert.match(ED.verdict({ normal: ok(), own: ok(), outside: ok(), proxy: off, doh: bad, dot: bad }).title, /blocked here/)
    // 4. all fine: the note about the VPN, and about 853 when only that fails
    assert.match(ED.verdict({ normal: ok(), own: ok(), outside: ok(), proxy: off, doh: ok(), dot: { ok: true } }).text, /may block the VPN itself/)
    assert.match(ED.verdict({ normal: ok(), own: ok(), outside: ok(), proxy: off, doh: ok(), dot: bad }).text, /Port 853 is blocked/)
    // tools missing
    assert.equal(v({ normal: skip, own: skip, outside: skip, doh: skip, dot: skip }), "none")
    assert.equal(v({ doh: skip, dot: skip }), "plainOnly")
    // tools missing, apps resolve: the title must not claim a failure
    assert.equal(ED.verdict({ normal: { ok: true, answers: ["192.0.2.80"] }, own: { skipped: true }, outside: { skipped: true }, proxy: { skipped: true }, doh: { skipped: true }, dot: { skipped: true } }).title, "The name resolves")
    assert.equal(v({ own: skip, outside: skip }), "fine")
    assert.equal(ED.stepText(skip), "Skipped: dig isn't installed")
    assert.equal(ED.stepText(off), "The proxy isn't running")
    assert.equal(ED.stepText(ok("192.0.2.1")), "192.0.2.1")
    assert.equal(ED.stepText(bad), "Failed: no answer (timed out)")
    assert.equal(ED.checkSteps.length, 6)
})
test("encdns: fixtures stay neutral", () => {
    const dir = join(dirname(fileURLToPath(import.meta.url)), "fixtures", "encdns")
    for (const f of readdirSync(dir)) assert.doesNotMatch(readFileSync(join(dir, f), "utf8"), /192\.168\.|10\.\d+\.\d+\.\d+ |\/home\//, f)
})
// ── Servers (services/lib/ServerLogic.js) ──────────────────────────────────
const SL = load("ServerLogic.js")
// plain copies: objects made inside the vm context have another Object.prototype
const plain = x => JSON.parse(JSON.stringify(x))
const H = 3600000, NOW = Date.parse("2026-12-17T12:00:00Z")
// an info entry the way ServerStore.info builds it: scanned, reachable, nothing waiting
function sInfo(o) {
    return Object.assign({ reachable: true, scanned: true, scanOk: true, scanError: "", error: "", lastScan: NOW - H, stale: false,
        reboot: false, proxmox: false, packages: 0, security: 0, containers: 0, restartPending: 0, checks: [], checksFailed: 0,
        failedChecks: [], checksTotal: 0, containersBad: 0, aioNew: 0, aioWaiting: 0, plainNew: 0, apiOnly: false, osName: "" }, o)
}
const chk = (...names) => ({ checks: names.map(n => ({ name: n.replace(/^!/, ""), ok: !n.startsWith("!") })),
    failedChecks: names.filter(n => n.startsWith("!")).map(n => n.slice(1)), checksFailed: names.filter(n => n.startsWith("!")).length, checksTotal: names.length })
const ORDER = ["offline", "checks", "unhealthy", "security", "scanFailed", "reboot", "rescan", "notScanned", "oldScan", "aio", "plain", "apiOnly", "upToDate"]
const keys = (i, s, o) => plain(SL.badges(i, s ?? {}, Object.assign({ now: NOW }, o)).map(b => b.key))

test("servers: badge order follows the contract, every key seen", () => {
    const seen = new Set()
    const cases = [
        sInfo(Object.assign(chk("!GitLab", "Web"), { containersBad: 1, security: 3, reboot: true, stale: true, lastScan: NOW - 30 * H, aioWaiting: 2, aioNew: 2, plainNew: 1 })),
        sInfo({ scanOk: false, scanError: "ssh: timed out", reboot: true }),
        sInfo({ scanned: false, lastScan: 0, scanOk: false, reachable: null }),
        sInfo({ reachable: false, lastScan: NOW - 48 * H }),
        sInfo({ apiOnly: true, scanned: false, lastScan: 0, scanOk: false, reachable: null }),
        sInfo({ plainNew: 2, apiOnly: true }),
        sInfo({})
    ]
    for (const i of cases) {
        const k = keys(i)
        for (let n = 1; n < k.length; n++) assert.ok(ORDER.indexOf(k[n - 1]) < ORDER.indexOf(k[n]), k.join(","))
        k.forEach(x => seen.add(x))
    }
    assert.deepEqual([...seen].sort(), ORDER.slice().sort())
    // the long case, exactly
    assert.deepEqual(keys(cases[0]), ["checks", "unhealthy", "security", "reboot", "rescan", "oldScan", "aio", "plain"])
})
test("servers: one, two and four badges (the card's worst + \"+N\")", () => {
    const one = SL.badges(sInfo({ security: 3 }), {}, { now: NOW })
    assert.deepEqual(plain(one.map(b => [b.key, b.text, b.tone])), [["security", "3 security", "red"]])
    const two = SL.badges(sInfo({ reboot: true, stale: true }), {}, { now: NOW })
    assert.deepEqual(plain(two.map(b => b.text)), ["reboot needed", "rescan"])
    assert.equal(two[0].tone, "warning")
    const four = SL.badges(sInfo(Object.assign(chk("!GitLab", "!Vault", "Web"), { containersBad: 2, security: 1, reboot: true })), {}, { now: NOW })
    assert.deepEqual(plain(four.map(b => b.text)), ["2 services failed", "2 unhealthy", "1 security", "reboot needed"])
    // "+N" in the list's State column = the badges after the first, the tip lists them all
    const w = SL.stateWords(sInfo(Object.assign(chk("!GitLab", "!Vault", "Web"), { containersBad: 2, security: 1, reboot: true })), {}, null, { now: NOW })
    assert.equal(w.more, 3)
    assert.equal(w.tip, "2 services failed  ·  2 unhealthy  ·  1 security  ·  reboot needed")
    for (const b of four) assert.ok(typeof b.tip === "string" && b.tip.length > 0, b.key + " has a tip")
})
test("servers: offline comes first; checks hidden while an update works on it", () => {
    // offline: the last checks are old (the card says "checks not run"), so no checks / unhealthy badge
    assert.deepEqual(keys(sInfo(Object.assign(chk("!GitLab"), { reachable: false, containersBad: 1, security: 2 }))), ["offline", "security"])
    const i = sInfo(Object.assign(chk("!GitLab", "Web"), { containersBad: 1, security: 1 }))
    assert.deepEqual(keys(i, {}, { check: { updating: true, verifyUntil: 0, verifyChecks: null } }), ["security"])
    // after the update its verify's result counts: all passed = no checks badge
    assert.deepEqual(keys(i, {}, { check: { updating: false, verifyUntil: 0, verifyChecks: { ok: 2, total: 2, failed: [], bad: 0 } } }), ["security"])
})
test("servers: badge texts and tones", () => {
    const b = (i, s) => plain(SL.badges(sInfo(i), s ?? {}, { now: NOW })[0])
    assert.equal(b(chk("!GitLab", "Web")).text, "GitLab failed")
    assert.equal(b(chk("!GitLab", "Web")).tone, "red")
    assert.equal(b({ checks: [{ name: "GitLab", ok: false, detail: "HTTP 502" }], failedChecks: ["GitLab"], checksTotal: 1 }).tip, "GitLab: HTTP 502")
    assert.equal(b({ containersBad: 1 }).text, "1 unhealthy")
    assert.deepEqual([b({ reachable: false, error: "ssh: no route" }).text, b({ reachable: false, error: "ssh: no route" }).tip], ["offline", "offline: no route"])
    assert.deepEqual([b({ scanOk: false, scanError: "ssh: denied" }).text, b({ scanOk: false, scanError: "ssh: denied" }).tip], ["scan failed", "denied"])
    assert.match(b({ reboot: true }, { noReboot: true }).tip, /never rebooted automatically/)
    assert.equal(b({ aioWaiting: 2, aioNew: 2 }).tone, "orange")
    assert.equal(b({ aioWaiting: 2, aioNew: 0 }).tone, "grey")
    assert.equal(b({ plainNew: 1 }, { plainContainers: true }).tone, "orange")
    assert.equal(b({ plainNew: 1 }, {}).tone, "grey")
    assert.equal(b({ apiOnly: true }).text, "API only")
    assert.deepEqual([b({}).key, b({}).tone], ["upToDate", "green"])
    // package / container counts are tiles, never badges; up to date only when nothing else
    assert.deepEqual(keys(sInfo({ packages: 4, containers: 2 })), [])
    assert.deepEqual(keys(sInfo({ restartPending: 1 })), [])
    assert.ok(!keys(sInfo({ stale: true })).includes("upToDate"))
    // an offline server: no "not scanned", no "scan failed", no "reboot needed"
    assert.deepEqual(keys(sInfo({ reachable: false, scanned: false, lastScan: 0, scanOk: false, reboot: true })), ["offline"])
})
test("servers: old scan after 12 h", () => {
    assert.deepEqual(keys(sInfo({ lastScan: NOW - 11 * H })), ["upToDate"])
    assert.deepEqual(keys(sInfo({ lastScan: NOW - 12 * H })), ["upToDate"])
    const old = plain(SL.badges(sInfo({ lastScan: NOW - 13 * H }), {}, { now: NOW }))
    assert.deepEqual(old.map(x => [x.key, x.text, x.tone]), [["oldScan", "scanned 13 h ago", "grey"]])
    assert.equal(SL.badges(sInfo({ lastScan: NOW - 2 * 24 * H }), {}, { now: NOW })[0].text, "scanned 2 d ago")
    assert.deepEqual(keys(sInfo({ lastScan: NOW - 3 * H }), {}, { oldScanHours: 2 }), ["oldScan"])
    // never scanned: "not scanned", not an old scan
    assert.deepEqual(keys(sInfo({ scanned: false, lastScan: 0, scanOk: false, reachable: null })), ["notScanned"])
})
test("servers: tone and severity (security and failing checks are red)", () => {
    const t = i => SL.tone(sInfo(i))
    assert.equal(t({ reachable: false }), "grey")
    assert.equal(t({ scanOk: false }), "grey")
    assert.equal(SL.tone(null), "grey")
    assert.equal(t({ security: 1, packages: 1 }), "red")
    assert.equal(t(chk("!GitLab")), "red")
    assert.equal(t({ containersBad: 1 }), "red")
    assert.equal(t({ reboot: true, packages: 3 }), "warning")
    assert.equal(t({ packages: 3 }), "orange")
    assert.equal(t({ restartPending: 1 }), "orange")
    assert.equal(t({ aioNew: 1 }), "orange")
    assert.equal(t({}), "green")
    // checks don't count while an update works on the server
    assert.equal(SL.tone(sInfo(chk("!GitLab")), { updating: true, verifyUntil: 0, verifyChecks: null }), "green")
    const sv = i => SL.severity(sInfo(i))
    assert.deepEqual([sv({ reachable: false }), sv({ security: 2 }), sv(chk("!A")), sv({ reboot: true }), sv({ packages: 1 }), sv({})], [4, 3, 3, 2, 1, 0])
})
test("servers: checkView (updating, rechecking, ok, failed, none)", () => {
    const i = sInfo(chk("!GitLab", "Web", "Vault"))
    const v = (inf, task) => plain(SL.checkView(inf, task))
    assert.deepEqual(v(i, null), { state: "failed", ok: 2, total: 3, until: 0 })
    assert.deepEqual(v(sInfo(chk("GitLab", "Web")), null), { state: "ok", ok: 2, total: 2, until: 0 })
    assert.deepEqual(v(sInfo({}), null), { state: "none", ok: 0, total: 0, until: 0 })
    assert.equal(v(i, { updating: true, verifyUntil: 0, verifyChecks: null }).state, "updating")
    const until = NOW + 80000
    // inside verify: grey with the countdown, never red; ok / total from the latest verify check
    assert.deepEqual(v(i, { updating: true, verifyUntil: until, verifyChecks: null }), { state: "rechecking", ok: 2, total: 3, until: until })
    assert.deepEqual(v(i, { updating: true, verifyUntil: until, verifyChecks: { ok: 1, total: 3, failed: ["GitLab", "Vault"], bad: 0 } }),
        { state: "rechecking", ok: 1, total: 3, until: until })
    assert.equal(v(i, { updating: true, verifyUntil: until, verifyChecks: { ok: 3, total: 3, failed: [], bad: 1 } }).state, "rechecking")
    // green as soon as every check passes
    assert.deepEqual(v(i, { updating: true, verifyUntil: until, verifyChecks: { ok: 3, total: 3, failed: [], bad: 0 } }), { state: "ok", ok: 3, total: 3, until: until })
    // after the update: the verify's last word counts
    assert.equal(v(i, { updating: false, verifyUntil: 0, verifyChecks: { ok: 3, total: 3, failed: [], bad: 0 } }).state, "ok")
    assert.equal(v(sInfo({}), { updating: false, verifyUntil: 0, verifyChecks: { ok: 1, total: 2, failed: ["A"], bad: 0 } }).state, "failed")
    assert.equal(SL.countdown(until, NOW), "1:20")
    assert.equal(SL.countdown(NOW + 3725000, NOW), "1:02:05")
    assert.equal(SL.countdown(NOW - 5000, NOW), "0:00")
})
test("servers: stateWords", () => {
    const w = (i, s, task) => plain(SL.stateWords(sInfo(i), s ?? {}, task ?? null, { now: NOW }))
    // the running task's line first
    assert.deepEqual(w(chk("!GitLab"), {}, { title: "Update", short: "6 of 8 · Packages", text: "6 of 8 · Packages · 4 of 9", waiting: false }).text, "Update  ·  6 of 8 · Packages")
    assert.equal(w({}, {}, { title: "Update", short: "6 of 8 · Packages" }).tone, "accent")
    const waiting = w({}, {}, { title: "Update", short: "1 of 8 · Look", text: "waits for r-arch1", waiting: true })
    assert.deepEqual([waiting.text, waiting.tone], ["Update  ·  waits for r-arch1", "grey"])
    // a failing check reads "gitlab fails"
    assert.deepEqual([w(chk("!GitLab", "Web")).text, w(chk("!GitLab", "Web")).tone], ["GitLab fails", "red"])
    assert.equal(w(chk("!GitLab", "!Web")).text, "2 services fail")
    assert.equal(w({ security: 2 }).text, "2 security")
    assert.equal(w({ reboot: true }).tone, "warning")
    assert.deepEqual([w({ packages: 5 }).text, w({ packages: 5 }).tone], ["Updates wait", "orange"])
    assert.equal(w({ restartPending: 1 }).text, "Restart waits")
    assert.deepEqual([w({}).text, w({}).tone], ["up to date", "green"])
    assert.equal(SL.stateWords(null, null, null, { now: NOW }).text, "not scanned")
})
test("servers: sortServers (every listSort key, desc, ties by name, a copy)", () => {
    const list = [{ name: "r-deb1" }, { name: "r-arch2" }, { name: "r-arch1" }, { name: "r-fed1" }]
    const inf = {
        "r-deb1":  sInfo({ osName: "Debian", packages: 3, security: 1, containers: 0, restartPending: 2 }),
        "r-arch2": sInfo({ osName: "Arch Linux", packages: 9, security: 0, containers: 4, reboot: true }),
        "r-arch1": sInfo(Object.assign(chk("!A", "!B"), { osName: "Arch Linux", packages: 0, containers: 1 })),
        "r-fed1":  sInfo({ reachable: false, osName: "" })
    }
    const names = (key, desc, src) => SL.sortServers(list, src ?? inf, key, desc).map(s => s.name)
    assert.deepEqual(names("name"), ["r-arch1", "r-arch2", "r-deb1", "r-fed1"])
    assert.deepEqual(names("name", true), ["r-fed1", "r-deb1", "r-arch2", "r-arch1"])
    assert.deepEqual(names("os"), ["r-arch1", "r-arch2", "r-deb1", "r-fed1"])   // no OS known: last
    assert.deepEqual(names("packages"), ["r-arch2", "r-deb1", "r-arch1", "r-fed1"])
    assert.deepEqual(names("packages", true), ["r-arch1", "r-fed1", "r-deb1", "r-arch2"])
    assert.deepEqual(names("security"), ["r-deb1", "r-arch1", "r-arch2", "r-fed1"])
    assert.deepEqual(names("containers"), ["r-arch2", "r-arch1", "r-deb1", "r-fed1"])
    assert.deepEqual(names("restart"), ["r-deb1", "r-arch1", "r-arch2", "r-fed1"])
    assert.deepEqual(names("checks"), ["r-arch1", "r-arch2", "r-deb1", "r-fed1"])
    assert.deepEqual(names("state"), ["r-fed1", "r-arch1", "r-deb1", "r-arch2"])
    // infoOf as a function, same result
    assert.deepEqual(names("state", false, n => inf[n]), names("state"))
    // no key / unknown key: a copy in the given order (ServerStore.sorted then uses the cards' order)
    assert.deepEqual(names(""), list.map(s => s.name))
    assert.deepEqual(names("bogus"), list.map(s => s.name))
    assert.notEqual(SL.sortServers(list, inf, "name", false), list)
    assert.equal(list[0].name, "r-deb1")
    // a label sorts inside one group: only the servers it is given
    assert.deepEqual(SL.sortServers(list.slice(0, 2), inf, "packages", false).map(s => s.name), ["r-arch2", "r-deb1"])
})
test("servers: steps and wave groups", () => {
    assert.deepEqual(plain(SL.steps("update")).map(s => s.key), ["look", "checks", "snapshot", "images", "containers", "packages", "reboot", "verify"])
    assert.deepEqual(plain(SL.steps("update")).map(s => s.name), ["Look", "Checks before", "Snapshot", "Images", "Containers", "Packages", "Reboot", "Verify"])
    assert.deepEqual(plain(SL.steps("scan", true)).map(s => s.name), ["Connect", "Packages", "Reboot needed?", "Containers", "Health checks"])
    assert.equal(SL.steps("scan", false).length, 4)
    assert.deepEqual(plain(SL.steps("check")), [{ key: "checks", name: "Health checks" }])
    assert.deepEqual(plain(SL.steps("nope")), [])
    const waves = [["a", "b"], ["p"], ["v"], ["h3"], ["h2"]]
    assert.deepEqual(plain(SL.groupsOfWaves(waves, [1, 4])), [[["a", "b"]], [["p"], ["v"], ["h3"], ["h2"]]])
    for (const bad of [undefined, null, [], [1, 3], [2, 4], [0, 5], [1.5, 3.5], ["1", "4"]])
        assert.deepEqual(plain(SL.groupsOfWaves(waves, bad)), [waves], JSON.stringify(bad))
    assert.deepEqual(plain(SL.groupsOfWaves([], [1])), [])
    const g = SL.groupsOfWaves(waves, [1, 4])
    assert.deepEqual([SL.groupOf(g, "b"), SL.groupOf(g, "h2"), SL.groupOf(g, "zzz")], [1, 2, 0])
    // a wave emptied in group 1 takes the group with it; a new wave joins the last group
    assert.deepEqual(plain(SL.countsAfter([[], ["p"], ["v"], ["h3"], ["h2"]], [1, 4])), [4])
    assert.deepEqual(plain(SL.countsAfter([["a"], ["p"], ["v"], ["h3"], ["h2"], ["n"]], [1, 4])), [1, 5])
})
test("servers: ago", () => {
    assert.equal(SL.ago(0, NOW), "")
    assert.equal(SL.ago(NOW - 20000, NOW), "just now")
    assert.equal(SL.ago(NOW - 3 * 60000, NOW), "3 min ago")
    assert.equal(SL.ago(NOW - 5 * H, NOW), "5 h ago")
    assert.equal(SL.ago(NOW - 48 * H, NOW), "2 d ago")
})
test("servers: reduce (step, wait, verify, verify check, phase)", () => {
    let p = SL.reduce(null, { event: "step", server: "r-arch1", n: 1, of: 8, key: "look", name: "Look", state: "now", log: "/d/logs/x-update.r-arch1.log" })
    assert.deepEqual(plain(p.step), { n: 1, of: 8, key: "look", name: "Look" })
    assert.equal(p.log, "/d/logs/x-update.r-arch1.log")
    assert.deepEqual(plain(p.steps.map(s => s.state)), ["now", "later", "later", "later", "later", "later", "later", "later"])
    assert.equal(p.steps[7].name, "Verify")
    p = SL.reduce(p, { event: "wait", server: "r-arch1", reason: "server", for: ["r-arch1"], text: "waits for r-arch1" })
    assert.deepEqual(plain(p.wait), { reason: "server", for: ["r-arch1"], text: "waits for r-arch1" })
    p = SL.reduce(p, { event: "step", n: 2, of: 8, key: "checks", name: "Checks before", state: "now" })
    assert.equal(p.wait, null)
    assert.equal(p.log, "/d/logs/x-update.r-arch1.log")
    p = SL.reduce(p, { event: "step", n: 3, of: 8, key: "snapshot", name: "Snapshot", state: "skip" })
    assert.deepEqual(plain(p.steps.slice(0, 4).map(s => s.state)), ["done", "now", "skip", "later"])
    assert.equal(p.step.key, "checks")
    p = SL.reduce(p, { event: "phase", text: "Packages: 4 of 9" })
    assert.equal(p.phase, "Packages: 4 of 9")
    p = SL.reduce(p, { event: "step", n: 8, of: 8, key: "verify", name: "Verify", state: "now" })
    p = SL.reduce(p, { event: "verify", server: "r-arch1", until: 1800000000, timeout: 180 })
    assert.equal(p.verifyUntil, 1800000000 * 1000)
    // a check outside the verify changes nothing
    const before = plain(p)
    assert.deepEqual(plain(SL.reduce(p, { event: "check", checks: [{ name: "A", ok: false }] })), before)
    p = SL.reduce(p, { event: "check", during: "verify", checks: [{ name: "A", ok: true }, { name: "B", ok: false }], containers: [{ name: "c", health: "unhealthy" }, { name: "d", status: "running" }] })
    assert.deepEqual(plain(p.verifyChecks), { ok: 1, total: 2, failed: ["B"], bad: 1 })
    // junk: the entry as it was, and the input is never changed
    assert.deepEqual(plain(SL.reduce(p, { event: "step", n: 9, of: 8 })), plain(p))
    assert.deepEqual(plain(SL.reduce(p, { event: "nonsense" })), plain(p))
    assert.deepEqual(plain(SL.reduce(p, null)), plain(p))
    const frozen = plain(p)
    SL.reduce(p, { event: "result", status: "ok" })
    assert.deepEqual(plain(p), frozen)
})
test("servers: reduce result (ok, failed, held)", () => {
    let p = SL.reduce(null, { event: "step", n: 1, of: 8, key: "look", name: "Look", state: "now" })
    p = SL.reduce(p, { event: "step", n: 6, of: 8, key: "packages", name: "Packages", state: "now" })
    p = SL.reduce(p, { event: "verify", until: 1800000000, timeout: 180 })
    const ok = SL.reduce(p, { event: "result", status: "ok", seconds: 42, summary: "Updated", packages: ["a", "b"], containers: ["c"] }, NOW)
    assert.deepEqual([ok.status, ok.seconds, ok.summary, ok.packages, ok.containers, ok.ended, ok.verifyUntil, ok.step, ok.stoppedAt], ["ok", 42, "Updated", 2, 1, NOW, 0, null, null])
    assert.ok(!ok.steps.some(s => s.state === "now"))
    const bad = SL.reduce(p, { event: "result", status: "failed", summary: "Packages failed" }, NOW)
    assert.deepEqual(plain(bad.stoppedAt), { n: 6, of: 8, key: "packages", name: "Packages" })
    assert.equal(bad.steps[5].state, "now")
    // a later group held after a failure: the servers there never started
    const held = SL.reduce(null, { event: "result", server: "r-deb1", status: "held", summary: "Not started: r-arch1 failed in group 1" }, NOW)
    assert.deepEqual([held.status, held.summary, held.stoppedAt, held.step], ["held", "Not started: r-arch1 failed in group 1", null, null])
    assert.deepEqual(plain(held.steps), [])
    // the "hold" event itself is the run's, not a server's: the entry stays as it was
    assert.deepEqual(plain(SL.reduce(p, { event: "hold", group: 2, because: ["r-arch1"] })), plain(p))
})

test("FmHistory: visited folders, newest first, each once", () => {
    const H = loadFm("FmHistory.js")
    let l = H.add([], "/a", 1, "")
    l = H.add(l, "/b", 2, "smb://srv/share/b")
    l = H.add(l, "/a", 3, "")
    assert.deepEqual([...l].map(e => e.p), ["/a", "/b"])
    assert.equal(l[0].t, 3)
    assert.equal(l[1].u, "smb://srv/share/b")
    assert.equal(H.add(l, "relative", 4, "").length, 2)                // not a path: unchanged
    assert.deepEqual([...H.add(l, "/c", 4, "", 2)].map(e => e.p), ["/c", "/a"])   // capped
    assert.deepEqual([...H.forget(l, ["/a"])].map(e => e.p), ["/b"])
    assert.equal(H.clean("nope").length, 0)
    assert.deepEqual([...H.clean([{ p: "/x", t: "bad" }, null, { p: "x" }, { p: "/x", t: 5 }, { p: "/y", t: 7, u: 3 }])].map(e => ({ ...e })),
                     [{ p: "/x", t: 0, u: "" }, { p: "/y", t: 7, u: "" }])
    assert.equal(H.clean(Array.from({ length: 500 }, (_, i) => ({ p: "/d" + i, t: i }))).length, 200)
    assert.ok(H.under("/a/b", "/a") && H.under("/a", "/a") && !H.under("/ab", "/a") && H.under("/x", "/"))
})

await Promise.all(pending)
console.log(passed + " passed, " + failed + " failed")
process.exit(failed ? 1 : 0)
