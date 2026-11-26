.pragma library
// Timing helpers for the transition kinds (kinds/*.qml): the approved demos are
// Web Animations keyframes, so these reproduce CSS easing on a progress p (0..1).

function seg(p, a, b) { return Math.max(0, Math.min(1, (p - a) / (b - a))) }
function mix(a, b, t) { return a + (b - a) * t }

// CSS cubic-bezier(x1, y1, x2, y2) at progress t
function bezier(x1, y1, x2, y2, t) {
    if (t <= 0) return 0
    if (t >= 1) return 1
    const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
    const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
    let u = t
    for (let i = 0; i < 8; i++) {                    // Newton on x(u) = t
        const x = ((ax * u + bx) * u + cx) * u - t
        const d = (3 * ax * u + 2 * bx) * u + cx
        if (Math.abs(x) < 1e-5 || Math.abs(d) < 1e-6) break
        u -= x / d
    }
    u = Math.max(0, Math.min(1, u))
    return ((ay * u + by) * u + cy) * u
}
// the curves the demos use
function std(t) { return bezier(0.215, 0.61, 0.355, 1, t) }         // E.std
function inOut(t) { return bezier(0.42, 0, 0.58, 1, t) }            // CSS ease-in-out
function easeOut(t) { return bezier(0, 0, 0.58, 1, t) }             // CSS ease-out

// keyframes [[offset, value], …] at p, linear between them (offsets ascending)
function keys(k, p) {
    if (p <= k[0][0]) return k[0][1]
    for (let i = 1; i < k.length; i++)
        if (p <= k[i][0]) return mix(k[i - 1][1], k[i][1], seg(p, k[i - 1][0], k[i][0]))
    return k[k.length - 1][1]
}
