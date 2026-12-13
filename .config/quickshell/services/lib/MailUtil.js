.pragma library

// Mail helpers without QML (tests in tests/lib.test.mjs): conversations,
// day groups, reply / forward texts, addresses, the quick filter.

// "Re: AW: Fwd: Hello" → "Hello"
function baseSubject(s) {
    let t = String(s || "").trim()
    let prev
    do {
        prev = t
        t = t.replace(/^\s*((re|aw|antw|sv|vs|fw|fwd|wg|tr|rif|r)(\[\d+\])?\s*:\s*|\[[^\]]{1,40}\]\s*(?=(re|aw|fwd?|wg)\s*:))/i, "")
    } while (t !== prev)
    return t.trim()
}

function replySubject(s) { return "Re: " + baseSubject(s) }
function forwardSubject(s) { return "Fwd: " + baseSubject(s) }

// messages → conversations, newest first. Linked by Message-ID / References
// (In-Reply-To included); messages without any link stay on their own.
// [{ key, msgs (oldest first), latest, unread, flagged, attachments, subject, people }]
function threads(msgs) {
    const parent = {}
    const find = k => { while (parent[k] !== k) { parent[k] = parent[parent[k]]; k = parent[k] } return k }
    const union = (a, b) => {
        if (parent[a] === undefined) parent[a] = a
        if (parent[b] === undefined) parent[b] = b
        const ra = find(a), rb = find(b)
        if (ra !== rb) parent[rb] = ra
    }
    const keyOf = m => m.messageId || ("id:" + m.id)
    for (const m of msgs) {
        const k = keyOf(m)
        if (parent[k] === undefined) parent[k] = k
        for (const r of m.refs || []) union(r, k)
    }
    const groups = {}
    for (const m of msgs) {
        const root = find(keyOf(m))
        ;(groups[root] = groups[root] || []).push(m)
    }
    const out = []
    for (const k in groups) {
        const list = groups[k].slice().sort((a, b) => a.date - b.date)
        const last = list[list.length - 1]
        const people = []
        for (const m of list) {
            const n = displayName(m.from)
            if (n && !people.includes(n)) people.push(n)
        }
        out.push({
            key: k, msgs: list, latest: last.date, last: last,
            unread: list.filter(m => !m.seen).length,
            flagged: list.some(m => m.flagged),
            attachments: list.some(m => m.attachments > 0),
            subject: baseSubject(list[0].subject) || baseSubject(last.subject),
            people: people
        })
    }
    out.sort((a, b) => b.latest - a.latest)
    return out
}

// "Today" / "Yesterday" / weekday this week / "Last week" / "October" / "October 2025"
const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
const weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

function dayStart(t) { const d = new Date(t); d.setHours(0, 0, 0, 0); return d.getTime() }

function dayGroup(t, now) {
    const today = dayStart(now)
    const day = dayStart(t)
    const diff = Math.round((today - day) / 86400000)
    if (diff <= 0) return "Today"
    if (diff === 1) return "Yesterday"
    const nd = new Date(now)
    const mondayOffset = (nd.getDay() + 6) % 7
    if (diff <= mondayOffset) return weekdays[new Date(t).getDay()]
    if (diff <= mondayOffset + 7) return "Last week"
    const d = new Date(t)
    return months[d.getMonth()] + (d.getFullYear() === nd.getFullYear() ? "" : " " + d.getFullYear())
}

function pad(n) { return (n < 10 ? "0" : "") + n }

// list column: 14:05 today, "Mon" this week, 3 Oct this year, 3.10.25 older
function shortDate(t, now) {
    if (!t) return ""
    const d = new Date(t), n = new Date(now)
    const diff = Math.round((dayStart(now) - dayStart(t)) / 86400000)
    if (diff <= 0) return pad(d.getHours()) + ":" + pad(d.getMinutes())
    if (diff < 7) return weekdays[d.getDay()].slice(0, 3)
    if (d.getFullYear() === n.getFullYear()) return d.getDate() + " " + months[d.getMonth()].slice(0, 3)
    return d.getDate() + "." + (d.getMonth() + 1) + "." + String(d.getFullYear()).slice(2)
}

// a message's header: "Tue 1 Dec, 20:20" (the year too when it isn't this one)
function cardDate(t, now) {
    if (!t) return ""
    const d = new Date(t), n = new Date(now || Date.now())
    return weekdays[d.getDay()].slice(0, 3) + " " + d.getDate() + " " + months[d.getMonth()].slice(0, 3)
         + (d.getFullYear() !== n.getFullYear() ? " " + d.getFullYear() : "") + ", " + pad(d.getHours()) + ":" + pad(d.getMinutes())
}

function longDate(t) {
    const d = new Date(t)
    return weekdays[d.getDay()] + ", " + d.getDate() + " " + months[d.getMonth()] + " " + d.getFullYear()
         + ", " + pad(d.getHours()) + ":" + pad(d.getMinutes())
}

function displayName(a) {
    if (!a) return ""
    return (a.name || "").trim() || (a.email || "").split("@")[0]
}

function formatAddress(a) {
    if (!a || !a.email) return ""
    const n = (a.name || "").trim()
    if (!n) return a.email
    return (/[,;<>"@]/.test(n) ? "\"" + n.replace(/"/g, "") + "\"" : n) + " <" + a.email + ">"
}

const EMAIL = /^[^@\s<>,;"]+@[^@\s<>,;"]+\.[^@\s<>,;"]+$/

// "Lea <lea@x.org>, tom@x.org; \"Keller, Tom\" <t@k.ch>" → { list: [{name, email}], bad: ["…"] }
function parseAddresses(s) {
    const list = [], bad = []
    let cur = "", quoted = false, angle = false
    const parts = []
    for (const ch of String(s || "")) {
        if (ch === "\"") quoted = !quoted
        else if (ch === "<") angle = true
        else if (ch === ">") angle = false
        if ((ch === "," || ch === ";") && !quoted && !angle) { parts.push(cur); cur = "" } else cur += ch
    }
    parts.push(cur)
    for (let p of parts) {
        p = p.trim()
        if (!p) continue
        const m = /^(.*?)<\s*([^>]+?)\s*>\s*$/.exec(p)
        const a = m ? { name: m[1].trim().replace(/^"|"$/g, "").trim(), email: m[2] } : { name: "", email: p }
        if (EMAIL.test(a.email)) list.push(a); else bad.push(p)
    }
    return { list: list, bad: bad }
}

function sameAddress(a, b) { return String(a || "").trim().toLowerCase() === String(b || "").trim().toLowerCase() }

// who a reply goes to. mine: this account's addresses (not replied to)
function replyRecipients(m, mine, all) {
    const isMine = a => mine.some(x => sameAddress(x, a.email))
    let to = (m.replyTo && m.replyTo.length ? m.replyTo : [m.from]).filter(a => a && a.email)
    // replying to your own sent mail: to its recipients
    if (to.every(isMine) && m.to && m.to.length) to = m.to
    let cc = []
    if (all) {
        const seen = to.map(a => a.email.toLowerCase())
        for (const a of (m.to || []).concat(m.cc || [])) {
            const e = (a.email || "").toLowerCase()
            if (!e || isMine(a) || seen.includes(e)) continue
            seen.push(e)
            cc.push(a)
        }
    }
    return { to: to, cc: cc }
}

// "> " in front of every line, under "On <date>, <name> wrote:"
function quote(text, from, date) {
    const head = "On " + longDate(date) + ", " + (displayName(from) || "someone") + " wrote:"
    const body = String(text || "").replace(/\s+$/, "").split("\n").map(l => l.startsWith(">") ? ">" + l : "> " + l).join("\n")
    return head + "\n" + body
}

function forwardText(m, text) {
    const lines = ["-------- Forwarded message --------",
                   "Subject: " + (m.subject || ""),
                   "Date: " + longDate(m.date),
                   "From: " + formatAddress(m.from)]
    if (m.to && m.to.length) lines.push("To: " + m.to.map(formatAddress).join(", "))
    return lines.join("\n") + "\n\n" + String(text || "")
}

// plain text → HTML for the composer: links clickable, quoted lines ("> ") grey
function textToHtml(t) {
    const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    const link = s => s.replace(/\b(https?:\/\/[^\s<>"')\]]+)/g, '<a href="$1">$1</a>')
    return String(t || "").split("\n").map(l => {
        const h = link(esc(l)).replace(/ {2}/g, " &nbsp;")
        return /^\s*>/.test(l) ? '<span style="color:#7f7f7f">' + h + '</span>' : h
    }).join("<br>")
}

// a URL alone (pasted): becomes a link in the composer
function isUrl(t) { return /^\s*https?:\/\/[^\s<>"]+\s*$/.test(String(t || "")) }

// the quick filter. f: { unread, flagged, attachments, text }
function matches(m, f) {
    if (f.unread && m.seen) return false
    if (f.flagged && !m.flagged) return false
    if (f.attachments && !(m.attachments > 0)) return false
    const q = String(f.text || "").trim().toLowerCase()
    if (!q) return true
    const hay = [m.subject, m.from && m.from.name, m.from && m.from.email, m.preview,
                 (m.to || []).map(a => a.name + " " + a.email).join(" ")].join(" ").toLowerCase()
    return q.split(/\s+/).every(w => hay.includes(w))
}

// a stable color index for a sender (avatar circles)
function hue(s) {
    let h = 0
    for (const ch of String(s || "")) h = (h * 31 + ch.charCodeAt(0)) >>> 0
    return h % 8
}

function initials(a) {
    const n = displayName(a)
    const w = n.replace(/[^\p{L}\p{N} ]/gu, " ").trim().split(/\s+/).filter(x => x)
    if (w.length === 0) return "?"
    return (w[0][0] + (w.length > 1 ? w[w.length - 1][0] : "")).toUpperCase()
}

// collected addresses: newest use first, de-duplicated by address
// sent: these are people you wrote to (counted apart, they come first when completing)
function collect(book, addrs, now, sent) {
    const map = {}
    for (const a of book) map[a.email.toLowerCase()] = a
    for (const a of addrs) {
        if (!a || !EMAIL.test(a.email || "")) continue
        const k = a.email.toLowerCase()
        const old = map[k]
        map[k] = { name: a.name || (old ? old.name : ""), email: a.email, used: Math.max(now, old ? old.used : 0),
                   count: (old ? old.count : 0) + 1, sent: (old ? old.sent ?? 0 : 0) + (sent ? 1 : 0) }
    }
    return Object.values(map).sort((a, b) => b.used - a.used).slice(0, 2000)
}

// completions for what's being typed (the part after the last comma)
function complete(book, typed, limit) {
    const q = String(typed || "").split(/[,;]/).pop().trim().toLowerCase()
    if (q.length < 1) return []
    const hits = book.filter(a => a.email.toLowerCase().includes(q) || (a.name || "").toLowerCase().includes(q))
    // starts with it > people you wrote to > how often > how recently
    const score = a => (a.sent ?? 0) * 3 + a.count
    hits.sort((a, b) => {
        const sa = a.email.toLowerCase().startsWith(q) || (a.name || "").toLowerCase().split(/\s+/).some(w => w.startsWith(q))
        const sb = b.email.toLowerCase().startsWith(q) || (b.name || "").toLowerCase().split(/\s+/).some(w => w.startsWith(q))
        return (sb - sa) || (((b.sent ?? 0) > 0) - ((a.sent ?? 0) > 0)) || (score(b) - score(a)) || (b.used - a.used)
    })
    return hits.slice(0, limit || 6)
}

// replace the part being typed with a picked address
function insertAddress(text, a) {
    const parts = String(text || "").split(/([,;])/)
    parts[parts.length - 1] = (parts.length > 1 ? " " : "") + formatAddress(a)
    return parts.join("") + ", "
}

// mailto:a@b.c?subject=…&cc=…&body=… → { to, cc, bcc, subject, body } (other keys ignored)
function parseMailto(url) {
    const dec = s => { try { return decodeURIComponent(s) } catch (e) { return s } }
    const s = String(url || "").replace(/^mailto:/i, "")
    const q = s.indexOf("?")
    const out = { to: dec(q < 0 ? s : s.slice(0, q)), cc: "", bcc: "", subject: "", body: "" }
    if (q >= 0)
        for (const kv of s.slice(q + 1).split("&")) {
            const i = kv.indexOf("=")
            const k = dec((i < 0 ? kv : kv.slice(0, i)).replace(/\+/g, " ")).toLowerCase()
            const v = i < 0 ? "" : dec(kv.slice(i + 1).replace(/\+/g, "%20"))
            if (!(k in out)) continue
            out[k] = k === "to" ? [out.to, v].filter(x => x).join(", ") : v
        }
    // one line only where a line break would mean a new header
    for (const k of ["to", "cc", "bcc", "subject"]) out[k] = out[k].replace(/[\r\n]+/g, " ").trim()
    return out
}

// "anbei" / "attached" in what you wrote (not in the quoted part) but nothing attached
function mentionsAttachment(text) {
    const own = String(text || "").split("\n").filter(l => !/^\s*>/.test(l)).join("\n").split(/\n-- \n/)[0]
    return /\b(attach(ed|ment|ments)?|enclosed|anbei|angehängt|anhang|beigefügt|im anhang|pièces? jointes?|adjunto|allegat[oi])\b/i.test(own)
}

// ── Links ──
// &amp; &lt; &#39; &#x2F; … → the characters
function decodeEntities(s) {
    const named = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " }
    return String(s || "").replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) =>
        e[0] === "#" ? String.fromCodePoint(parseInt(e[1] === "x" || e[1] === "X" ? e.slice(2) : e.slice(1), e[1] === "x" || e[1] === "X" ? 16 : 10))
                     : named[e.toLowerCase()] ?? m)
}
// a message's links: href → the texts shown for it (to compare what a link says with where it goes)
function anchorTexts(html) {
    const out = {}
    const re = /<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>([\s\S]*?)<\/a>/gi
    let m
    while ((m = re.exec(String(html || "")))) {
        const href = decodeEntities(m[1] ?? m[2]).trim()
        const text = decodeEntities(m[3].replace(/<[^>]*>/g, "")).replace(/\s+/g, " ").trim()
        if (text) (out[href] = out[href] || []).push(text)
    }
    return out
}
// the host of a URL: lowercase, without user / port ("" when it has none)
function urlHost(u) {
    const m = /^[a-z][a-z0-9+.-]*:\/\/([^\/?#]*)/i.exec(String(u || "").trim())
    return m ? m[1].replace(/^.*@/, "").replace(/:\d+$/, "").replace(/^\[|\]$/g, "").toLowerCase() : ""
}
// the site a host belongs to, roughly: mail.google.com → google.com, shop.example.co.uk → example.co.uk
function siteOf(host) {
    const p = String(host || "").toLowerCase().replace(/^www\./, "").split(".").filter(x => x)
    if (p.length <= 2 || /^\d+$/.test(p[p.length - 1])) return p.join(".")
    const n = p[p.length - 1].length === 2 && ["co", "com", "org", "net", "ac", "gov", "edu"].includes(p[p.length - 2]) ? 3 : 2
    return p.slice(-n).join(".")
}
// the site a link's text claims ("paypal.com", "https://www.paypal.com/x"), else ""
function claimedHost(text) {
    const t = String(text || "").trim().replace(/^<|>$/g, "")
    const m = /^(?:https?:\/\/)?((?:[a-z0-9-]+\.)+[a-z]{2,})(?::\d+)?(?:[\/?#]\S*)?$/i.exec(t)
    return m ? m[1].toLowerCase().replace(/^www\./, "") : ""
}
// the hovered / clicked link: { url, scheme, host, site, warn } — warn: why it looks
// like a trick ("" when it doesn't). texts: what the message shows for it (anchorTexts)
function linkCheck(url, texts) {
    const u = String(url || "").trim()
    const scheme = (/^([a-z][a-z0-9+.-]*):/i.exec(u)?.[1] ?? "").toLowerCase()
    const host = urlHost(u)
    const site = siteOf(host)
    let warn = ""
    if (scheme && !["http", "https", "mailto", "tel"].includes(scheme))
        warn = "Opens a " + scheme + ": link, not a web page"
    else if (scheme === "http" || scheme === "https") {
        if (/^[a-z]+:\/\/[^\/?#]*@/i.test(u)) warn = "The part before the @ is a disguise, it goes to " + host
        else if (/^\d+(\.\d+){3}$/.test(host) || host.includes(":")) warn = "Goes to a bare IP address, not a named site"
        else if (/(^|\.)xn--/.test(host)) warn = "The address is written with look-alike letters (" + host + ")"
        else for (const t of texts || []) {
            const c = claimedHost(t)
            if (c && siteOf(c) !== site) { warn = "The text says " + c + ", but it goes to " + site; break }
        }
    }
    return { url: u, scheme: scheme, host: host, site: site, warn: warn }
}

// ── Dates in a message (for "Add to calendar") ──
const MONTHS = { jan: 0, januar: 0, january: 0, feb: 1, februar: 1, february: 1, mär: 2, märz: 2, maerz: 2, mar: 2, march: 2,
                 apr: 3, april: 3, mai: 4, may: 4, jun: 5, juni: 5, june: 5, jul: 6, juli: 6, july: 6,
                 aug: 7, august: 7, sep: 8, sept: 8, september: 8, okt: 9, oktober: 9, oct: 9, october: 9,
                 nov: 10, november: 10, dez: 11, dezember: 11, dec: 11, december: 11 }
// dates (with a time when one follows) in a message's text, from today on, at most `max`:
// [{ start, end, allDay, at, len }] (ms; at / len: where in the text, the time included;
// all: every one, the same date again too, no limit). 12.11.2026, 12.11., 2026-11-12,
// 12. November (2026), November 12(, 2026), 12 November 2026 — then "14:00", "um 14 Uhr",
// "2 pm", "14:00–15:30". Quoted lines (> …) are skipped. Ranges of days are one entry
// (allDay, end = the day after the last, like the calendar): "19.–21.05.2027",
// "19. bis 21. Mai", "19.05. – 21.05.2027", "May 19–21, 2027", "12.11.2026 bis 14.11.2026".
function findDates(text, now, max, all) {
    const t = String(text || "").split("\n").map(l => /^\s*>/.test(l) ? " ".repeat(l.length) : l).join("\n")
    const today = new Date(now); today.setHours(0, 0, 0, 0)
    const mon = "([a-zäA-ZÄ]{3,9})\\.?"
    const pats = [
        { re: /\b(\d{4})-(\d{2})-(\d{2})\b/g, f: m => [+m[1], +m[2] - 1, +m[3]] },
        { re: /\b(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})?(?!\d)/g, f: m => [m[3] ? (m[3].length === 2 ? 2000 + +m[3] : +m[3]) : 0, +m[2] - 1, +m[1]] },
        { re: new RegExp("\\b(\\d{1,2})\\.?\\s+" + mon + "(?:\\s+(\\d{4}))?", "g"), f: m => [m[3] ? +m[3] : 0, MONTHS[m[2].toLowerCase()], +m[1]] },
        { re: new RegExp("\\b" + mon + "\\s+(\\d{1,2})(?:st|nd|rd|th)?(?:,?\\s+(\\d{4}))?\\b", "g"), f: m => [m[3] ? +m[3] : 0, MONTHS[m[1].toLowerCase()], +m[2]] }
    ]
    const found = []
    for (let pi = 0; pi < pats.length; pi++) {
        const p = pats[pi]
        p.re.lastIndex = 0
        let m
        while ((m = p.re.exec(t))) {
            let [y, mo, d] = p.f(m)
            if (mo === undefined || mo < 0 || mo > 11 || d < 1 || d > 31) continue
            if (found.some(x => m.index < x.at + x.len && x.at < m.index + m[0].length)) continue   // another pattern's
            let date = new Date(y || today.getFullYear(), mo, d)
            if (date.getMonth() !== mo) continue                     // 31.02.
            if (!y && date < today) date = new Date(today.getFullYear() + 1, mo, d)
            if (date < today || date.getFullYear() > today.getFullYear() + 2) continue
            // a time right after it ("12.11. um 14:00", "Nov 12 at 2 pm", "14:00 – 15:30")
            const after = t.slice(m.index + m[0].length, m.index + m[0].length + 40)
            const tm = /^[^\S\n]*(?:,|um|ab|at|from|von|,?\s*\w{0,3}\.?)?[^\S\n]*(\d{1,2})(?:[:.](\d{2}))?[^\S\n]*(uhr|h\b|am|pm)?(?:[^\S\n]*(?:-|–|bis|to)[^\S\n]*(\d{1,2})(?:[:.](\d{2}))?[^\S\n]*(uhr|h\b|am|pm)?)?/i.exec(after)
            const hourOf = (h, ap) => { h = +h; if (/pm/i.test(ap || "") && h < 12) h += 12; if (/am/i.test(ap || "") && h === 12) h = 0; return h }
            let start = date.getTime(), end = 0, allDay = true, len = m[0].length
            // "14.11." / "14.11.2026" right after is the next date, not 14:11 ("12.11. bis 14.11.2026")
            const asDate = tm && /\d\.\d{2}$/.test(tm[0].replace(/\s+$/, "")) && after.charAt(tm[0].replace(/\s+$/, "").length) === "."
            if (tm && !asDate && (tm[2] !== undefined || tm[3]) && +tm[1] < 24 && +(tm[2] || 0) < 60) {
                len += tm[0].replace(/\s+$/, "").length
                const s = new Date(date); s.setHours(hourOf(tm[1], tm[3] || tm[6]), +(tm[2] || 0), 0, 0)
                start = s.getTime(); allDay = false
                if (tm[4] !== undefined && +tm[4] < 24) {
                    const e = new Date(date); e.setHours(hourOf(tm[4], tm[6]), +(tm[5] || 0), 0, 0)
                    if (e > s) end = e.getTime()
                }
            }
            found.push({ start: start, end: end, allDay: allDay, at: m.index, len: len,
                         day: date, yearGiven: !!y, pat: pi })
        }
    }
    found.sort((a, b) => a.at - b.at)
    joinRanges(t, found)
    for (const f of found) { delete f.day; delete f.yearGiven; delete f.pat }
    if (all) return found
    const out = []
    for (const f of found)
        if (!out.some(o => o.start === f.start)) out.push(f)
    return out.slice(0, max || 3)
}

// findDates' days → ranges, in place (see there). found: sorted by position, with
// day (Date), yearGiven, pat (0 ISO, 1 dd.mm., 2 "dd Month", 3 "Month dd")
const RANGE_SEP = "(?:-|–|—|bis(?:[^\\S\\n]+(?:zum|und[^\\S\\n]+mit))?|to|until|through|till)"
function joinRanges(t, found) {
    const DAY = 86400000
    const nextDay = d => new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime()
    const span = (s, e) => s < e && e - s <= 366 * DAY
    const setRange = (f, s, last) => { f.start = s.getTime(); f.end = nextDay(last); f.allDay = true }
    // two dates with only a range word between them: "19.05. – 21.05.2027"
    for (let i = 0; i + 1 < found.length; i++) {
        const a = found[i], b = found[i + 1]
        if (!a.allDay || !b.allDay || a.end || b.end) continue
        if (!new RegExp("^[^\\S\\n]*" + RANGE_SEP + "[^\\S\\n]*$", "i").test(t.slice(a.at + a.len, b.at))) continue
        let s = a.day
        if (!a.yearGiven) {
            s = new Date(b.day.getFullYear(), s.getMonth(), s.getDate())
            if (s > b.day) s = new Date(b.day.getFullYear() - 1, s.getMonth(), s.getDate())
        }
        if (!span(s.getTime(), b.day.getTime())) continue
        setRange(a, s, b.day)
        a.len = b.at + b.len - a.at
        found.splice(i + 1, 1)
    }
    for (const f of found) {
        if (!f.allDay || f.end) continue
        // a bare day before it: "19.–21.05.2027", "19. bis 21. Mai"
        if (f.pat === 1 || f.pat === 2) {
            const before = t.slice(Math.max(0, f.at - 20), f.at)
            const m = new RegExp("(?:^|[^\\d.:,/])(\\d{1,2})\\.?[^\\S\\n]*" + RANGE_SEP + "[^\\S\\n]*$", "i").exec(before)
            if (m && +m[1] >= 1 && +m[1] < f.day.getDate()) {
                const s = new Date(f.day.getFullYear(), f.day.getMonth(), +m[1])
                const back = before.length - m.index - (m[0].length - m[0].replace(/^[^\d]/, "").length)
                setRange(f, s, f.day)
                f.at -= back; f.len += back
                continue
            }
        }
        // a bare day after it: "May 19–21, 2027"
        if (f.pat === 3) {
            const m = new RegExp("^[^\\S\\n]*" + RANGE_SEP + "[^\\S\\n]*(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?[^\\S\\n]+(\\d{4})\\b)?", "i").exec(t.slice(f.at + f.len))
            if (m && +m[1] > f.day.getDate() && +m[1] <= 31) {
                const y = m[2] ? +m[2] : f.day.getFullYear()
                const s = new Date(y, f.day.getMonth(), f.day.getDate()), e = new Date(y, f.day.getMonth(), +m[1])
                if (e.getMonth() !== s.getMonth()) continue
                setRange(f, s, e)
                f.len += m[0].length
            }
        }
    }
}

// the dates in a message's HTML as links (qsdate:start-end-allDay), so a click on one makes a
// calendar event; text inside links / <style> stays as it is. style: the links' CSS,
// mark: HTML after the date inside the link (an icon)
function linkDates(html, now, style, mark) {
    let inLink = 0, skip = 0
    return String(html || "").split(/(<[^>]*>)/).map(seg => {
        if (seg.startsWith("<")) {
            if (/^<a\b/i.test(seg)) inLink++
            else if (/^<\/a\s*>/i.test(seg)) inLink = Math.max(0, inLink - 1)
            else if (/^<(style|script|title)\b/i.test(seg)) skip++
            else if (/^<\/(style|script|title)\s*>/i.test(seg)) skip = Math.max(0, skip - 1)
            return seg
        }
        if (inLink || skip || !/\d/.test(seg)) return seg
        // entities (&nbsp; …) as spaces of their length: the positions stay the same
        const ds = findDates(seg.replace(/&[a-z0-9#]+;/gi, e => " ".repeat(e.length)), now, 0, true)
        let out = "", pos = 0
        for (const d of ds) {
            if (d.at < pos) continue
            out += seg.slice(pos, d.at) + '<a href="qsdate:' + d.start + "-" + d.end + "-" + (d.allDay ? 1 : 0) + '"'
                 + (style ? ' style="' + style + '"' : "") + ">" + seg.slice(d.at, d.at + d.len) + (mark || "") + "</a>"
            pos = d.at + d.len
        }
        return out + seg.slice(pos)
    }).join("")
}
// qsdate:start-end-allDay → { start, end, allDay } (null: not one)
function parseDateLink(url) {
    const m = /^qsdate:(\d+)-(\d+)-([01])$/.exec(String(url || ""))
    return m ? { start: +m[1], end: +m[2], allDay: m[3] === "1" } : null
}

// After rows are taken away (archive / delete / move): the row to open instead of
// the open one. keys: the list top to bottom; gone: the keys going away. The next
// row below that stays, else the nearest above; "" when the open row stays or none is left.
function nextKey(keys, gone, open) {
    const away = {}
    for (const k of gone || []) away[k] = true
    if (!open || !away[open]) return ""
    const i = keys.indexOf(open)
    if (i < 0) return ""
    for (let j = i + 1; j < keys.length; j++) if (!away[keys[j]]) return keys[j]
    for (let j = i - 1; j >= 0; j--) if (!away[keys[j]]) return keys[j]
    return ""
}

// Text from a mail for a notification body (the card shows bodies as rich text):
// no tags, so a subject can't bring links or markup. A plain "&" stays as it is,
// so the lock screen (which shows bodies as plain text) doesn't show "&amp;".
function notifyText(s) {
    return String(s || "").replace(/&(?=#?[A-Za-z0-9]+;)/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

// ── One-time codes in new mail ──────────────────────────────────────────────
// findCode(subject, text) → { code, shown } or null: a login / verification /
// 2FA code ("123456 is your … code", "Dein Anmeldecode lautet 123 456").
// shown: as written; code: what gets copied (digits without spaces / dashes).
// Careful on purpose: a number only counts next to a word for a code, and
// promo / zip / QR / error "codes", years, prices, dates, times, phone, order
// and tracking numbers are skipped. No lookbehind: QML's JS engine is not node.
const CODE_GOOD_PREFIX = ["login", "anmelde", "bestätigungs", "bestaetigungs", "sicherheits", "verifizierungs",
    "verifikations", "einmal", "zugangs", "freischalt", "freischaltungs", "authentifizierungs", "authentisierungs",
    "prüf", "pass", "sms", "otp", "2fa", "security", "anmeldungs", "bestätigung", "pin", "email", "mail",
    "zweifaktor", "onetime", "aktivierungs", "verification", "activation", "access", "signin"]
// "<word> code": not a login code
const CODE_BAD_BEFORE = /(promo|promotional|discount|coupon|voucher|gift|redeem|referral|invite|invitation|qr|zip|postal|post|area|country|error|source|dress|bar|tracking|rabatt|gutschein|aktions|fehler|quell|einlöse|geschenk|empfehlungs)[\s:-]*$/
const CODE_STRONG_BEFORE = /(verification|login|log-in|log in|sign-in|sign in|signin|security|confirmation|one-time|one time|single-use|temporary|authentication|access|activation|otp|2fa|two-factor|2-step|verify|bestätigungs?|anmelde|sicherheits)[\s:-]*$/
// a plain "code" only counts with a direct link to the number: "code: 123456", "code is …",
// "Code lautet …", or "code to sign in: …"
const CODE_WEAK_LINK = /^\s*([:=]|is\b|ist\b|lautet\b)|(sign[- ]?in|log[- ]?in|anmeld|einlogg|verif|bestätig|confirm)[^.!?]*([:=]|\bis|\bist|\blautet)\s*$/
// shop wording: then a mixed letters-and-digits code needs a clear code word (no "Use code SAVE20")
const CODE_PROMO = /\d\s?%|% off|discount|rabatt|spar|checkout|\bsale\b|gutschein|coupon|voucher|angebot|\bshop/
const CODE_WORDS = /[a-zäöüß0-9-]*code[sn]?(?![a-zäöüß])|\b(?:pin|tan|passcode|otp|2fa)\b|one[- ]time|einmal(?:passwort|kennwort)|two[- ](?:factor|step)|2-step|zwei-faktor/g
// "code of conduct", "code review": not a code to type in
const CODE_BAD_AFTER = /^[\s-]*(of conduct|of practice|of ethics|review|editor|snippet|block|base\b|name\b)/
const CODE_CANDIDATE = /(?:^|[^A-Za-z0-9])((?:G-)?(?:\d{3}[ -]\d{3}|\d{4}[ -]\d{4}|\d{4,8}|(?=[A-Z0-9]*\d)(?=[A-Z0-9]*[A-Z])[A-Z0-9]{5,8}))(?![A-Za-z0-9])/g
const CODE_NOT_BEFORE = /((^|[^a-zäöüß])(order|bestell|invoice|rechnung|kunden|customer|iban|tracking|sendung|ticket|referenz|reference|ref|nr|no|plz|zip|postal|postleitzahl|tel|phone|telefon|fax|mobile|handy|hotline|article|artikel|version)|number|nummer)[\s.:#-]*$|[+#$€£¥(]\s*$|(^|[^a-z])(eur|usd|chf|gbp)\s*$/
const CODE_NOT_AFTER = /^\s*(€|\$|£|%|eur\b|usd\b|chf\b|,-|x\b|min|minute|sek|sec|second|std\b|stunde|hour|hrs\b|h\b|tag|day|mb\b|gb\b|kb\b|km\b|kg\b|px\b|uhr\b|am\b|pm\b|mal\b|times\b)/

function codeAnchors(low) {
    const out = []
    let m
    CODE_WORDS.lastIndex = 0
    while ((m = CODE_WORDS.exec(low)) !== null) {
        const w = m[0]
        let strong = !/code[sn]?$/.test(w)          // otp, one-time, passcode, …
        let ok = true
        if (!strong) {
            const prefix = w.replace(/code[sn]?$/, "").replace(/-/g, "")
            if (CODE_BAD_AFTER.test(low.slice(m.index + w.length, m.index + w.length + 16))) ok = false
            else if (prefix === "") {
                const before = low.slice(Math.max(0, m.index - 25), m.index)
                if (CODE_BAD_BEFORE.test(before)) ok = false
                else strong = CODE_STRONG_BEFORE.test(before)
            } else if (CODE_GOOD_PREFIX.indexOf(prefix) >= 0) strong = true
            else ok = false                          // gutscheincode, qr-code, barcode, …
        }
        if (ok) out.push({ start: m.index, end: m.index + w.length, strong: strong })
    }
    return out
}

function codeCandidates(hay, low) {
    const out = []
    let m
    CODE_CANDIDATE.lastIndex = 0
    while ((m = CODE_CANDIDATE.exec(hay)) !== null) {
        const shown = m[1]
        const start = m.index + m[0].length - shown.length, end = start + shown.length
        if (m[0].length > shown.length) CODE_CANDIDATE.lastIndex = end   // the next one may start right after
        const digits = shown.replace(/^G-/, "").replace(/[ -]/g, "")
        const isDigits = /^\d+$/.test(digits)
        if (isDigits && (digits.length < 4 || digits.length > 8)) continue
        if (/^\d{4}$/.test(digits) && /^(19|20)\d\d$/.test(digits)) continue            // a year
        if (/^\d{4}[ -]\d{4}$/.test(shown) && /^(19|20)\d\d[ -](19|20)\d\d$/.test(shown)) continue
        const b2 = hay.slice(Math.max(0, start - 2), start), a2 = hay.slice(end, end + 2)
        if (/\d[.,:\/]$/.test(b2) || /^[.,:\/]\d/.test(a2)) continue                  // 1.234,56 · 30.11. · 18:45
        if (/\d $/.test(b2) || /^ \d/.test(a2)) continue                               // +41 79 123 45 67
        if (CODE_NOT_BEFORE.test(low.slice(Math.max(0, start - 30), start))) continue
        if (CODE_NOT_AFTER.test(low.slice(end, end + 12))) continue
        out.push({ start: start, end: end, shown: shown, code: isDigits ? digits : shown, digits: isDigits })
    }
    return out
}

function findCode(subject, text) {
    const hay = (String(subject || "") + " \n " + String(text || "")).slice(0, 6000)
        .replace(/(https?:\/\/|www\.)\S+/gi, " ").replace(/\S+@\S+\.\S+/g, " ")
        .replace(/[ \s]+/g, " ")
    const low = hay.toLowerCase()
    const anchors = codeAnchors(low)
    if (anchors.length === 0) return null            // no word about a code anywhere
    const promo = CODE_PROMO.test(low)
    const cands = codeCandidates(hay, low)
    if (cands.length === 0) return null
    let best = null
    const near = {}
    for (const c of cands) {
        for (const a of anchors) {
            if (promo && !c.digits && !a.strong) continue
            const after = c.start >= a.end && c.start - a.end <= 60
                && (a.strong || CODE_WEAK_LINK.test(low.slice(a.end, c.start)))
            // "123456 is your code", "123456 – Ihr Anmeldecode"
            const before = a.start >= c.end && a.start - c.end <= 40 && /^\s*([:=\-–—]|is\b|ist\b)/i.test(hay.slice(c.end, a.start))
            if (after || before) {
                if (!best) best = c
                near[c.code] = true
            }
        }
    }
    if (Object.keys(near).length > 1) return null    // two different numbers: don't guess
    // a code set apart from its heading (big box in an HTML mail): only with clear
    // wording, and only when it is the one number of its kind in the whole mail
    if (!best && anchors.some(a => a.strong)) {
        const solo = cands.filter(c => c.digits && c.code.length >= 6)
        if (solo.length > 0 && solo.every(c => c.code === solo[0].code)) best = solo[0]
    }
    return best ? { code: best.code, shown: best.shown } : null
}
