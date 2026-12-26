import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "../calendar"
import "MailIcons.js" as I

// The middle column: folder title, quick filter bar (search + unread / starred /
// attachments), and the messages: as conversations or one by one, under day headers.
// Hovering a row shows archive / delete / read / star. Ctrl+click picks several
// rows (Shift+click: a range, Ctrl+A: all): a bar at the bottom acts on all of them.
ColumnLayout {
    id: root

    property string view: "unified:inbox"
    property string title: ""
    property string selected: ""            // row key (conversation or message id)
    signal opened(var row)                  // { key, msgs, … } or a draft { draft }
    signal draftOpened(var draft)
    signal pickedGone(var keys)             // picked rows moved / deleted (the window closes the open one)
    signal removing(var keys)               // rows start to leave (the window opens the next mail)

    // ── Taking rows away: archive / junk / delete / move / dropping drafts ──
    // Every way of removing rows comes here: the rows play their leave motion (fade,
    // a small slide, the height closes so the rows below move up), then fn runs the
    // MailStore action. Quick removals in a row are merged into one wait; none is lost.
    property var leaving: ({})              // key -> true while its row leaves
    property var leaveFns: []
    // which way a row left: archive / move slide right (accent tint), delete / junk left
    // (red tint); kept per key, so an undo brings it back from the same side
    property var leftSide: ({})             // key -> 1 | -1
    property var leaveDelay: ({})           // key -> ms before its row starts leaving
    readonly property int staggerStep: Math.round(45 * Anim.scale)
    function takeAway(ks, fn, action) {
        const side = action === "archive" || action === "move" || action === "inbox" ? 1 : -1
        const l = Object.assign({}, leaving), sd = Object.assign({}, leftSide)
        for (const k of ks) { l[k] = true; sd[k] = side }
        const keep = Object.keys(sd)
        if (keep.length > 200) for (const k of keep.slice(0, keep.length - 200)) delete sd[k]
        // several rows: one after another, top to bottom (Animation length / Reduce motion apply)
        const order = ks.slice().sort((a, b) => keys.indexOf(a) - keys.indexOf(b))
        const dl = Object.assign({}, leaveDelay)
        order.forEach((k, i) => dl[k] = i * staggerStep)
        leaveDelay = dl
        leaveTimer.interval = Math.max(1, Anim.normal + (order.length - 1) * staggerStep)
        leftSide = sd
        leaving = l
        leaveFns = leaveFns.concat([fn])
        root.removing(ks)
        leaveTimer.restart()
    }
    // the row at i heads its day group and the next row that stays is in that group: the header stays
    function keepsHead(i) {
        const a = rows[i]
        if (!a) return false
        for (let j = i + 1; j < rows.length; j++) if (!leaving[rows[j].key]) return rows[j].group === a.group
        return false
    }
    function finishLeaving() {
        leaveTimer.stop()
        const fns = leaveFns
        leaveFns = []
        for (const f of fns) f()
        leaving = ({})
        leaveDelay = ({})
        if (swipeRow && !swipeSpring.running) { swipeRow = null; swipeX = 0 }
    }
    // ── Row events: one-shot motions for what changed since the last rows ──
    // The rows are a new array on every change (delegates get reused), so nothing
    // can animate "in place"; instead the change is worked out here, per key, in the
    // same view and filter: arrive "back" (it left through takeAway: undo, a failed
    // move) or "new"; dot "out" (read) / "in" (unread); star (just starred).
    property var rowEvents: ({})
    property var lastSeen: null              // { view, filter, map: key -> { u, s } }
    onRowsChanged: {
        const f = list.filterKey()
        const now = {}
        for (const r of rows) now[r.key] = { u: (r.unread ?? 0) > 0, s: !!r.flagged }
        const prev = lastSeen
        lastSeen = { view: view, filter: f, map: now }
        if (!prev || prev.view !== view || prev.filter !== f || Object.keys(prev.map).length === 0) return
        const ev = {}
        let arrivals = 0
        for (const k in now) {
            const p = prev.map[k], n = now[k]
            if (!p) { ev[k] = { arrive: leftSide[k] !== undefined ? "back" : "new", dot: n.u ? "in" : "" }; arrivals++; continue }
            const dot = p.u && !n.u ? "out" : !p.u && n.u ? "in" : ""
            const star = !p.s && n.s
            if (dot || star) ev[k] = { dot: dot, star: star }
        }
        if (arrivals > 10) return                 // a whole load at once: no motion
        if (Object.keys(ev).length === 0) return
        rowEvents = ev
        eventsClear.restart()
    }
    // ── Touchpad swipe on a row: left = delete, right = archive ──
    // Two fingers sideways over a row: its card follows them and the action shows
    // behind it. Only past swipeArm (45 % of the row, at least 140 px) is it armed
    // (the icon pops); lifting the fingers there runs it through removeRows (leave
    // motion, next mail, Undo toast). Lifting before that, going back under it, or
    // scrolling up / down: the card springs back. Only touchpad deltas (pixelDelta)
    // count, a sideways swipe has to start clearly sideways, and the kinetic tail
    // after a swipe is swallowed.
    property Item swipeRow: null
    property real swipeX: 0
    readonly property real swipeArm: Math.max(140, list.width * 0.45)
    readonly property bool swipeArmed: swipeRow !== null && Math.abs(swipeX) >= swipeArm
    // dx, dy: pixels this step; pos: the pointer in the ListView; phase: Qt.ScrollBegin / … / ScrollEnd
    // → false when the step isn't a swipe (it goes on to vertical scrolling)
    function swipeBy(dx, dy, pos, phase) {
        if (swipeSpring.running || swipeCooldown.running) return swipeRow !== null || Math.abs(dx) > Math.abs(dy)
        if (!swipeRow) {
            if (dx === 0 || Math.abs(dx) < Math.abs(dy) * 1.5 || phase === Qt.ScrollMomentum) return false
            const it = list.itemAt(pos.x, pos.y + list.contentY)
            if (!it || !it.r || it.r.draft || it.leaving || !it.r.msgs) return false
            swipeRow = it
            swipeX = 0
        } else if (Math.abs(dy) > Math.abs(dx) * 2 && Math.abs(dy) > 4) { swipeEnd(false); return false }
        if (phase === Qt.ScrollMomentum) { swipeEnd(true); return true }
        swipeX = Math.max(-list.width, Math.min(list.width, swipeX + dx))
        if (phase === Qt.ScrollEnd) swipeEnd(true)
        else swipeIdle.restart()
        return true
    }
    // the fingers are off (or a pause): act when armed, else spring back
    function swipeEnd(lifted) {
        swipeIdle.stop()
        if (!swipeRow) return
        swipeCooldown.restart()
        if (lifted && swipeArmed) {
            const r = swipeRow.r
            removeRows([r.key], r.msgs, swipeX < 0 ? "delete" : "archive", "")
            if (!leaving[r.key]) swipeSpring.restart()       // nothing to move (no archive folder): back
            return
        }
        swipeSpring.restart()
    }
    Timer { id: swipeIdle; interval: 180; onTriggered: root.swipeEnd(true) }
    Timer { id: swipeCooldown; interval: 450 }
    SequentialAnimation {
        id: swipeSpring
        NumberAnimation { target: root; property: "swipeX"; to: 0; duration: Anim.medium; easing.type: Anim.pop }
        ScriptAction { script: root.swipeRow = null }
    }
    Timer { id: eventsClear; interval: Math.max(1, Anim.slow * 2); onTriggered: root.rowEvents = ({}) }
    Timer { id: leaveTimer; interval: Math.max(1, Anim.normal); onTriggered: root.finishLeaving() }
    // archive / junk / delete / move (arg: the folder) these rows' messages, with the leave motion.
    // A move that can't happen (no archive / junk folder, already there) gets no motion:
    // MailStore says why and the rows stay.
    function removeRows(ks, msgs, action, arg, after) {
        const run = () => {
            if (action === "delete") MailStore.remove(msgs)
            else MailStore.moveTo(msgs, action === "move" ? arg : action)
            if (after) after()
        }
        const moves = action === "delete" || msgs.some(m => {
            const dest = action === "move" ? arg : (MailStore.folderOf(m.account, action) || (action === "inbox" ? "INBOX" : ""))
            return dest !== "" && dest !== m.folder
        })
        if (moves) takeAway(ks, run, action)
        else run()
    }
    // the window closes or the folder changes: whatever is still leaving goes now
    Component.onDestruction: { if (leaveFns.length > 0) { try { finishLeaving() } catch (e) {} } }

    property alias query: search.text
    property bool fUnread: false
    property bool fFlagged: false
    property bool fAttachments: false
    property string serverNote: ""
    property bool searching: false
    readonly property bool filtering: query.trim() !== "" || fUnread || fFlagged || fAttachments

    function focusSearch() { search.forceActiveFocus(); search.selectAll() }
    function clearFilter() { search.text = ""; fUnread = false; fFlagged = false; fAttachments = false; serverNote = "" }
    onViewChanged: { if (leaveFns.length > 0) finishLeaving(); clearFilter(); clearPicks(); list.positionViewAtBeginning(); Qt.callLater(enter) }
    // another folder: its first rows come in one after another (like a settings page)
    function enter() {
        listIn.restart()
        for (const c of list.contentItem.children)
            if (c.rowIn && c.index < 10) c.rowIn.restart()
    }

    // minute ticker so "Today" / times stay right
    readonly property double now: { Time.minutes; return Date.now() }

    readonly property bool drafts: view === "local:drafts"
    readonly property var rows: {
        if (drafts) {
            return MailStore.drafts.slice().sort((a, b) => b.saved - a.saved).map((d, i, all) => ({
                key: "draft:" + d.id, draft: d, latest: d.saved,
                group: MailUtil.dayGroup(d.saved, now), head: i === 0 || MailUtil.dayGroup(all[i - 1].saved, now) !== MailUtil.dayGroup(d.saved, now)
            }))
        }
        const f = { unread: fUnread, flagged: fFlagged, attachments: fAttachments, text: query }
        const msgs = MailStore.messagesIn(view).filter(m => MailUtil.matches(m, f))
        const list = MailStore.threaded && !view.startsWith("unified:flagged")
            ? MailUtil.threads(msgs)
            : msgs.map(m => ({ key: m.id, msgs: [m], latest: m.date, last: m, unread: m.seen ? 0 : 1, flagged: !!m.flagged,
                                attachments: m.attachments > 0, subject: m.subject, people: [MailUtil.displayName(m.from)] }))
        let prev = ""
        for (const r of list) {
            r.group = MailUtil.dayGroup(r.latest, now)
            r.head = r.group !== prev
            prev = r.group
        }
        return list
    }
    readonly property var keys: rows.map(r => r.key)

    // keyboard (from the window): the next / previous row, the next unread
    function step(dir) {
        if (rows.length === 0) return
        const i = keys.indexOf(selected)
        const j = i < 0 ? 0 : Math.max(0, Math.min(rows.length - 1, i + dir))
        open(rows[j])
    }
    function nextUnread() {
        const i = keys.indexOf(selected)
        for (let k = 1; k <= rows.length; k++) {
            const r = rows[(i + k + rows.length) % rows.length]
            if (r.unread > 0) { open(r); return }
        }
    }
    // ── several rows picked (row key → true) ──
    property var picked: ({})
    property string anchorKey: ""           // where a Shift+click range starts
    readonly property var pickedRows: rows.filter(r => picked[r.key])
    readonly property var pickedDrafts: pickedRows.filter(r => r.draft).map(r => r.draft.id)
    readonly property var pickedMsgs: pickedRows.filter(r => !r.draft).reduce((a, r) => a.concat(r.msgs.map(m => MailStore.byId[m.id] ?? m)), [])
    readonly property var pickedAccounts: [...new Set(pickedMsgs.map(m => m.account))]
    function clearPicks() { picked = ({}); anchorKey = "" }
    function pickToggle(r) {
        const p = Object.assign({}, picked)
        // the first Ctrl+click also takes the open row along
        if (Object.keys(p).length === 0 && selected && selected !== r.key && keys.includes(selected)) p[selected] = true
        if (p[r.key]) delete p[r.key]
        else p[r.key] = true
        picked = p
        anchorKey = r.key
    }
    function pickRange(r) {
        const a = keys.indexOf(anchorKey || selected), b = keys.indexOf(r.key)
        if (a < 0) return pickToggle(r)
        const p = Object.assign({}, picked)
        for (let i = Math.min(a, b); i <= Math.max(a, b); i++) p[keys[i]] = true
        picked = p
    }
    function pickAll() {
        const p = {}
        for (const r of rows) p[r.key] = true
        picked = p
    }
    // action: read | star | archive | junk | inbox | delete | move (arg: the folder path)
    // unsent drafts (on this computer) can only be deleted
    function batch(action, arg) {
        const l = pickedMsgs
        if (action === "delete" && pickedDrafts.length > 0) {
            const ks = pickedRows.map(r => r.key), ds = pickedDrafts
            clearPicks()
            takeAway(ks, () => {
                MailStore.dropDrafts(ds)
                if (l.length > 0) MailStore.remove(l)
                pickedGone(ks)
            }, "delete")
            return
        }
        if (l.length === 0) return
        if (action === "read") { MailStore.markRead(l, l.some(m => !m.seen)); return }
        if (action === "star") { MailStore.star(l, !l.some(m => m.flagged)); return }
        const ks = pickedRows.map(r => r.key)
        clearPicks()
        removeRows(ks, l, action, arg, () => pickedGone(ks))
    }

    function open(r) {
        if (r.draft) { root.draftOpened(r.draft); return }
        root.opened(r)
        list.positionViewAtIndex(keys.indexOf(r.key), ListView.Contain)
    }

    function serverSearch() {
        const q = query.trim()
        if (!q || !view.includes("|") || drafts) return
        searching = true
        serverNote = ""
        MailStore.search(view, q, res => {
            searching = false
            serverNote = res.ok ? (res.uids.length === 0 ? "Nothing on the server either"
                                  : res.uids.length + " on the server" + (res.messages.length ? ", " + res.messages.length + " more loaded" : ""))
                                : res.error
        })
    }

    spacing: Tokens.space.s10

    // ── Title ──
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s4
        spacing: Tokens.space.s8
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: root.title
                color: Colors.ink
                font.pixelSize: Tokens.font.headline
                font.bold: true
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: {
                    if (root.drafts) return root.rows.length + (root.rows.length === 1 ? " draft" : " drafts") + " · on this computer"
                    const n = root.rows.reduce((s, r) => s + r.msgs.length, 0)
                    const u = root.rows.reduce((s, r) => s + r.unread, 0)
                    return (root.filtering ? n + " found" : n + (n === 1 ? " message" : " messages")) + (u ? "  ·  " + u + " unread" : "")
                }
                color: Colors.fade(0.5)
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
        }
        IconButton {
            visible: !root.drafts && root.rows.some(r => r.unread > 0)
            implicitWidth: 28; implicitHeight: 28; iconSize: 12
            icon: I.check
            tooltip: "Mark all as read"
            onClicked: MailStore.markAllRead(root.view)
        }
    }

    // ── Quick filter ──
    SearchField {
        id: search
        Layout.fillWidth: true
        placeholderText: root.view.includes("|") ? "Search  (Enter: also on the server)" : "Search"
        onAccepted: root.serverSearch()
        onTextChanged: root.serverNote = ""
        Keys.onEscapePressed: { if (text !== "") text = ""; else focus = false }
        Keys.onDownPressed: { root.step(1); focus = false }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.space.s6
        visible: !root.drafts
        FilterChip { icon: I.mail; text: "Unread"; checked: root.fUnread; onToggled: root.fUnread = !root.fUnread }
        FilterChip { icon: I.star; text: "Starred"; checked: root.fFlagged; onToggled: root.fFlagged = !root.fFlagged }
        FilterChip { icon: I.clip; tooltip: "With attachments"; checked: root.fAttachments; onToggled: root.fAttachments = !root.fAttachments }
        Item { Layout.fillWidth: true }
        Text {
            visible: root.searching || root.serverNote !== ""
            Layout.maximumWidth: 160
            text: root.searching ? "Searching the server…" : root.serverNote
            color: Colors.textMuted
            font.pixelSize: Tokens.font.micro
            font.family: Properties.fontFamily
            elide: Text.ElideRight
        }
    }

    // ── Messages ──
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Tokens.radius.xl
        color: Colors.card
        border.width: Properties.panelBorderWidth
        border.color: Properties.cardBorder
        clip: true

        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: Tokens.space.s4
            model: root.rows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SlimScrollBar { stayScrolled: true }   // stays while not at the top
            SmoothWheel { flick: list; step: 140 }
            // sideways two-finger swipes on a row (root.swipeBy); everything else goes on to SmoothWheel
            WheelHandler {
                orientation: Qt.Horizontal
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (event.pixelDelta.x === 0 && event.pixelDelta.y === 0) { event.accepted = false; return }
                    event.accepted = root.swipeBy(event.pixelDelta.x, event.pixelDelta.y, point.position, event.phase)
                }
            }
            reuseItems: true
            cacheBuffer: 1600
            // another folder: the list slides in from the sidebar's side (root.enter)
            transform: Translate { id: listShift }
            NumberAnimation { id: listIn; target: listShift; property: "x"; from: -36; to: 0; duration: Anim.slow; easing.type: Anim.emphasized }          // rows are built ahead, so scrolling doesn't stall on new ones

            // a new rows array (a message deleted / moved / arrived) resets a ListView to the
            // top: the row at the top (key + how far it's scrolled in) is kept and scrolled back
            // to. Not for another folder or filter — those start at the top.
            property var anchorRows: null       // the model the anchor belongs to
            property var anchor: null           // { key, index, offset, view, filter }
            function filterKey() { return [root.query, root.fUnread, root.fFlagged, root.fAttachments].join("|") }
            function noteAnchor() {
                anchorRows = root.rows
                const i = indexAt(10, contentY + 1)
                const it = i >= 0 ? itemAtIndex(i) : null
                anchor = it ? { key: root.rows[i].key, index: i, offset: contentY - it.y, view: root.view, filter: filterKey() } : null
            }
            function restoreAnchor() {
                const a = anchor
                if (a && a.view === root.view && a.filter === filterKey() && count > 0) {
                    let i = root.keys.indexOf(a.key)
                    // the top row itself went away: the one that took its place
                    const offset = i < 0 ? 0 : a.offset
                    if (i < 0) i = Math.min(a.index, count - 1)
                    positionViewAtIndex(i, ListView.Beginning)
                    if (offset > 0) contentY = Math.min(contentY + offset, Math.max(originY, originY + contentHeight - height))
                }
                noteAnchor()
            }
            // no reads of the ListView itself here: setModel moves contentY while the old
            // model is half torn down, and touching `model` / itemAt then crashes Qt
            onContentYChanged: { if (root.rows === anchorRows) noteAnchor(); Qt.callLater(trackHover) }
            onModelChanged: { Qt.callLater(restoreAnchor); Qt.callLater(trackHover) }

            // which row's card is under the pointer: worked out from the pointer's scene
            // position, not from each row's own hover (with reused delegates and wheel
            // scrolling those go stale and point the tint at a row far from the pointer).
            // Also re-run on scroll, so the tint and buttons follow the row that moves under it.
            HoverHandler {
                id: listHover
                onHoveredChanged: list.trackHover()
                onPointChanged: list.trackHover()
            }
            function trackHover() {
                if (!listHover.hovered) { if (hoverGlow.card) glowOff.restart(); return }
                const sp = listHover.point.scenePosition
                const p = contentItem.mapFromItem(null, sp.x, sp.y)
                const it = itemAt(p.x, p.y)
                const c = it ? it.card : null
                // over a day header (not the card): no row
                if (c && p.y >= it.y + c.y) { glowOff.stop(); hoverGlow.card = c }
                else if (hoverGlow.card) glowOff.restart()
            }

            // hover: one plain tint under the rows that slides to the hovered one (a small
            // squash on the way), like the pages of the mail settings. The rows point it
            // at their card; leaving the list fades it out where it is.
            // the open mail: one accent tint under the rows that slides from the old row to
            // the new one (a small squash on the way) and follows its row while the list
            // moves (rows leaving, new mail); nothing open → it fades out where it is
            Rectangle {
                id: selGlow
                parent: list.contentItem
                property Item card: null
                property real holdY: 0
                readonly property real cardY: card ? card.parent.y + card.y : holdY
                onCardYChanged: if (card) holdY = cardY
                property real fromY: 0
                property real t: 1
                function show(c) {
                    if (card === c) return
                    const jump = !card || opacity < 0.05 || Anim.scale <= 0
                    fromY = jump ? c.parent.y + c.y : y
                    card = c
                    if (jump) { slide.stop(); t = 1 } else slide.restart()
                }
                // the old row lets go before or after the new one takes it (binding order):
                // let go only once the change is through, so the new row sees the old
                // position and slides from it
                function drop(c) { if (card === c) Qt.callLater(release) }
                function release() { if (card && !card.parent.sel) dropNow(card) }
                function dropNow(c) { if (card === c) { slide.stop(); t = 1; card = null } }
                NumberAnimation { id: slide; target: selGlow; property: "t"; from: 0; to: 1; duration: Anim.slow; easing.type: Anim.emphasized }
                y: fromY + (cardY - fromY) * t
                z: -1
                x: 2
                width: list.width - 8
                height: 74
                radius: Tokens.radius.lg
                color: Colors.alpha(Colors.accent, 0.16)
                opacity: card ? 1 - card.parent.gone : 0
                scale: slide.running ? 0.98 : 1
                Behavior on opacity { NumberAnimation { duration: Anim.normal } }
                Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            }

            Rectangle {
                id: hoverGlow
                // in the scrolling content (a ListView keeps its own children in place,
                // so without this the tint is off by however far the list is scrolled)
                parent: list.contentItem
                property Item card: null
                readonly property real cardY: card ? card.parent.y + card.y : -1
                // the first hover after it faded: it appears there (no slide from the last one)
                onCardYChanged: if (cardY >= 0) { glowY.enabled = opacity > 0.05; y = cardY; glowY.enabled = true }
                onCardChanged: if (card && opacity > 0.05) travel.restart()
                z: -1
                x: 2
                width: list.width - 8
                height: 74
                radius: Tokens.radius.lg
                color: Colors.fade(0.06)
                opacity: card ? 1 : 0
                scale: travel.running ? 0.98 : 1
                Timer { id: travel; interval: Anim.normal }   // the squash while the highlight travels
                // leaving one row for the next: no fade in between
                Timer { id: glowOff; interval: 60; onTriggered: hoverGlow.card = null }
                Behavior on y { id: glowY; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                Behavior on opacity { NumberAnimation { duration: Anim.normal } }
                Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            }

            delegate: Column {
                id: row
                required property var modelData
                required property int index
                readonly property var r: modelData
                readonly property var m: r.draft ? null : r.last
                readonly property bool sel: root.selected === r.key
                readonly property bool picked: !!root.picked[r.key]
                width: ListView.view.width - 8
                x: 2
                transformOrigin: Item.Top
                // leaving (root.takeAway): the card fades and slides aside while the height
                // closes; its day header stays when the next row keeps that day
                readonly property bool leaving: !!root.leaving[r.key]
                readonly property real keepTop: r.head && root.keepsHead(index) ? 28 : 0
                property real gone: 0
                height: keepTop + (implicitHeight - keepTop) * (1 - gone)
                clip: gone > 0
                onLeavingChanged: {
                    if (leaving) { rowIn.stop(); arriveAnim.stop(); arriveY = 0; opacity = 1; scale = 1; leaveAnim.restart() }
                    else { leaveAnim.stop(); gone = 0 }
                }
                onSelChanged: syncSel()
                function syncSel() { if (sel) selGlow.show(card); else selGlow.drop(card) }
                ListView.onPooled: selGlow.dropNow(card)
                ListView.onReused: { syncSel(); leaveAnim.stop(); arriveAnim.stop(); dotIn.stop(); dotOut.stop(); starPop.stop(); dot.pop = 1; starIcon.scale = 1; gone = leaving ? 1 : 0; playEvent() }
                Component.onCompleted: { syncSel(); playEvent() }
                // root.rowEvents for this row: it comes (back) in
                readonly property var ev: root.rowEvents[r.key] ?? null
                onEvChanged: playEvent()
                property real arriveY: 0
                function playEvent() {
                    if (!ev || leaving) return
                    if (ev.arrive) {
                        arriveY = ev.arrive === "new" ? -14 : 0
                        gone = 1
                        arriveAnim.restart()
                    }
                    if (ev.dot === "in") { dotOut.stop(); dot.pop = 0; dotIn.restart() }
                    else if (ev.dot === "out") { dotIn.stop(); dotOut.restart() }
                    if (ev.star) starPop.restart()
                }
                NumberAnimation { id: starPop; target: starIcon; property: "scale"; from: 0.3; to: 1; duration: Anim.medium; easing.type: Anim.pop }
                NumberAnimation { id: dotIn; target: dot; property: "pop"; from: 0; to: 1; duration: Anim.medium; easing.type: Anim.pop }
                NumberAnimation { id: dotOut; target: dot; property: "pop"; from: 1; to: 0; duration: Anim.normal; easing.type: Anim.exit }
                NumberAnimation { id: arriveAnim; target: row; property: "gone"; from: 1; to: 0; duration: Anim.medium; easing.type: Anim.standard }
                SequentialAnimation {
                    id: leaveAnim
                    PauseAnimation { duration: root.leaveDelay[row.r.key] ?? 0 }
                    NumberAnimation { target: row; property: "gone"; to: 1; duration: Anim.normal; easing.type: Anim.standard }
                }
                property alias rowIn: rowIn
                property alias card: card
                SequentialAnimation {
                    id: rowIn
                    PropertyAction { target: row; property: "opacity"; value: 0 }
                    PauseAnimation { duration: row.index * 35 }
                    ParallelAnimation {
                        NumberAnimation { target: row; property: "opacity"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
                        NumberAnimation { target: row; property: "scale"; from: 0.96; to: 1; duration: Anim.slow; easing.type: Anim.standard }
                    }
                }

                // day header
                Text {
                    visible: row.r.head
                    opacity: row.keepTop > 0 ? 1 : 1 - row.gone
                    width: parent.width
                    height: visible ? 28 : 0
                    leftPadding: Tokens.space.s10
                    verticalAlignment: Text.AlignBottom
                    bottomPadding: 5
                    text: row.r.group
                    color: Colors.textMuted
                    font.pixelSize: Tokens.font.micro
                    font.bold: true
                    font.letterSpacing: 1.1
                    font.capitalization: Font.AllUppercase
                    font.family: Properties.fontFamily
                }

                Rectangle {
                    id: card
                    width: parent.width
                    height: 74
                    opacity: 1 - row.gone
                    readonly property int side: root.leftSide[row.r.key] ?? -1
                    // being swiped (root.swipeX): the card follows the fingers
                    readonly property bool swiped: root.swipeRow === row
                    readonly property real swipe: swiped ? root.swipeX : 0
                    // leaving / back: sideways; new mail: from above
                    transform: Translate { x: card.swipe + (row.arriveY !== 0 ? 0 : 32 * card.side * row.gone); y: row.arriveY * row.gone }
                    // what the swipe does, fixed behind the moving card: delete on the right (swipe left), archive on the left
                    Rectangle {
                        x: -card.swipe
                        width: card.width; height: card.height
                        radius: card.radius
                        z: -2
                        visible: card.swiped && Math.abs(card.swipe) > 1
                        readonly property bool del: card.swipe < 0
                        readonly property real reach: Math.min(1, Math.abs(card.swipe) / root.swipeArm)
                        color: Colors.alpha(del ? Colors.red : Colors.accent, 0.08 + 0.22 * reach)
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.del ? parent.right : undefined
                            anchors.left: parent.del ? undefined : parent.left
                            anchors.margins: Tokens.space.s16
                            spacing: Tokens.space.s8
                            layoutDirection: parent.del ? Qt.RightToLeft : Qt.LeftToRight
                            opacity: 0.4 + 0.6 * parent.reach
                            Text {
                                text: parent.parent.del ? I.trash : I.archive
                                color: parent.parent.del ? Colors.red : Colors.accent
                                font.pixelSize: Tokens.font.subtitle
                                font.family: Properties.fontFamily
                                scale: root.swipeArmed ? 1.25 : 1
                                Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.pop } }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.parent.del ? "Delete" : "Archive"
                                // only once the revealed strip has room for it
                                visible: Math.abs(card.swipe) > implicitWidth + 64
                                color: Colors.ink
                                font.pixelSize: Tokens.font.small
                                font.bold: root.swipeArmed
                                font.family: Properties.fontFamily
                            }
                        }
                    }
                    // under the card's own tint while it moves, so the action behind doesn't show through
                    Rectangle {
                        anchors.fill: parent; radius: parent.radius; z: -1; visible: card.swiped
                        // opaque: the list's own colour is see-through (blur), the action must not show through
                        color: Qt.tint(Qt.rgba(Colors.background.r, Colors.background.g, Colors.background.b, 1), Colors.card)
                    }
                    // leaving: a faint tint of what happens to it (archive: accent, delete: red)
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        z: -1
                        visible: row.gone > 0 && row.arriveY === 0
                        color: card.side > 0 ? Colors.accent : Colors.red
                        opacity: 0.2 * Math.min(1, row.gone * 4)
                    }
                    radius: Tokens.radius.lg
                    // the open mail's tint is selGlow (it slides between rows)
                    color: row.picked ? Colors.alpha(Colors.accent, 0.24) : "transparent"
                    Behavior on color { ColorAnimation { duration: Anim.instant } }

                    // hover of the whole row, the action buttons included: the list's
                    // trackHover points hoverGlow at the card under the pointer
                    readonly property bool actions: hoverGlow.card === card && !row.r.draft

                    // unread dot: pops in (new mail, marked unread), shrinks away when read
                    Rectangle {
                        id: dot
                        property real pop: 1
                        visible: (row.r.unread ?? 0) > 0 || dotOut.running
                        scale: pop
                        x: 5; y: 18
                        width: 7; height: 7; radius: Tokens.radius.sm
                        color: Colors.accent
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.space.s16
                        anchors.rightMargin: Tokens.space.s10
                        spacing: Tokens.space.s10

                        Avatar {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: Tokens.space.s10
                            size: 34
                            person: row.r.draft ? { name: "Draft", email: "" } : row.m.from
                            // picked: a check over the picture
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Colors.accent
                                opacity: row.picked ? 1 : 0
                                scale: row.picked ? 1 : 0.6
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: Anim.fast } }
                                Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.pop } }
                                Text { anchors.centerIn: parent; text: I.check; color: Colors.background; font.pixelSize: Tokens.font.subtitle; font.family: Properties.fontFamily }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Tokens.space.s1
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Tokens.space.s6
                                Text {
                                    Layout.fillWidth: true
                                    text: row.r.draft ? "To: " + ((row.r.draft.to ?? []).map(a => MailUtil.displayName(a)).join(", ") || "—")
                                        : row.r.people.slice(-3).join(", ")
                                    color: Colors.ink
                                    font.pixelSize: Tokens.font.small
                                    font.bold: (row.r.unread ?? 0) > 0
                                    font.family: Properties.fontFamily
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    id: countBadge
                                    visible: (row.r.msgs?.length ?? 1) > 1 && !card.actions
                                    // back after a hover: fades in while the buttons fade out (no overlap of solid text)
                                    onVisibleChanged: if (visible) countIn.restart()
                                    NumberAnimation { id: countIn; target: countBadge; property: "opacity"; from: 0; to: 1; duration: Anim.normal; easing.type: Anim.standard }
                                    implicitWidth: cnt.implicitWidth + 10
                                    implicitHeight: 16
                                    radius: Tokens.radius.md
                                    color: Colors.fade(0.08)
                                    Text { id: cnt; anchors.centerIn: parent; text: row.r.msgs?.length ?? ""; color: Colors.fade(0.6)
                                           font.pixelSize: Tokens.font.micro; font.family: Properties.fontFamily }
                                }
                                // account color in the unified views
                                Rectangle {
                                    visible: !row.r.draft && root.view.startsWith("unified:") && MailStore.accounts.length > 1 && !card.actions
                                    implicitWidth: 6; implicitHeight: 6; radius: height / 2
                                    color: MailStore.accountMap[row.m?.account]?.color ?? "transparent"
                                }
                                Text {
                                    id: dateText
                                    visible: !card.actions
                                    onVisibleChanged: if (visible) dateIn.restart()
                                    NumberAnimation { id: dateIn; target: dateText; property: "opacity"; from: 0; to: 1; duration: Anim.normal; easing.type: Anim.standard }
                                    text: MailUtil.shortDate(row.r.latest, root.now)
                                    color: (row.r.unread ?? 0) > 0 ? Colors.accent : Colors.textMuted
                                    font.pixelSize: Tokens.font.micro
                                    font.family: Properties.fontFamily
                                }
                                // hovered: room for the action buttons (they sit over this line), so
                                // the names end before them instead of running underneath
                                Item {
                                    Layout.preferredWidth: card.actions ? Math.max(0, hoverActions.width + Tokens.space.s6 - Tokens.space.s10) : 0
                                    visible: Layout.preferredWidth > 0.5
                                    implicitHeight: 1
                                    Behavior on Layout.preferredWidth { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Text {
                                    visible: !!row.m?.answered || !!row.m?.forwarded
                                    text: row.m?.forwarded ? I.forward : I.reply
                                    color: Colors.fade(0.4)
                                    font.pixelSize: Tokens.font.caption
                                    font.family: Properties.fontFamily
                                }
                                Text {
                                    Layout.fillWidth: true
                                    // one line: older cached subjects can still hold a folded header's line break
                                    text: String((row.r.draft ? row.r.draft.subject : row.r.subject) || "(no subject)").replace(/\s*[\r\n]+\s*/g, " ")
                                    color: Colors.fade((row.r.unread ?? 0) > 0 ? 0.9 : 0.72)
                                    font.pixelSize: Tokens.font.small
                                    font.bold: (row.r.unread ?? 0) > 0
                                    font.family: Properties.fontFamily
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: !!row.r.attachments
                                    text: I.clip
                                    color: Colors.fade(0.45)
                                    font.pixelSize: Tokens.font.caption
                                    font.family: Properties.fontFamily
                                }
                                Text {
                                    id: starIcon
                                    visible: !!row.r.flagged
                                    text: I.star
                                    color: Colors.yellow
                                    font.pixelSize: Tokens.font.caption
                                    font.family: Properties.fontFamily
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.r.draft ? (row.r.draft.text || "").replace(/\s+/g, " ").slice(0, 160) : (row.m.preview || "")
                                // no preview: the line goes, sender and subject sit in the middle of the row
                                visible: text.trim() !== ""
                                color: Colors.textMuted
                                font.pixelSize: Tokens.font.caption
                                font.family: Properties.fontFamily
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        // Ctrl: pick / unpick, Shift: pick a range, else open (and drop the picks)
                        onClicked: m => {
                            if (m.modifiers & Qt.ShiftModifier) root.pickRange(row.r)
                            else if (m.modifiers & Qt.ControlModifier) root.pickToggle(row.r)
                            else { root.clearPicks(); root.open(row.r) }
                        }
                    }

                    // hover actions
                    Row {
                        id: hoverActions
                        opacity: card.actions ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.space.s6
                        anchors.top: parent.top
                        anchors.topMargin: Tokens.space.s4
                        spacing: 0
                        IconButton {
                            implicitWidth: 24; implicitHeight: 24; iconSize: 12
                            icon: (row.r.unread ?? 0) > 0 ? I.mailOpen : I.mail
                            tooltip: (row.r.unread ?? 0) > 0 ? "Mark as read  (M)" : "Mark as unread  (M)"
                            onClicked: MailStore.markRead(row.r.msgs, (row.r.unread ?? 0) > 0)
                        }
                        IconButton {
                            implicitWidth: 24; implicitHeight: 24; iconSize: 12
                            icon: row.r.flagged ? I.star : I.starOutline
                            tooltip: row.r.flagged ? "Remove star  (S)" : "Star  (S)"
                            onClicked: MailStore.star(row.r.flagged ? row.r.msgs : [row.r.last], !row.r.flagged)
                        }
                        IconButton {
                            implicitWidth: 24; implicitHeight: 24; iconSize: 12
                            icon: I.archive
                            tooltip: "Archive  (A)"
                            onClicked: root.removeRows([row.r.key], row.r.msgs, "archive", "")
                        }
                        IconButton {
                            implicitWidth: 24; implicitHeight: 24; iconSize: 12
                            icon: I.trash
                            tooltip: "Delete  (Del)"
                            onClicked: root.removeRows([row.r.key], row.r.msgs, "delete", "")
                        }
                    }
                }
            }
        }

        // ── the picked rows: what to do with all of them ──
        Rectangle {
            id: pickBar
            readonly property int n: root.pickedRows.length
            readonly property bool shown: n > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: shown ? 10 : -height
            Behavior on anchors.bottomMargin { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Anim.normal } }
            z: 5
            width: Math.min(parent.width - 16, pickRow.implicitWidth + 16)
            height: 40
            radius: height / 2
            color: Colors.surfacePopover
            border.width: Properties.panelBorderWidth
            border.color: Colors.accent
            // the bar takes clicks / hover / the wheel (the rows under it don't react)
            MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: w => w.accepted = true }
            readonly property bool mails: root.pickedMsgs.length > 0      // only drafts: just Delete
            readonly property bool anyUnread: root.pickedMsgs.some(m => !m.seen)
            readonly property bool anyFlagged: root.pickedMsgs.some(m => m.flagged)
            RowLayout {
                id: pickRow
                anchors.centerIn: parent
                spacing: 0
                Text {
                    Layout.leftMargin: Tokens.space.s6
                    Layout.rightMargin: Tokens.space.s4
                    text: pickBar.n + (root.width > 340 ? " selected" : "")
                    color: Colors.ink
                    font.pixelSize: Tokens.font.small
                    font.bold: true
                    font.family: Properties.fontFamily
                }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; visible: pickBar.mails; icon: pickBar.anyUnread ? I.mailOpen : I.mail
                             tooltip: pickBar.anyUnread ? "Mark as read  (M)" : "Mark as unread  (M)"; onClicked: root.batch("read") }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; visible: pickBar.mails; icon: pickBar.anyFlagged ? I.starOutline : I.star
                             tooltip: pickBar.anyFlagged ? "Remove star  (S)" : "Star  (S)"; onClicked: root.batch("star") }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; visible: pickBar.mails; icon: I.archive; tooltip: "Archive  (A)"; onClicked: root.batch("archive") }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; visible: pickBar.mails; icon: I.junk; tooltip: "Junk  (J)"; onClicked: root.batch("junk") }
                IconButton {
                    id: pickMove
                    visible: pickBar.mails
                    implicitWidth: 28; implicitHeight: 28; iconSize: 12
                    icon: I.folder
                    // a folder of one account: only when all picked mails are in the same one
                    interactive: root.pickedAccounts.length === 1
                    tooltip: interactive ? "Move to…" : "Move to…  (only mails of one account)"
                    onClicked: pickMenu.open()
                    Popup {
                        id: pickMenu
                        // the app window's zoom (Ctrl +/−): popups are drawn above it, not inside
                        scale: AppZoom.at(parent)
                        enter: PopIn { rest: AppZoom.at(pickMenu.parent) }
                        transformOrigin: Popup.TopLeft
                        // the folder picked: moved once the menu is closed (closing changes the
                        // picks' rows, which rebuilds this list: no work in a row being destroyed)
                        property string chosen: ""
                        onClosed: if (chosen) { const p = chosen; chosen = ""; root.batch("move", p) }
                        y: -height - 6
                        padding: Tokens.space.s6
                        closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
                        background: PopoverBackground {}
                        contentItem: Column {
                            spacing: Tokens.space.s1
                            Repeater {
                                // not the folder they're all in already
                                model: (MailStore.accountMap[root.pickedAccounts[0]]?.folders ?? [])
                                       .filter(f => !root.pickedMsgs.every(m => m.folder === f.path))
                                Rectangle {
                                    required property var modelData
                                    width: Math.max(200, pfRow.implicitWidth + 20)
                                    height: 28
                                    radius: Tokens.radius.md
                                    color: pfMouse.containsMouse ? Colors.fade(0.08) : "transparent"
                                    Row {
                                        id: pfRow
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: 10
                                        spacing: Tokens.space.s8
                                        Text { text: I.role(modelData.role); color: Icons.tint(text, Colors.fade(0.55)); font.pixelSize: Tokens.font.body; font.family: Properties.fontFamily }
                                        Text { text: modelData.role === "inbox" ? "Inbox" : modelData.path; color: Colors.fade(0.85)
                                               font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
                                    }
                                    MouseArea {
                                        id: pfMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { pickMenu.chosen = modelData.path; pickMenu.close() }
                                    }
                                }
                            }
                        }
                    }
                }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; icon: I.trash; tooltip: "Delete  (Del)"; onClicked: root.batch("delete") }
                Rectangle { implicitWidth: 1; implicitHeight: 18; color: Colors.fade(0.12); Layout.leftMargin: 3; Layout.rightMargin: 3 }
                IconButton { implicitWidth: 28; implicitHeight: 28; iconSize: 12; icon: I.close; tooltip: "Clear the selection  (Esc)"; onClicked: root.clearPicks() }
            }
        }

        // empty states
        EmptyState {
            anchors.centerIn: parent
            width: parent.width - 60
            visible: root.rows.length === 0
            loading: !root.filtering && MailStore.accounts.length > 0 && MailStore.syncing
            icon: root.filtering ? I.search : I.inbox
            text: root.filtering ? "Nothing matches" + (root.view.includes("|") && root.query ? " — press Enter to search the server" : "")
                : MailStore.accounts.length === 0 ? "No accounts yet" : MailStore.syncing ? "Checking for mail…" : "Nothing here"
        }
    }
}
