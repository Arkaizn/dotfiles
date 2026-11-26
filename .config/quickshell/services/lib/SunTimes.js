.pragma library
// Sunrise / sunset without asking for a location (Tokyo Ghoul's lily, ghoul/v1 → Special: "night = between
// today's sunset and sunrise, computed from the system's timezone and date"). The place is the timezone's
// own reference city from tzdata's zone1970.tab (e.g. Europe/Zurich → 47°23'N 8°32'E): close enough for
// "is it night", never a real location. NOAA's short formula, ±2 min away from the poles.

// "+4723+00832" (±DDMM±DDDMM or ±DDMMSS±DDDMMSS) → { lat, lon } in degrees, or null
function parseCoord(s) {
    const m = /^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$/.exec(String(s ?? ""))
    if (!m) return null
    const deg = (sg, d, mi, se) => (sg === "-" ? -1 : 1) * (Number(d) + Number(mi) / 60 + Number(se ?? 0) / 3600)
    return { lat: deg(m[1], m[2], m[3], m[4]), lon: deg(m[5], m[6], m[7], m[8]) }
}

// zone1970.tab text + a zone name → { lat, lon } or null
function zoneCoord(tabText, zone) {
    if (typeof tabText !== "string" || !zone) return null
    for (const line of tabText.split("\n")) {
        if (line.startsWith("#")) continue
        const f = line.split("\t")
        if (f.length >= 3 && f[2] === zone) return parseCoord(f[1])
    }
    return null
}

// { rise, set } as Date for the local day of `date` at lat / lon; polar day / night: rise = set = null and
// `polar` = "day" | "night"
function sunTimes(date, lat, lon) {
    const rad = Math.PI / 180
    const start = new Date(date.getFullYear(), date.getMonth(), date.getDate())
    const doy = Math.round((start - new Date(date.getFullYear(), 0, 1)) / 86400000) + 1
    const g = 2 * Math.PI / 365 * (doy - 1 + 0.5)
    const eqt = 229.18 * (0.000075 + 0.001868 * Math.cos(g) - 0.032077 * Math.sin(g) - 0.014615 * Math.cos(2 * g) - 0.040849 * Math.sin(2 * g))
    const decl = 0.006918 - 0.399912 * Math.cos(g) + 0.070257 * Math.sin(g) - 0.006758 * Math.cos(2 * g)
               + 0.000907 * Math.sin(2 * g) - 0.002697 * Math.cos(3 * g) + 0.00148 * Math.sin(3 * g)
    const cosH = (Math.cos(90.833 * rad) - Math.sin(lat * rad) * Math.sin(decl)) / (Math.cos(lat * rad) * Math.cos(decl))
    if (cosH > 1) return { rise: null, set: null, polar: "night" }
    if (cosH < -1) return { rise: null, set: null, polar: "day" }
    const ha = Math.acos(cosH) / rad
    const utcMid = Date.UTC(date.getFullYear(), date.getMonth(), date.getDate())
    // minutes after UTC midnight of that calendar day; the local day may need the neighbouring UTC day
    const at = min => new Date(utcMid + min * 60000)
    let rise = at(720 - 4 * (lon + ha) - eqt), set = at(720 - 4 * (lon - ha) - eqt)
    return { rise: rise, set: set, polar: "" }
}

// is `now` night at lat / lon (after today's sunset or before today's sunrise)? + when it next changes
function nightState(now, lat, lon) {
    const t = sunTimes(now, lat, lon)
    if (t.polar) {
        const next = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 0, 0, 30)
        return { night: t.polar === "night", next: next }
    }
    if (now < t.rise) return { night: true, next: t.rise }
    if (now < t.set) return { night: false, next: t.set }
    const tomorrow = sunTimes(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 12), lat, lon)
    return { night: true, next: tomorrow.rise ?? new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 0, 0, 30) }
}
