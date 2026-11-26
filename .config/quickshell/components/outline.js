.pragma library

// SVG path builders for the bar + attached-popup outlines (used with PathSvg).
// `i` is the inset (half the stroke width) so the stroke isn't clipped at
// the item edges.

// Popup hanging under the bar.
//   x0/x1      left/right edge of the panel body
//   h          current height (animates during open/close)
//   fl/fr      inverted ("flare") corner radius on the left/right top, 0 = flush
//   r          bottom corner radius
// Open path: starts and ends on the bar line (y = 0) so the top edge — where
// the popup merges into the bar — gets no stroke. Append "Z" for the fill.
function panel(x0, x1, h, fl, fr, r, i) {
    const bx0 = x0 + i, bx1 = x1 - i, by = h - i
    let p = fl > 0 ? `M ${bx0 - fl} 0 A ${fl} ${fl} 0 0 1 ${bx0} ${fl} `
                   : `M ${bx0} 0 `
    p += `L ${bx0} ${by - r} `
    if (r > 0) p += `A ${r} ${r} 0 0 0 ${bx0 + r} ${by} `
    p += `L ${bx1 - r} ${by} `
    if (r > 0) p += `A ${r} ${r} 0 0 0 ${bx1} ${by - r} `
    p += `L ${bx1} ${fr} `
    if (fr > 0) p += `A ${fr} ${fr} 0 0 1 ${bx1 + fr} 0 `
    return p
}

// The bar's border, clockwise from the top-left, skipping the bottom-edge
// ranges in `gaps` ([[x0, x1], ...] in the bar's own coordinates) where a
// popup is attached.
function bar(w, h, tl, tr, br, bl, gaps, i) {
    const R = w - i, B = h - i
    let p = `M ${i} ${i + tl} `
    if (tl > 0) p += `A ${tl} ${tl} 0 0 1 ${i + tl} ${i} `
    p += `L ${R - tr} ${i} `
    if (tr > 0) p += `A ${tr} ${tr} 0 0 1 ${R} ${i + tr} `
    p += `L ${R} ${B - br} `
    if (br > 0) p += `A ${br} ${br} 0 0 1 ${R - br} ${B} `

    // bottom edge, right → left, jumping over the gaps
    const xs = R - br, xe = i + bl
    let cur = xs
    gaps.slice().sort((a, b) => b[1] - a[1]).forEach(g => {
        const g0 = Math.max(g[0], xe), g1 = Math.min(g[1], xs)
        if (g1 <= g0 || g0 >= cur) return
        if (g1 < cur) p += `L ${g1} ${B} `
        p += `M ${g0} ${B} `
        cur = g0
    })
    p += `L ${xe} ${B} `

    if (bl > 0) p += `A ${bl} ${bl} 0 0 1 ${i} ${B - bl} `
    p += `L ${i} ${i + tl} `
    return p
}

// A free-standing panel (floating, Part 6.8): a rectangle with all corners
// rounded, closed. w / h its size, r the corner radius, i the inset.
function rounded(w, h, r, i) {
    const x0 = i, y0 = i, x1 = w - i, y1 = h - i
    const rr = Math.max(0, Math.min(r, (x1 - x0) / 2, (y1 - y0) / 2))
    return `M ${x0 + rr} ${y0} L ${x1 - rr} ${y0} A ${rr} ${rr} 0 0 1 ${x1} ${y0 + rr} `
         + `L ${x1} ${y1 - rr} A ${rr} ${rr} 0 0 1 ${x1 - rr} ${y1} `
         + `L ${x0 + rr} ${y1} A ${rr} ${rr} 0 0 1 ${x0} ${y1 - rr} `
         + `L ${x0} ${y0 + rr} A ${rr} ${rr} 0 0 1 ${x0 + rr} ${y0} Z`
}

// ── Theme outlines (theme engine, shape part) ────────────────────────────────
// Used only when the active theme sets a non-rounded outline or cut corners;
// Blur and the rounded themes keep panel() / bar() / rounded() above.
//
// A corner is a number (radius, 0 = square) or { cut: n } (cut on the diagonal).
//   shaped(w, h, c, i, openTop, lean)
//     w / h      size; i the inset (half the stroke)
//     c          { tl, tr, br, bl }
//     openTop    leave the top edge out (a panel that butts against the bar: its
//                top line is the bar's); append "Z" for the fill
//     lean       > 0: a parallelogram, both ends leaning like "/" by `lean` px
//                (Bleach's bar); corners are ignored then
function _corner(v) {
    if (v !== null && typeof v === "object") return { cut: Math.max(0, v.cut || 0), r: 0 }
    return { cut: 0, r: Math.max(0, v || 0) }
}
function shaped(w, h, c, i, openTop, lean) {
    const x0 = i, y0 = i, x1 = w - i, y1 = h - i
    if (lean > 0) {
        const L = Math.min(lean, (x1 - x0) / 3)
        // TL (x0 + L, y0) → TR (x1, y0) → BR (x1 - L, y1) → BL (x0, y1)
        return openTop ? `M ${x1} ${y0} L ${x1 - L} ${y1} L ${x0} ${y1} L ${x0 + L} ${y0} `
                       : `M ${x0 + L} ${y0} L ${x1} ${y0} L ${x1 - L} ${y1} L ${x0} ${y1} Z`
    }
    const lim = Math.max(0, Math.min((x1 - x0) / 2, (y1 - y0) / 2))
    const k = {}
    for (const n of ["tl", "tr", "br", "bl"]) {
        const q = _corner(c ? c[n] : 0)
        k[n] = { cut: Math.min(q.cut, lim), r: Math.min(q.r, lim) }
    }
    // each corner as: the point where the edge before it ends, then the corner itself
    const tl = k.tl, tr = k.tr, br = k.br, bl = k.bl
    const s = v => v.cut || v.r
    const arcOrLine = (v, x, y) => v.r > 0 ? `A ${v.r} ${v.r} 0 0 1 ${x} ${y} ` : `L ${x} ${y} `
    let p
    if (openTop) {
        // from the top-right corner's lower end, clockwise, back up to the top-left
        p = `M ${x1} ${y0 + s(tr)} `
    } else {
        p = `M ${x0 + s(tl)} ${y0} L ${x1 - s(tr)} ${y0} `
        p += arcOrLine(tr, x1, y0 + s(tr))
    }
    p += `L ${x1} ${y1 - s(br)} ` + arcOrLine(br, x1 - s(br), y1)
    p += `L ${x0 + s(bl)} ${y1} ` + arcOrLine(bl, x0, y1 - s(bl))
    p += `L ${x0} ${y0 + s(tl)} `
    if (!openTop) p += arcOrLine(tl, x0 + s(tl), y0) + "Z"
    return p
}

// An inner card's corners for shaped() (TH-D12): `cut` on the corners `which` names
// (all / far = bl + br / br / tl …), square elsewhere; never more than a quarter of the
// short side, so small rows keep their shape.
function cardCorners(w, h, cut, which) {
    const c = Math.max(0, Math.min(cut, Math.min(w, h) / 4))
    const on = n => which === "all" || (which === "far" && (n === "bl" || n === "br")) || which === n
    return { tl: on("tl") ? { cut: c } : 0, tr: on("tr") ? { cut: c } : 0,
             br: on("br") ? { cut: c } : 0, bl: on("bl") ? { cut: c } : 0 }
}

// The corners of a shaped outline as a list of rectangles to cut out of a blur
// region (Region can't do diagonals: a cut corner becomes a few stairs).
// Returns [{ x, y, w, h }] in the outline's own coordinates.
// the two corners outside a parallelogram (shaped(…, lean): TL (L, 0) … BL (0, h)),
// as strips to cut out of a blur region: `steps` strips per side, each covering the
// outside part of its row fully (a sliver of the shape loses blur, nothing outside gets it)
function leanStairs(w, h, lean, steps) {
    const out = [], n = Math.max(1, steps || 6), L = Math.min(lean, w / 3), t = h / n
    if (L <= 0) return out
    for (let j = 0; j < n; j++) {
        const left = L * (1 - j / n), right = L * (j + 1) / n
        out.push({ x: 0, y: j * t, w: left, h: t })
        out.push({ x: w - right, y: j * t, w: right, h: t })
    }
    return out
}

function cutStairs(w, h, c, steps) {
    const out = [], n = Math.max(1, steps || 4)
    const put = (name, sx, sy) => {
        const q = _corner(c ? c[name] : 0)
        if (q.cut <= 0) return
        for (let j = 0; j < n; j++) {
            const len = q.cut * (n - j) / n, t = q.cut / n
            // a strip t thick along the edge, shrinking towards the corner's diagonal
            const x = sx < 0 ? 0 : w - len, y = sy < 0 ? j * t : h - (j + 1) * t
            out.push({ x: x, y: y, w: len, h: t })
        }
    }
    put("tl", -1, -1); put("tr", 1, -1); put("br", 1, 1); put("bl", -1, 1)
    return out
}
