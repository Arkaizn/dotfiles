pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.services.lib

// ── Notification store ──
// Single source of truth for both the popups (NotifPopup.qml) and the
// notification center (NotificationsSection.qml).
//
// Both views use ListModels (not JS arrays) so adding/removing one entry
// only creates/destroys that one delegate — reassigning a JS array would
// rebuild every delegate and kill any running animation.
//
// Removal is always two-step so the views can animate it:
//   1. the entry's `closing` role is set to true → delegate plays its exit animation
//   2. after `exitDuration` the entry is actually removed from the model
Singleton {
    id: root

    // ── Tunables ──────────────────────────────────────────────
    // Settings → Notifications (Settings.notifications)
    readonly property var cfg: Settings.notifications
    readonly property int popupTimeout: (cfg.timeout ?? 5) * 1000   // used when the app doesn't specify one
    readonly property int maxPopups: cfg.maxPopups ?? 5             // oldest popup gets hidden beyond this
    readonly property string position: cfg.position ?? "top-right"
    readonly property int exitDuration: Anim.ms(Anim.squash > 0 ? 640 : 420)   // (with the squash the popup gathers itself first: 150 + 230 + the slot)    // must cover the delegates' exit animations (scaled like them)
    readonly property int clearStagger: 45     // delay between groups on "clear all"

    // ── Models ────────────────────────────────────────────────
    // popupModel:  { uid, appName, appIcon, glyph, image, summary, body, urgency, timeout, closing }
    // groupModel:  { appName, appIcon, glyph, time, expanded, closing, items: ListModel }
    //   glyph: a Nerd Font icon for the shell's own senders, shown when there's no icon
    //   items:     { uid, summary, body, image, time, closing }
    readonly property alias popupModel: popupModel
    readonly property alias groupModel: groupModel
    readonly property int count: _count

    // Ticks every 30s so relative timestamps ("5m ago") stay fresh.
    property double now: Date.now()

    // ── Do not disturb ────────────────────────────────────────
    // On by hand (dnd) or by the schedule (from → to, may cross midnight).
    // While on: no popups (critical ones still pop up if allowCritical);
    // everything still lands in the notification center.
    readonly property bool dndManual: cfg.dnd ?? false
    readonly property bool dndScheduled: {
        if (!(cfg.scheduleOn ?? false)) return false
        const from = minutesOf(cfg.scheduleFrom ?? "22:00"), to = minutesOf(cfg.scheduleTo ?? "07:00")
        if (from < 0 || to < 0 || from === to) return false
        const d = new Date(now), cur = d.getHours() * 60 + d.getMinutes()
        return from < to ? cur >= from && cur < to : cur >= from || cur < to
    }
    readonly property bool dnd: dndManual || dndScheduled
    property int missed: 0                 // popups held back since DND went on
    onDndChanged: if (!dnd) missed = 0
    function setDnd(on) { Settings.set("notifications", "dnd", on) }

    // "HH:MM" → minutes after midnight, -1 if invalid
    function minutesOf(t) {
        const m = /^(\d{1,2}):(\d{2})$/.exec(String(t ?? "").trim())
        if (!m || Number(m[1]) > 23 || Number(m[2]) > 59) return -1
        return Number(m[1]) * 60 + Number(m[2])
    }

    // Per-app rules: [{ app, action: "normal" | "silent" | "hide" }]. app is the
    // app name, case-insensitive, "*" = any text. silent = center only (no
    // popup), hide = dropped. First matching rule wins. The logic: lib/NotifRules.js.
    function ruleFor(appName) { return NotifRules.ruleFor(cfg.rules, appName) }

    // Quick mute from a notification, the center or IPC: an exact-name rule. Muted =
    // silent (no popups, still in the center); "hide" is picked on the settings page.
    // Mute is put where it wins; unmute drops the exact-name rules and, if a wildcard
    // still mutes the app, adds an exact "normal" rule in front of it (this app only).
    // A name with "*" is a rule as written: unmute removes just that rule.
    function isMuted(appName) { return ruleFor(appName) !== "normal" }
    function _setRules(r) {
        if (JSON.stringify(r) !== JSON.stringify(Array.isArray(cfg.rules) ? cfg.rules : [])) Settings.set("notifications", "rules", r)
    }
    function muteApp(appName) { _setRules(NotifRules.mute(cfg.rules, appName)) }
    function unmuteApp(appName) { _setRules(NotifRules.unmute(cfg.rules, appName)) }
    // the muting rules (silent / hide) for the center's muted list: [{ app, action }]
    readonly property var mutedRules: NotifRules.muted(cfg.rules)
    // the center's muted list is open (closes with the control center, collapseAll)
    property bool mutedOpen: false
    onMutedRulesChanged: if (mutedRules.length === 0) mutedOpen = false

    // from a popup: mute and take this popup away (it stays in the center); the
    // popups show "<app> muted · Undo" for a few seconds (NotifMuteToast)
    property var muteNote: null            // { app, at, before, after } while that note shows
    function mutePopup(uid, appName) {
        const before = JSON.parse(JSON.stringify(Array.isArray(cfg.rules) ? cfg.rules : []))
        muteApp(appName)
        hidePopup(uid)
        if (!isMuted(appName)) return
        const after = JSON.parse(JSON.stringify(Array.isArray(cfg.rules) ? cfg.rules : []))
        // a second popup of an app muted a moment ago: keep that note's rules, so
        // Undo still goes back to before the first mute
        if (JSON.stringify(before) === JSON.stringify(after) && muteNote && muteNote.app === String(appName) && muteNote.before) {
            muteNote = Object.assign({}, muteNote, { at: Date.now() })
            return
        }
        muteNote = { app: String(appName), at: Date.now(), before, after }
    }
    // Undo on the pill: the rules from before the mute, exactly (or, if they were
    // changed elsewhere meanwhile, only the mute taken out)
    function undoMute(note) {
        if (!note || !note.app) return
        if (!note.before || !note.after) { unmuteApp(note.app); return }
        _setRules(NotifRules.undo(cfg.rules, note.before, note.after, note.app))
    }

    // ── Secrets in a notification (a login code from Mail) ──
    // The sender puts the secret in the hint "x-quickshell-secret". The lock screen
    // shows such a notification with the secret masked (whatever private mode says),
    // and its actions (Copy code) do nothing while the screen is locked.
    // Locked = the lockscreen says so, or can't be asked (fails closed, like Looks.locked).
    function screenLocked() {
        const l = Panels._panels.lockscreen
        return !l || typeof l.locked !== "function" || l.locked() !== false
    }
    function secretOf(notif) { return String(notif?.hints?.["x-quickshell-secret"] ?? "") }
    // text with every copy of the secret (also with spaces / dashes in between) as "••••••"
    function hideSecret(text, secret) {
        const t = String(text ?? "")
        const chars = String(secret ?? "").replace(/[\s-]/g, "").split("")
        if (chars.length === 0) return t
        const pat = chars.map(c => c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("[\\s-]?")
        return t.replace(new RegExp(pat, "gi"), "••••••")
    }

    // app names seen this session, for the settings page's rule picker
    property var seenApps: []

    // uid -> live Notification object (for actions / dismiss).
    property var _notifs: ({})
    property int _count: 0
    property int _nextUid: 1

    ListModel { id: popupModel }
    ListModel { id: groupModel }

    Timer {
        interval: 30000; running: true; repeat: true
        onTriggered: root.now = Date.now()
    }

    NotificationServer {
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        // Keep notifications across config reloads. Re-emitted ones have
        // lastGeneration set — they go back into the center, but don't pop up again.
        keepOnReload: true

        onNotification: notif => {
            notif.tracked = true // must happen synchronously or the notification is discarded
            // Re-emitted notifications arrive *while the reloaded config is still
            // being constructed*. Creating the center's delegates (with icon Images)
            // at that point segfaults Qt in QQuickImageBase::loadPixmap, so wait
            // until construction has finished.
            if (notif.lastGeneration) Qt.callLater(() => root._add(notif))
            else root._add(notif)
        }
    }

    // Bind these to keys, e.g. in niri:
    //   Mod+N { spawn "qs" "ipc" "call" "notifs" "dismissLatest"; }
    // or Hyprland:
    //   hl.bind("SUPER + N", hl.dsp.exec_cmd("qs ipc call notifs dismissLatest"))
    IpcHandler {
        target: "notifs"
        function dismissLatest(): void {
            if (popupModel.count > 0) {
                for (let i = 0; i < popupModel.count; i++)
                    if (!popupModel.get(i).closing) { root.dismiss(popupModel.get(i).uid); return }
            }
        }
        function clearAll(): void { root.clearAll() }
        function count(): int { return root.count }
        function dnd(): string { return root.dnd ? "on" + (root.dndScheduled && !root.dndManual ? " (schedule)" : "") : "off" }
        // all notifications of one app, e.g. qs ipc call notifs dismissApp Updates
        function dismissApp(name: string): int {
            const i = root._groupIndex(name)
            if (i < 0) return 0
            const n = root.groupModel.get(i).items.count
            root.dismissGroup(name)
            return n
        }
        function toggleDnd(): string { root.setDnd(!root.dndManual); return root.dndManual ? "on" : "off" }
        // per-app mute, like the bell on a popup / group, e.g. qs ipc call notifs mute Discord
        function mute(app: string): string {
            const bad = NotifRules.validName(app)
            if (bad !== "") return bad
            if (app.trim() === "Unknown") return "can't mute Unknown"
            root.muteApp(app)
            return root.isMuted(app) ? "muted" : "not muted"
        }
        // an app name, or a rule as written ("*discord*") to remove just that rule
        function unmute(app: string): string {
            const bad = NotifRules.validName(app)
            if (bad !== "") return bad
            root.unmuteApp(app)
            return app.includes("*") || !root.isMuted(app) ? "unmuted" : "still muted"
        }
        // the muting rules, one per line: app<TAB>silent|hide
        function muted(): string { return root.mutedRules.map(r => r.app + "\t" + r.action).join("\n") }
    }

    // ── Public API ────────────────────────────────────────────

    // Popup timed out: hide the popup, keep it in the center.
    function hidePopup(uid) {
        const i = _indexOf(popupModel, uid)
        if (i < 0 || popupModel.get(i).closing) return
        popupModel.setProperty(i, "closing", true)
        _later(() => { const j = _indexOf(popupModel, uid); if (j >= 0) popupModel.remove(j) })
    }

    // User closed it (✕, drag, click): remove it everywhere and tell the app.
    function dismiss(uid) {
        hidePopup(uid)
        _removeFromCenter(uid)
        const n = _notifs[uid]
        delete _notifs[uid]
        if (n) n.dismiss()
    }

    // Click on a notification: run its default action (if any), then dismiss.
    function activate(uid) {
        const n = _notifs[uid]
        const def = n?.actions.find(a => a.identifier === "default")
        if (def) def.invoke()
        dismiss(uid)
    }

    function invokeAction(uid, identifier) {
        const n = _notifs[uid]
        if (secretOf(n) !== "" && screenLocked()) return      // no Copy code from a locked screen
        const a = n?.actions.find(a => a.identifier === identifier)
        if (a) a.invoke()
        dismiss(uid)
    }

    // Non-default actions as plain {identifier, text} so delegates can render them.
    function actionsFor(uid) {
        const n = _notifs[uid]
        if (!n) return []
        return n.actions
            .filter(a => a.identifier !== "default" && a.text !== "")
            .map(a => ({ identifier: a.identifier, text: a.text }))
    }

    function hasDefaultAction(uid) {
        return !!_notifs[uid]?.actions.some(a => a.identifier === "default")
    }

    function toggleGroup(appName) {
        const i = _groupIndex(appName)
        if (i >= 0) groupModel.setProperty(i, "expanded", !groupModel.get(i).expanded)
    }

    function collapseAll() {
        mutedOpen = false
        for (let i = 0; i < groupModel.count; i++)
            if (groupModel.get(i).expanded) groupModel.setProperty(i, "expanded", false)
    }

    function dismissGroup(appName) {
        const i = _groupIndex(appName)
        if (i < 0) return
        const items = groupModel.get(i).items
        const uids = []
        for (let k = 0; k < items.count; k++) uids.push(items.get(k).uid)
        _closeGroup(appName)
        uids.forEach(uid => { hidePopup(uid); _forget(uid) })
    }

    // Staggered: each group slides out a little after the one above it.
    function clearAll() {
        const names = []
        for (let i = 0; i < groupModel.count; i++)
            if (!groupModel.get(i).closing) names.push(groupModel.get(i).appName)
        names.forEach((name, i) => _later(() => root.dismissGroup(name), i * clearStagger))
    }

    function relativeTime(t) {
        const s = Math.max(0, Math.floor((now - t) / 1000))
        if (s < 60) return "now"
        if (s < 3600) return Math.floor(s / 60) + "m"
        if (s < 86400) return Math.floor(s / 3600) + "h"
        return Math.floor(s / 86400) + "d"
    }

    // appIcon can be an icon name, an absolute path or a file:// URL.
    // Falls back to the icon of the app's .desktop entry.
    function iconSource(appIcon, desktopEntry) {
        let icon = appIcon || ""
        if (!icon && desktopEntry) icon = DesktopEntries.byId(desktopEntry)?.icon ?? ""
        if (!icon) return ""
        if (icon.startsWith("/")) return "file://" + icon
        if (icon.includes("://")) return icon
        return Quickshell.iconPath(icon, true)
    }

    // the notification's image: an icon name that comes as image://icon/<name> (notify-send -i)
    // only when the icon theme has it — else Qt draws its missing-icon checkerboard
    function imageSource(img) {
        const s = String(img || "")
        if (!s.startsWith("image://icon/")) return s
        return Quickshell.iconPath(decodeURIComponent(s.slice(13).split("?")[0]), true)
    }
    // the shell's own senders (notify-send -a …): their icon when the theme has none
    function glyphFor(appName) {
        return ({ "Updates": Icons.get("updates"), "Health check": "󰓙", "Mail": "󰇮", "Calendar": "󰃭",
                  "Battery": Icons.get("bat20"), "Screenshot": Icons.get("screenshot"), "Recording": Icons.get("recording"),
                  "Connections": "󰢹", "Theme": "󰏘", "Launcher": Icons.get("modeApps"), "VNC server": "󰢹",
                  "Notification test": Icons.get("notifications") })[appName] ?? ""
    }

    // ── Internals ─────────────────────────────────────────────

    // a new notification that pops up (not hidden, silent or held back by do
    // not disturb): the desktop pets look up (services/Pets.qml)
    signal arrived()

    function _add(notif) {
        notif.tracked = true
        const name = notif.appName || "Unknown"
        if (!seenApps.includes(name)) seenApps = seenApps.concat([name]).slice(-30)
        const rule = ruleFor(name)
        if (rule === "hide") { notif.dismiss(); return }
        const uid = _nextUid++
        _notifs[uid] = notif

        const appName = notif.appName || "Unknown"
        const appIcon = iconSource(notif.appIcon, notif.desktopEntry)
        const image = imageSource(notif.image)
        const glyph = glyphFor(appName)
        const time = Date.now()

        // App closed/replaced the notification on its own → drop it everywhere.
        notif.closed.connect(() => {
            if (!(uid in root._notifs)) return // we dismissed it ourselves
            delete root._notifs[uid]
            root.hidePopup(uid)
            root._removeFromCenter(uid)
        })

        // ── center ──
        const item = { uid, summary: notif.summary || "", body: notif.body || "", image, time, closing: false, secret: secretOf(notif) }
        let gi = _groupIndex(appName)
        if (gi < 0) {
            groupModel.insert(0, { appName, appIcon, glyph, time, expanded: false, closing: false, items: [item] })
        } else {
            const g = groupModel.get(gi)
            g.items.insert(0, item)
            groupModel.setProperty(gi, "time", time)
            if (appIcon) groupModel.setProperty(gi, "appIcon", appIcon)
            if (gi > 0) groupModel.move(gi, 0, 1)
        }
        _count++
        _trim()

        // ── popup ──
        if (notif.lastGeneration) return
        if (rule === "silent") return
        if (dnd && !(notif.urgency === NotificationUrgency.Critical && (cfg.allowCritical ?? true))) { missed++; return }
        root.arrived()
        popupModel.insert(0, {
            uid, appName, appIcon, glyph, image,
            summary: notif.summary || "",
            body: notif.body || "",
            urgency: notif.urgency,
            timeout: notif.expireTimeout > 0 ? notif.expireTimeout : popupTimeout,
            closing: false
        })
        // Too many on screen → retire the oldest visible one.
        let visible = 0
        for (let i = 0; i < popupModel.count; i++) {
            if (popupModel.get(i).closing) continue
            if (++visible > maxPopups) hidePopup(popupModel.get(i).uid)
        }
    }

    // The center keeps at most `maxPerApp` per app and `maxTotal` overall (each
    // can hold an image); the oldest go, like dismissing them by hand. A chatty
    // app used to grow the history (and memory) without end over days.
    readonly property int maxPerApp: 50
    readonly property int maxTotal: 200
    function _trim() {
        const drop = []
        let total = 0
        const live = (items, i) => !items.get(i).closing       // already on its way out
        for (let gi = 0; gi < groupModel.count; gi++) {
            const items = groupModel.get(gi).items
            for (let i = 0; i < items.count; i++) if (live(items, i)) total++
        }
        // per app (newest first in each group: the tail is the oldest)
        for (let gi = 0; gi < groupModel.count; gi++) {
            const items = groupModel.get(gi).items
            let kept = 0
            for (let i = 0; i < items.count; i++) {
                if (!live(items, i)) continue
                if (++kept > maxPerApp) { drop.push(items.get(i).uid); total-- }
            }
        }
        // overall: the oldest group's oldest first (groups are newest first)
        for (let gi = groupModel.count - 1; gi >= 0 && total > maxTotal; gi--) {
            const items = groupModel.get(gi).items
            for (let i = items.count - 1; i >= 0 && total > maxTotal; i--) {
                const u = items.get(i).uid
                if (live(items, i) && !drop.includes(u)) { drop.push(u); total-- }
            }
        }
        for (const u of drop) dismiss(u)
    }

    function _removeFromCenter(uid) {
        for (let gi = 0; gi < groupModel.count; gi++) {
            const g = groupModel.get(gi)
            const ii = _indexOf(g.items, uid)
            if (ii < 0) continue
            if (g.items.get(ii).closing || g.closing) return

            // Count what's left once this one is gone; last one → close the whole group.
            let alive = 0
            for (let k = 0; k < g.items.count; k++) if (!g.items.get(k).closing) alive++
            if (alive <= 1) {
                _closeGroup(g.appName)
                return
            }
            g.items.setProperty(ii, "closing", true)
            _count--
            const appName = g.appName
            _later(() => {
                const gj = root._groupIndex(appName)
                if (gj < 0) return
                const items = groupModel.get(gj).items
                const ij = root._indexOf(items, uid)
                if (ij >= 0) items.remove(ij)
            })
            return
        }
    }

    function _closeGroup(appName) {
        const gi = _groupIndex(appName)
        if (gi < 0 || groupModel.get(gi).closing) return
        const items = groupModel.get(gi).items
        for (let k = 0; k < items.count; k++) if (!items.get(k).closing) _count--
        groupModel.setProperty(gi, "closing", true)
        _later(() => {
            // Look it up again — indices may have shifted in the meantime.
            for (let i = 0; i < groupModel.count; i++) {
                const g = groupModel.get(i)
                if (g.appName === appName && g.closing) { groupModel.remove(i); return }
            }
        })
    }

    // Dismiss the Notification object without touching the models.
    function _forget(uid) {
        const n = _notifs[uid]
        delete _notifs[uid]
        if (n) n.dismiss()
    }

    function _indexOf(model, uid) {
        for (let i = 0; i < model.count; i++) if (model.get(i).uid === uid) return i
        return -1
    }

    // Closing groups don't count — a new notification from that app starts a fresh group.
    function _groupIndex(appName) {
        for (let i = 0; i < groupModel.count; i++) {
            const g = groupModel.get(i)
            if (g.appName === appName && !g.closing) return i
        }
        return -1
    }

    function _later(fn, delay) { Jobs.later(delay ?? exitDuration, fn) }
}
