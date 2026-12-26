.pragma library

// The folders visited lately (the sidebar's "History"; state file key "visited"):
// [{ p: path, t: ms, u: server address or "" }], newest first, each folder once.
//   clean(v)                     what's usable of a stored value
//   add(list, p, t, u, max)      `p` to the front (taken out further down), at most `max`
//   forget(list, paths)          without those folders
//   under(p, base)               `p` is `base` or inside it

var max = 200

function clean(v) {
    if (!Array.isArray(v)) return []
    const seen = {}, out = []
    for (const e of v) {
        if (!e || typeof e.p !== "string" || e.p.charAt(0) !== "/" || seen[e.p]) continue
        seen[e.p] = true
        out.push({ p: e.p, t: typeof e.t === "number" && isFinite(e.t) ? e.t : 0, u: typeof e.u === "string" ? e.u : "" })
        if (out.length >= max) break
    }
    return out
}
function add(list, p, t, u, most) {
    if (typeof p !== "string" || p.charAt(0) !== "/") return list
    return [{ p: p, t: t, u: u || "" }].concat(list.filter(e => e.p !== p)).slice(0, most || max)
}
function forget(list, paths) { return list.filter(e => paths.indexOf(e.p) < 0) }
function under(p, base) { return p === base || p.indexOf(base === "/" ? "/" : base + "/") === 0 }
