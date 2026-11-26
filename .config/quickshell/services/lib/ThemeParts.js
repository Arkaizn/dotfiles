.pragma library
// Theme part hooks (theme engine, PHASE2_PROGRESS S7). A theme names a built-in look
// for a part's field (theme.json: "popups": { "frame": "system" }); it never ships QML.
// A surface hosts a PartSlots item for the fields it shows; the slot loads the file
// registered here for "<part>.<field>=<value>" from components/themeparts/, and
// nothing else: an unregistered value, Blur (no value) or a part that is off loads
// nothing and logs nothing. List fields (decorations.bar) give one key per id.
//
// Which surface hosts what (from the approved designs, brain/projects/themes):
//   popups.frame / numeral, extras.scenario   notification cards (NotifPopupCard)
//   dialogs.frame                             polkit, secret, confirm Modal (the card)
//   decorations.bar / lily / crystals /
//              spider / texture                the bar (behind its sections)
//   decorations.texture                       bar panels (BarPopup)
//   extras.hpBar                              the bar's battery module
// The looks themselves: Phase 5 (brain/projects/themes/PHASE5.md), one file per look.
var IMPL = {
    "popups.frame=rails": "SystemFrame.qml",       // ORV v10 system window
    "dialogs.frame=rails": "SystemFrame.qml",
    "popups.frame=plain": "RuleFrame.qml",         // Tokyo Ghoul: square card, a red rule on the left, critical bleeds red
    "dialogs.frame=plain": "RuleFrame.qml",
    "popups.frame=paper": "PaperFrame.qml",        // Attack on Titan: an old paper note
    "dialogs.frame=paper": "PaperFrame.qml",       // (password / polkit; the confirm Modal skips it: PartSlots.except)
    "popups.frame=hud": "HudFrame.qml",            // Cyberpunk: chamfered HUD frame with a side bar
    "dialogs.frame=hud": "HudFrame.qml",
    "popups.frame=system": "GameWindow.qml",       // Sword Art Online: a light game-menu window with a colour strip
    "dialogs.frame=system": "GameWindow.qml",
    "popups.frame=comic": "ComicFrame.qml",        // Spider: halftone panel, a tilted name tag, red when critical
    "dialogs.frame=comic": "ComicFrame.qml",
    "popups.numeral=true": "Numeral.qml",          // Bleach: the popup's number (01, 02 …, "!" when critical)
    "extras.hpBar=true": "HpBar.qml",              // SAO: the battery as an HP bar (bar button + low-battery notification)
    // bar decorations (Phase 5 stage 2)
    "decorations.lily=true": "LilyBar.qml",        // Tokyo Ghoul: the spider lily, in bloom at night
    "decorations.bar=rule-bottom": "RuleBar.qml",  // Tokyo Ghoul: a red rule along the bar's inner edge
    "decorations.bar=hud-line": "HudBar.qml",      // Cyberpunk: three-colour edge, ticks, status line
    "decorations.bar=ticks": "HudBar.qml",
    "decorations.bar=status-line": "HudBar.qml",
    "decorations.bar=corner-webs": "WebBar.qml",   // Spider: webs in the corners, half-webs and threads
    "decorations.bar=half-webs": "WebBar.qml",
    "decorations.spider=true": "SpiderBar.qml",    // Spider: the little spider hanging from the bar
    "decorations.crystals=true": "CrystalBar.qml", // Re:Zero: the crystal on the bar's top edge
    "decorations.texture=stone": "StoneTexture.qml" // AoT: grain + courses on the bar and its panels, the regiment tag
    // "panel" (Ninjago, Re:Zero) and "slash" (Bleach: its cut is shape.cuts.notification) = the host's own card;
}

// What a look changes about its host, besides drawing: fill = the look draws the card's fill and border
// (the host goes transparent); ink = palette role for the text on it (paper); room = px of space the look
// needs above the card (a tag sticking out); pad = extra left padding of the content (a numeral column);
// label = the app-name line: a Colors role for its colour, or "none" to hide it; overhang = px a bar
// decoration hangs below the bar (the bar window grows by the largest one; the strip takes no input).
// Blur and unregistered values: {} = the host as it is.
var LOOKS = {
    "popups.frame=rails": { fill: true }, "dialogs.frame=rails": { fill: true },
    "popups.frame=paper": { fill: true, ink: "paperInk" }, "dialogs.frame=paper": { fill: true, ink: "paperInk" },
    "dialogs.frame=hud": { fill: true },
    "popups.frame=system": { fill: true, pad: 6 }, "dialogs.frame=system": { fill: true },
    "popups.frame=comic": { room: 10, label: "none" },        // the tag already names the app
    "popups.frame=slash": { label: "accent" }, "popups.frame=hud": { fill: true, label: "info" },
    "popups.numeral=true": { pad: 44 },
    "decorations.bar=ticks": { overhang: 9 }, "decorations.bar=status-line": { overhang: 24 }, "decorations.spider=true": { overhang: 52 },
    "decorations.texture=stone": { overhang: 30 }
}

// the merged host changes of a surface's fields ({} with Blur); pads add up, the rest: last one wins
function look(partValues, part, fields, looks) {
    const table = looks ?? LOOKS, out = {}
    if (!partValues || typeof partValues !== "object") return out
    for (const f of fields ?? []) {
        const v = partValues[f]
        const values = Array.isArray(v) ? v : v === undefined || v === false || v === null || v === "" ? [] : [v]
        for (const one of values) {
            const key = part + "." + f + "=" + String(one)
            if (!Object.prototype.hasOwnProperty.call(table, key)) continue
            for (const k in table[key])
                out[k] = k === "pad" ? (out.pad ?? 0) + table[key][k] : k === "overhang" ? Math.max(out.overhang ?? 0, table[key][k]) : table[key][k]
        }
    }
    return out
}

// [{ key, value, file }] for a surface's fields, given the resolved part
function entries(partValues, part, fields, impl) {
    const table = impl ?? IMPL, out = []
    if (!partValues || typeof partValues !== "object") return out
    for (const f of fields ?? []) {
        const v = partValues[f]
        const values = Array.isArray(v) ? v : v === undefined || v === false || v === null || v === "" ? [] : [v]
        for (const one of values) {
            const key = part + "." + f + "=" + String(one)
            if (Object.prototype.hasOwnProperty.call(table, key)) out.push({ key: key, value: one, file: table[key] })
        }
    }
    return out
}

// The theme's shadow under a surface (Phase 5 stage 4; effects.shadow / shadowY / shadowBlur / shadowAlpha /
// shadowOn, effects.glow / glowRadius, shape.offsetShadow). surface: "bar" | "panel" | "popup" | "dialog".
//   hard  a solid copy of the outline, offset right / down (Spider: 4 px, panels 5)
//   glow  a blurred halo in Colors.glow all round (ORV, Cyberpunk on popups)
//   soft  a blurred drop shadow, offset down (Ghoul, SAO, AoT, Ninjago, Re:Zero; Bleach on popups only)
// room = the px the surface's window must leave free around the surface for it (0 = nothing drawn: Blur).
function shadowSpec(effects, shape, surface) {
    const fx = effects ?? {}, hard = (shape ?? {}).offsetShadow ?? 0
    const floating = surface === "popup" || surface === "dialog"
    if (hard > 0) {
        const o = hard + (surface === "panel" ? 1 : 0)
        return { kind: "hard", dx: o, dy: o, blur: 0, alpha: 1, room: o }
    }
    if ((fx.shadowOn ?? "all") === "popups" && !floating) return { kind: "", dx: 0, dy: 0, blur: 0, alpha: 0, room: 0 }
    if (fx.glow) {
        const r = fx.glowRadius ?? 8
        return { kind: "glow", dx: 0, dy: 0, blur: r, alpha: 1, room: r * 2 }
    }
    if (fx.shadow) {
        const b = fx.shadowBlur ?? 30, y = fx.shadowY ?? 12
        return { kind: "soft", dx: 0, dy: y, blur: b, alpha: fx.shadowAlpha ?? 1, room: y + b }
    }
    return { kind: "", dx: 0, dy: 0, blur: 0, alpha: 0, room: 0 }
}

// ORV's scenario windows (extras.scenario; orv/v10 notifications, kit notifHtml): what a notification
// card shows instead of its plain layout. Returns { title, rows: [[key, value, role?]], gold, hideText }.
//   Battery "low / critical"   the gold "[Main Scenario: Low battery]" with its conditions (time left from the body)
//   Updates "… updates …"      "[Sub Scenario: <summary>]": clear condition + compensation (the list)
//   Updates "Reboot …"         "[Hidden Scenario: <summary>]": clear condition, the text kept (it says why)
//   anything else             "[A new message has arrived.]" over the sender line and the text (nothing hidden)
function scenarioOf(appName, summary, body) {
    const text = String(body ?? "").replace(/<[^>]*>/g, "")
    if (appName === "Battery" && /^battery (low|critical)/i.test(summary ?? "")) {
        const crit = /critical/i.test(summary ?? "")
        const m = /About\s+(.+?)\s+left/i.exec(text)
        return { title: "[Main Scenario: " + (crit ? "Battery critical" : "Low battery") + "]", gold: true, hideText: true,
                 rows: [["Category", "Main"], ["Difficulty", crit ? "A" : "D"], ["Clear condition", "Connect the charger"],
                        ["Time limit", m ? m[1] : "\u2015", "gold"], ["Compensation", "Your session"], ["Failure", "Shutdown", "danger"]] }
    }
    if (appName === "Updates" && /reboot/i.test(summary ?? ""))
        return { title: "[Hidden Scenario: " + summary + "]", gold: false, hideText: false,
                 rows: [["Clear condition", "Restart the machine"]] }
    if (appName === "Updates" && /\bupdates? available\b|\bnew updates?\b/i.test(summary ?? ""))
        return { title: "[Sub Scenario: " + (summary ?? "") + "]", gold: false, hideText: true,
                 rows: [["Clear condition", "Install the updates"], ["Compensation", text]] }
    return { title: "[A new message has arrived.]", gold: false, hideText: false, rows: [] }
}

