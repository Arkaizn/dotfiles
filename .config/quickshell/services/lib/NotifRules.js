.pragma library

// Per-app notification rules (Settings.notifications.rules, services/Notifs.qml):
// [{ app, action: "normal" | "silent" | "hide" }]. app is matched case-insensitively
// against the notification's app name, "*" = any text; the first matching rule wins.
// Every function returns a new array and leaves the one it got alone.

function _list(rules) { return Array.isArray(rules) ? rules.filter(r => r && typeof r.app === "string" && r.app.trim() !== "") : [] }
function _key(s) { return String(s ?? "").trim().toLowerCase() }
function _action(r) { return r.action === "silent" || r.action === "hide" ? r.action : "normal" }
function _exact(r, name) { return _key(r.app) === _key(name) }

function matches(rule, name) {
    if (!rule || typeof rule.app !== "string" || rule.app.trim() === "") return false
    const pat = _key(rule.app).split("*").map(x => x.replace(/[.+?^${}()|[\]\\]/g, "\\$&")).join(".*")
    return new RegExp("^" + pat + "$").test(_key(name))
}

// index of the rule that decides for this app, -1 = none
function _first(rules, name) {
    for (let i = 0; i < rules.length; i++) if (matches(rules[i], name)) return i
    return -1
}

function ruleFor(rules, name) {
    const list = _list(rules)
    const i = _first(list, name)
    return i < 0 ? "normal" : _action(list[i])
}

// Quick mute: an exact-name "silent" rule that wins (an exact "hide" stays "hide").
// Put in front of whatever rule would still let the app pop up.
function mute(rules, name) {
    const n = String(name ?? "").trim()
    const list = _list(rules)
    if (n === "" || n === "Unknown") return list
    const i = _first(list, n)
    if (i < 0) return list.concat([{ app: n, action: "silent" }])
    if (_exact(list[i], n)) return list.map((r, k) => k === i ? { app: r.app, action: _action(r) === "hide" ? "hide" : "silent" } : r)
    if (_action(list[i]) !== "normal") return list          // a wildcard already mutes it
    const hide = list.some(r => _exact(r, n) && _action(r) === "hide")
    const rest = list.filter(r => !_exact(r, n))
    const j = _first(rest, n)
    return rest.slice(0, j).concat([{ app: n, action: hide ? "hide" : "silent" }], rest.slice(j))
}

// Unmute: drop the exact-name rules. If a wildcard still mutes the app, an exact
// "normal" rule in front of it brings back this app only. A name with "*" is a
// rule as written (the muted list's wildcard rows): only that rule goes.
function unmute(rules, name) {
    const n = String(name ?? "").trim()
    const rest = _list(rules).filter(r => !_exact(r, n))
    if (n === "" || n.includes("*") || ruleFor(rest, n) === "normal") return rest
    const j = _first(rest, n)
    return rest.slice(0, j).concat([{ app: n, action: "normal" }], rest.slice(j))
}

// the muting rules (silent / hide), once per app name as written
function muted(rules) {
    const seen = {}, out = []
    for (const r of _list(rules)) {
        const a = _action(r), k = _key(r.app)
        if (a === "normal" || seen[k]) continue
        seen[k] = true
        out.push({ app: r.app.trim(), action: a })
    }
    return out
}

// Undo a quick mute. Nothing changed since → the rules from before, exactly.
// Changed elsewhere meanwhile → take out only the mute's own change: this app's
// exact-name rules as they are now go, the ones from before come back.
function undo(current, before, after, name) {
    const cur = _list(current)
    if (JSON.stringify(cur) === JSON.stringify(_list(after))) return _list(before)
    const n = String(name ?? "").trim()
    const old = _list(before)
    const out = cur.filter(r => !_exact(r, n))
    // put the old exact-name rules back at their old places (as far as the list still reaches)
    old.forEach((r, i) => {
        if (!_exact(r, n)) return
        out.splice(Math.min(i, out.length), 0, r)
    })
    return out
}

// an app name handed in from outside (IPC): "" if fine, else what's wrong
function validName(s) {
    if (typeof s !== "string" || s.trim() === "") return "no app name"
    if (s.length > 200) return "app name too long"
    if (/[\u0000-\u001f\u007f]/.test(s)) return "control characters in the app name"
    return ""
}
