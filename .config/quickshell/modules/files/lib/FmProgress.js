.pragma library

// A running operation's progress as the Files window shows it (spec 001): the
// bar never goes back, the speed is a smoothed recent one, the time left only
// shows once it means something.
//   fraction(j) · step(j, m, now) → patch for a progress line m · aggregate(jobs) · detail(j, bytesFmt)
// A job (FmOps.jobs) carries done / total / bytes / totalBytes from the backend,
// plus what step() keeps: shown (0…1, only rises), phase ("copy" | "flush"),
// speed (bytes/s, 0 = not known yet), left (seconds, -1 = not shown),
// sampleAt / sampleBytes / since (the speed's last sample, first sample's time),
// stalled (the backend: nothing moved on a share for 5 s; its next progress line ends it).

const SAMPLE_MS = 1000         // one speed sample a second
const SETTLE_MS = 2000         // no time left before this much copying
const KEEP = 0.75              // weight of the old speed per sample

function fraction(j) {
    let f = 0
    if (j.totalBytes > 0) f = j.bytes / j.totalBytes
    else if (j.total > 0) f = j.done / j.total
    return Math.max(0, Math.min(1, f || 0))
}

function step(j, m, now) {
    const p = {
        done: m.done, total: m.total, bytes: m.bytes, totalBytes: m.totalBytes,
        current: m.current, paused: m.paused === true, phase: m.phase === "flush" ? "flush" : "copy",
        stalled: m.stalled === true          // on a share that stopped answering (spec 005)
    }
    p.shown = p.phase === "flush" ? 1 : Math.max(j.shown ?? 0, fraction(p))

    // speed and time left change only when a sample lands (about once a second)
    let at = j.sampleAt ?? 0, base = j.sampleBytes ?? 0, speed = j.speed ?? 0, since = j.since ?? 0
    let left = j.left ?? -1
    if (p.paused || p.stalled || p.phase === "flush" || !(p.bytes > 0)) {
        // paused, finishing, or still counting: no speed; it starts fresh afterwards
        at = 0; base = 0; speed = 0; since = 0; left = -1
    } else if (at === 0 || p.bytes < base) {
        // the first bytes, or a retried file went back: a new base
        at = now; base = p.bytes
        if (since === 0) since = now
    } else if (now - at >= SAMPLE_MS) {
        const inst = (p.bytes - base) * 1000 / (now - at)
        speed = speed > 0 ? KEEP * speed + (1 - KEEP) * inst : inst
        at = now; base = p.bytes
        left = speed > 0 && now - since >= SETTLE_MS && p.totalBytes > 0
             ? Math.max(0, (p.totalBytes - p.bytes) / speed) : -1
    }
    p.sampleAt = at; p.sampleBytes = base; p.speed = speed; p.since = since; p.left = left
    return p
}

// the toolbar's one bar: every job, weighted by its size; one that has ended counts as full
function aggregate(jobs) {
    let sum = 0, weight = 0
    for (const j of jobs) {
        const w = j.totalBytes > 0 ? j.totalBytes : j.total > 0 ? j.total : 0
        if (w <= 0) continue
        sum += (j.state && j.state !== "running" ? 1 : j.shown ?? fraction(j)) * w
        weight += w
    }
    return weight > 0 ? Math.max(0, Math.min(1, sum / weight)) : 0
}

function timeLeft(s) {
    if (s < 60) return Math.max(1, Math.ceil(s)) + " s left"
    if (s < 3600) return Math.ceil(s / 60) + " min left"
    const h = Math.floor(s / 3600)
    return h + " h " + Math.ceil((s - h * 3600) / 60) + " min left"
}

// the line under a job's bar; bytesFmt: Format.bytes
function detail(j, bytesFmt) {
    if (j.state === "failed") return j.error
    if (j.state === "cancelled") return "Stopped"
    if (j.state === "done") return "Done"
    if (j.phase === "flush") return "Finishing writing to the drive…"
    const parts = []
    if (j.totalBytes > 0) parts.push(bytesFmt(j.bytes) + " of " + bytesFmt(j.totalBytes))
    else if (j.total > 0) parts.push(j.done + " of " + j.total)
    if (j.stalled) return (parts.length ? parts[0] + "  ·  " : "") + "stalled: the server isn't answering"
    if (j.paused) parts.push("paused")
    else {
        if (j.speed > 0 && j.totalBytes > 0) parts.push(bytesFmt(j.speed) + "/s")
        if (j.left >= 0) parts.push(timeLeft(j.left))
    }
    return parts.join("  ·  ")
}
