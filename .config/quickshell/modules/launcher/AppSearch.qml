import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import "../settings"

// App search + "recommended apps" grid.
//
// Sibling of ClipboardHistory.qml — both expose the same contract so
// Launcher.qml can drive whichever one is active identically:
//   property string query        - search text fed in from outside
//   property int maxHeight       - cap on the results list height
//   signal closeRequested()      - "an item was activated, close the panel"
//   function moveDown()/moveUp() - keyboard nav
//   function activateCurrent()   - Enter key
ColumnLayout {
    id: root

    property string query: ""
    property int maxHeight: 360
    property int allAppsHeight: maxHeight   // the All apps page may be taller (more room for the A–Z strip)
    readonly property bool isSearching: query.trim().length > 0
    // "All apps" page instead of the recommended grid (button in the header)
    property bool showAll: false

    signal closeRequested()

    spacing: Tokens.space.s8

    // Full alphabetical app list
    property var allApps: [...DesktopEntries.applications.values]
        .filter(e => e.name)
        .sort((a, b) => a.name.localeCompare(b.name))

    // Re-sync the results model whenever the underlying app list itself
    // changes (e.g. desktop entries load in after startup)
    onAllAppsChanged: updateFilteredModel()
    onQueryChanged: updateFilteredModel()

    // ── Usage tracking (frecency) ──
    //
    // Persists { [appId]: { count, lastUsed } } to disk via Quickshell's
    // stateDir so the "recommended" row survives restarts. Score blends
    // frequency and recency the way Firefox's address bar does: raw launch
    // count decayed by an exponential half-life on age, so an app you
    // opened 30 times last month doesn't permanently outrank whatever
    // you've actually been using this week.
    readonly property real frecencyHalfLifeMs: 7 * 24 * 60 * 60 * 1000 // 7 days

    FileView {
        id: usageFile
        path: Quickshell.stateDir + "/launcher_app_usage.json"
        watchChanges: true
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: usageAdapter
            // key -> { count: int, lastUsed: epoch millis }
            property var usage: ({})
        }
    }

    // Bumps an app's usage stats. Reassigns the whole object (rather than
    // mutating in place) since JsonAdapter only notices property-level
    // changes, not mutations nested inside a `var`.
    function recordLaunch(entry) {
        const key = root.entryKey(entry)
        const prev = usageAdapter.usage[key] || { count: 0, lastUsed: 0 }
        const next = Object.assign({}, usageAdapter.usage)
        next[key] = { count: prev.count + 1, lastUsed: Date.now() }
        usageAdapter.usage = next
    }

    // Frecency-ranked recommendations, topped up with alphabetical apps
    // when there isn't enough usage history yet (fresh install, etc).
    function computeRecommended() {
        const usage = usageAdapter.usage
        const now = Date.now()

        const scored = root.allApps
            .map(e => {
                const u = usage[root.entryKey(e)]
                if (!u) return null
                const ageMs = now - u.lastUsed
                const score = u.count * Math.pow(0.5, ageMs / root.frecencyHalfLifeMs)
                return { entry: e, score: score }
            })
            .filter(r => r !== null)
            .sort((a, b) => b.score - a.score)
            .map(r => r.entry)

        if (scored.length >= 8) return scored.slice(0, 8)

        const usedKeys = new Set(scored.map(root.entryKey))
        const padding = root.allApps.filter(e => !usedKeys.has(root.entryKey(e)))
        return scored.concat(padding.slice(0, 8 - scored.length))
    }

    property var recommendedApps: computeRecommended()

    // Escapes regex special characters so the query can be used safely inside a RegExp
    function escapeRegex(s) {
        return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    }

    // Ranks how well an app matches the query. Higher is better; -1 means "no match".
    // Name matches are weighted far above comment/keyword matches, so e.g. searching
    // "steam" surfaces the Steam app itself before games that merely have "Steam" in
    // their auto-generated Keywords= line.
    function scoreEntry(e, q) {
        const name = (e.name || "").toLowerCase()
        const comment = (e.comment || "").toLowerCase()
        const keywords = (e.keywords || []).join(" ").toLowerCase()
        const wordBoundary = new RegExp("\\b" + root.escapeRegex(q))

        if (name === q) return 100
        if (name.startsWith(q)) return 90
        if (wordBoundary.test(name)) return 80
        if (name.includes(q)) return 70
        if (comment.startsWith(q)) return 50
        if (wordBoundary.test(comment)) return 40
        if (comment.includes(q)) return 30
        if (keywords.includes(q)) return 20
        return -1
    }

    // Stable identity for a desktop entry, used to match old vs new items when
    // syncing the ListModel below. Falls back to name if there's no id.
    function entryKey(e) {
        return e.id !== undefined && e.id !== null ? e.id : e.name
    }

    // ── ListModel backing the results list ──
    // A real ListModel, updated incrementally via insert/remove/move rather
    // than reassigned wholesale as a fresh JS array. That's what lets
    // ListView's add/remove/displaced transitions actually fire — a plain JS
    // array swap looks like a full model reset to QML, which skips those
    // transitions and just repopulates instantly.
    ListModel {
        id: filteredModel
    }

    // Recomputes the filtered/ranked app list from the current search text,
    // then syncs `filteredModel` to match it incrementally.
    function updateFilteredModel() {
        const q = root.query.trim().toLowerCase()

        const newItems = q === "" ? [] : root.allApps
            .map(e => ({ entry: e, score: root.scoreEntry(e, q) }))
            .filter(r => r.score > 0)
            .sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name))
            .map(r => r.entry)

        root.syncListModel(filteredModel, newItems)
        resultsList.currentIndex = newItems.length > 0 ? 0 : -1
    }

    // Mutates `model` (a ListModel) in place so its contents/order end up
    // matching `newArr`, using remove/insert/move instead of clear+refill.
    function syncListModel(model, newArr) {
        const newKeys = newArr.map(root.entryKey)

        // 1) Drop rows that are no longer present (walk backwards so
        //    removing doesn't shift the indices we still need to check)
        for (let i = model.count - 1; i >= 0; i--) {
            const k = root.entryKey(model.get(i).entry)
            if (newKeys.indexOf(k) === -1) {
                model.remove(i)
            }
        }

        // 2) Walk the target order, inserting anything missing and moving
        //    anything that's out of place
        for (let i = 0; i < newArr.length; i++) {
            const k = newKeys[i]
            let curIndex = -1
            for (let j = 0; j < model.count; j++) {
                if (root.entryKey(model.get(j).entry) === k) {
                    curIndex = j
                    break
                }
            }

            if (curIndex === -1) {
                model.insert(i, { entry: newArr[i] })
            } else if (curIndex !== i) {
                model.move(curIndex, i, 1)
            }
        }
    }

    function launch(entry) {
        if (!entry) return
        root.recordLaunch(entry)
        entry.execute()
        root.closeRequested()
    }

    // Finds an already-open window (Toplevel) belonging to this desktop
    // entry, if any — backs the hover "Switch to app" button below.
    //
    // Wayland windows only expose a raw `appId` string (e.g. "firefox" or
    // "org.mozilla.firefox"), not a desktop-file id, so there's no direct
    // link between a Toplevel and a DesktopEntry to compare. Instead we run
    // it the other way: ask Quickshell's own heuristicLookup() to guess
    // which desktop entry *each open window* belongs to, and see if that
    // guess is the entry we're rendering. It's best-effort (same as
    // Quickshell's taskbar-style examples use) and can occasionally miss or
    // misfire on apps with unusual appIds, but there's no more reliable
    // general signal available over the foreign-toplevel protocol.
    function findToplevel(entry) {
        if (!entry) return null
        const toplevels = [...ToplevelManager.toplevels.values]
        for (const t of toplevels) {
            if (!t.appId) continue
            const matched = DesktopEntries.heuristicLookup(t.appId)
            if (matched && matched.id === entry.id) return t
        }
        return null
    }

    // g / > / ssh prefixes: only the actions; the calculator row sits above
    // the apps and takes Enter for "=…" or when no app matches
    function moveDown() { if (actions.prefixMode) actions.moveDown(); else if (root.isSearching) resultsList.incrementCurrentIndex(); else if (root.showAll) allView.moveDown() }
    function moveUp() { if (actions.prefixMode) actions.moveUp(); else if (root.isSearching) resultsList.decrementCurrentIndex(); else if (root.showAll) allView.moveUp() }
    function activateCurrent() {
        if (actions.prefixMode || (actions.visible && (root.query.trim().startsWith("=") || filteredModel.count === 0))) { actions.activate(); return }
        if (root.isSearching) root.launch(resultsList.currentItem?.entry)
        else if (root.showAll) allView.activateCurrent()
    }

    // ── Header: "Recommended" / "All apps" + the button between them ──
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s4
        visible: !root.isSearching
        spacing: Tokens.space.s8

        Text {
            id: pageTitle
            font.family: Properties.fontFamily
            text: root.showAll ? "All apps" : "Recommended"
            color: Colors.fade(0.55)
            font.pixelSize: Tokens.font.small
            font.bold: true
        }
        Text {
            font.family: Properties.fontFamily
            text: root.allApps.length
            visible: root.showAll
            color: Colors.fade(0.35)
            font.pixelSize: Tokens.font.caption
        }
        Item { Layout.fillWidth: true }

        ActionButton {
            id: pageButton
            icon: root.showAll ? "󰁍" : "󰀻"
            text: root.showAll ? "Recommended" : "All apps"
            onClicked: root.showAll = !root.showAll
        }
    }

    // page switch: the incoming page slides in from its side and fades in
    // (the card's height animates on its own in Launcher.qml)
    onShowAllChanged: {
        pageAnim.stop()
        if (showAll) allView.reset()
        pageAnim.target = showAll ? allView : recommendedFlow
        pageAnim.from = showAll ? 60 : -60
        pageAnim.start()
    }
    ParallelAnimation {
        id: pageAnim
        property Item target: null
        property real from: 0
        NumberAnimation { target: pageAnim.target; property: "pageX"; from: pageAnim.from; to: 0; duration: Anim.medium; easing.type: Anim.standard }
        NumberAnimation { target: pageAnim.target; property: "pageOpacity"; from: 0; to: 1; duration: Anim.normal; easing.type: Anim.standard }
    }

    AllAppsView {
        id: allView
        property real pageX: 0
        property real pageOpacity: 1
        Layout.fillWidth: true
        Layout.preferredHeight: root.allAppsHeight - pageButton.implicitHeight - root.spacing
        Layout.bottomMargin: Tokens.space.s4
        visible: root.showAll && !root.isSearching
        opacity: pageOpacity
        transform: Translate { x: allView.pageX }
        apps: root.allApps
        onLaunched: entry => root.launch(entry)
    }

    // ── Recommended apps strip — shown until the user starts typing ──
    Flow {
        id: recommendedFlow
        Layout.fillWidth: true
        Layout.bottomMargin: Tokens.space.s4
        property real pageX: 0
        property real pageOpacity: 1
        transform: Translate { x: recommendedFlow.pageX }
        opacity: root.isSearching || root.showAll ? 0 : pageOpacity
        visible: !root.showAll && opacity > 0
        spacing: Tokens.space.s8

        Behavior on opacity {
            NumberAnimation { duration: Anim.fast; easing.type: Anim.standard }
        }

        Repeater {
            model: root.recommendedApps

            Item {
                id: recCell
                required property var modelData
                // always four beside each other (two rows of four): a few pixels more or less width
                // (the card's squash) must not move an app to the other row
                width: Math.max(72, Math.floor((recommendedFlow.width - recommendedFlow.spacing * 3) / 4))
                height: 72

                HoverHandler {
                    id: recHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    id: recTap
                    onTapped: root.launch(recCell.modelData)
                }

                // Hover scale — same snappy spring feel as the calendar day cells
                Behavior on scale {
                    NumberAnimation { duration: Anim.fast; easing.type: Anim.standard }
                }
                transform: PressSquash { item: recCell; pressed: recTap.pressed }
                scale: recTap.pressed ? Anim.pressScale : recHover.hovered ? 1.20 : 1.0

                // ── Hover highlight — soft fill only, no border/gradient ──
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Tokens.space.s4
                    radius: 6
                    visible: recHover.hovered
                    color: recCut.on ? "transparent" : Colors.fade(0.08)
                    Behavior on color { ColorAnimation { duration: Anim.instant } }
                    CutCard { id: recCut; fill: Colors.fade(0.08) }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.space.s8
                    spacing: Tokens.space.s4

                    Item { Layout.fillHeight: true }

                    IconImage {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 32
                        implicitHeight: 32
                        source: Quickshell.iconPath(recCell.modelData.icon, "AppImage")
                        layer.enabled: Looks.iconFilter
                        layer.effect: IconFilter {}
                    }

                    Text {
                        font.family: Properties.fontFamily
                        Layout.fillWidth: true
                        text: recCell.modelData.name
                        color: Colors.fade(0.75)
                        font.pixelSize: Tokens.font.small
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // ── Full search results — shown only once there's a query ──
    // calculator / g / > / ssh (LauncherActions.qml)
    LauncherActions {
        id: actions
        Layout.fillWidth: true
        query: root.query
        onCloseRequested: root.closeRequested()
    }

    ListView {
        id: resultsList
        // same wheel feel as the settings sidebar
        SmoothWheel { flick: resultsList; step: 100 }
        Layout.fillWidth: true
        // min 1 row while searching so the "No matching apps" empty state
        // actually has room to render, instead of being clipped to 0 height
        // (not when the actions above already show something)
        Layout.preferredHeight: actions.prefixMode ? 0
            : Math.min(root.maxHeight - (actions.visible ? actions.implicitHeight : 0), Math.max(filteredModel.count, root.isSearching && !actions.visible ? 1 : 0) * 44)
        Layout.bottomMargin: Tokens.space.s4
        opacity: root.isSearching && !actions.prefixMode ? 1 : 0
        visible: opacity > 0
        clip: true
        model: filteredModel
        highlightMoveDuration: 80

        Behavior on opacity {
            NumberAnimation { duration: Anim.fast; easing.type: Anim.standard }
        }

        // Layout.preferredHeight is allowed to animate here — it only
        // resizes `card` (a plain Item), not the Wayland surface.
        Behavior on Layout.preferredHeight {
            NumberAnimation { duration: Anim.normal; easing.type: Anim.standard }
        }

        // ── New rows fade + slide in when they enter the filtered model ──
        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Anim.fast; easing.type: Anim.standard }
            NumberAnimation { property: "y"; from: 40; duration: Anim.fast; easing.type: Anim.standard }
        }

        // ── Rows that drop out of the filtered results fade away ──
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: Anim.fast; easing.type: Anim.exit }
        }

        // ── Rows that shift position when the list re-sorts slide smoothly ──
        displaced: Transition {
            NumberAnimation { properties: "y"; duration: Anim.fast; easing.type: Anim.standard }
        }

        delegate: Item {
            id: resultCell
            required property var entry
            required property int index
            width: resultsList.width
            height: 44

            // Re-evaluated whenever ToplevelManager's window list changes,
            // since findToplevel() reads ToplevelManager.toplevels.
            readonly property var toplevel: root.findToplevel(resultCell.entry)
            readonly property int switchZoneWidth: 100

            HoverHandler {
                id: resultHover
                cursorShape: Qt.PointingHandCursor
            }

            // Single TapHandler for the whole row, branching on *where*
            // within the row the tap landed, rather than stacking a second
            // TapHandler under the switch button — nested pointer handlers
            // both trying to claim the same click get unreliable fast.
            TapHandler {
                onTapped: (point) => {
                    if (resultCell.toplevel && point.position.x >= resultCell.width - resultCell.switchZoneWidth) {
                        resultCell.toplevel.activate()
                        root.closeRequested()
                    } else {
                        root.launch(resultCell.entry)
                    }
                }
            }

            readonly property bool isCurrent: resultsList.currentIndex === resultCell.index

            // ── Keyboard-selected row — persistent soft fill + border ──
            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.space.s2
                radius: Tokens.radius.xl
                visible: resultCell.isCurrent
                color: curCut.on ? "transparent" : Colors.fade(0.13)
                border.color: Colors.line(0.22)
                border.width: curCut.on ? 0 : 0.5
                CutCard { id: curCut; fill: Colors.fade(0.13); stroke: Colors.line(0.22); strokeWidth: 0.5 }
            }

            // ── Pointer hover — soft fill only, hidden on the already-selected row ──
            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.space.s2
                radius: Tokens.radius.xl
                visible: resultHover.hovered && !resultCell.isCurrent
                color: hoverCut.on ? "transparent" : Colors.fade(0.08)
                Behavior on color { ColorAnimation { duration: Anim.instant } }
                CutCard { id: hoverCut; fill: Colors.fade(0.08) }
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: Tokens.space.s8
                spacing: Tokens.space.s8

                IconImage {
                    implicitWidth: 20
                    implicitHeight: 20
                    source: Quickshell.iconPath(resultCell.entry.icon, "AppImage")
                    layer.enabled: Looks.iconFilter
                    layer.effect: IconFilter {}
                }

                Text {
                    font.family: Properties.fontFamily
                    text: resultCell.entry.name
                    color: resultCell.isCurrent ? Colors.ink : Colors.fade(0.75)
                    font.pixelSize: 15
                    font.weight: resultCell.isCurrent ? Font.Medium : Font.Normal
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: Anim.instant } }
                }
            }

            // ── "Switch to app" — only exists as a hoverable zone; the
            // pill itself only renders while hovered, and only if the app
            // actually has an open window. HoverHandler is passive (it never
            // grabs/consumes the click), so it can sit right on top of the
            // row's TapHandler above with zero interference — the tap
            // decision is made purely by x-position, not by which handler
            // "wins".
            Item {
                id: switchZone
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: resultCell.switchZoneWidth

                HoverHandler {
                    id: switchHover
                }

                Rectangle {
                    id: switchPill
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.space.s8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: resultCell.toplevel !== null
                    height: 26
                    radius: 6
                    color: switchHover.hovered ? Colors.fade(0.16) : Colors.fade(0.08)
                    border.width: Tokens.border.thin
                    border.color: switchHover.hovered ? Colors.fade(0.28) : Colors.fade(0.14)
                    width: switchLabel.implicitWidth + 16

                    Behavior on color { ColorAnimation { duration: Anim.instant } }

                    Text {
                        id: switchLabel
                        font.family: Properties.fontFamily
                        anchors.centerIn: parent
                        text: "Switch to app"
                        font.pixelSize: Tokens.font.caption
                        color: switchHover.hovered ? Colors.ink : Colors.fade(0.5)
                        Behavior on color { ColorAnimation { duration: Anim.instant } }
                    }
                }
            }
        }

        // Friendly empty state
        EmptyState {
            anchors.centerIn: parent
            visible: root.isSearching && filteredModel.count === 0 && !actions.visible
            compact: true
            icon: "󰍉"
            text: "No matching apps"
        }
    }
}
