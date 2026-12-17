import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services

// The Servers window's header, one line (header C): the title, then
//   search · Servers / Activity · the filter menu ("All 10 ⌄") · cards / list · Scan ·
//   Update N servers… · + · More
// It only shows what it is given and says what was asked for: state comes in through the
// properties, intentions go out through the signals. Its two menus open on the window's
// PopupMenu (`menu`).
//
//   ServersHeader {
//       page: win.page; query: win.query; filter: win.filter; filters: win.filters
//       view: ServerStore.view; sortMode: ServerStore.sortMode; menu: menu
//       activeCount: ServerRuns.activeCount; updateCount: n; updateNames: names
//       selecting: ServerStore.selecting; selectedCount: ServerStore.selection.length
//       onQueryEdited: t => win.query = t        // … and the other signals
//   }
//
// Narrow: it reacts to its own width, in this order, always one line:
//   1  the search becomes an icon button (it opens over the page switch when clicked, and
//      folds again on Esc, on its ✕, or when it loses the focus while empty)
//   2  Scan and Update lose their words (icon, Update keeps its number; the words are the tooltip)
//   3  the title goes (the page switch says "Servers")
//   4  the filter button keeps only its number
// The steps are taken from the widths the controls would have in full, so nothing flips
// back and forth while it animates.
Item {
    id: root

    // ── in ──
    property string page: "servers"          // "servers" | "activity"
    property string query: ""
    property string filter: "all"
    property var filters: []                 // [{ key, label, count }], the first is All
    property string view: "cards"            // "cards" | "list"
    property string sortMode: "mine"         // "worst" | "mine"
    property int activeCount: 0              // running tasks: "Activity 3"
    property int updateCount: 0              // servers with something to update
    property var updateNames: []             // their names (the Update button's tooltip)
    property bool selecting: false
    property PopupMenu menu: null            // the window's PopupMenu
    // beyond the contract, all optional (see the report):
    property int selectedCount: 0            // > 0 while selecting: "Update 3 selected…"
    property bool scanning: false            // a scan of everything runs: Scan turns and reads "Scanning…"
    property bool probing: false             // "Check who's online" runs (shown in More)
    property string lastScan: ""             // e.g. "last scan 14:02 (3 min ago)": the end of Scan's tooltip

    // ── out ──
    signal pageRequested(string page)
    signal queryEdited(string text)
    signal filterPicked(string key)
    signal sortPicked(string mode)
    signal viewPicked(string view)
    signal scanRequested()
    signal updateRequested(Item item)
    signal addRequested()
    signal moreRequested(string key)         // probe | select | newGroup | command | history | import | export | settings
    signal searchClosed()                    // Esc in the search: the window takes the keyboard back

    // Ctrl+F
    function focusSearch() {
        opened = true
        field.forceActiveFocus()
        field.selectAll()
    }
    function closeSearch() {
        field.text = ""
        opened = false
        root.searchClosed()
    }
    function openFilterMenu() {
        if (!menu) return
        const e = (filters ?? []).map(f => ({ icon: f.key === root.filter ? glyphs.check : "", label: f.label + "  ·  " + f.count,
                                              run: () => root.filterPicked(f.key) }))
        e.push({ sep: true })
        e.push({ icon: sortMode === "worst" ? glyphs.check : "", label: "Worst first", run: () => root.sortPicked("worst") })
        e.push({ icon: sortMode !== "worst" ? glyphs.check : "", label: "My order", run: () => root.sortPicked("mine") })
        menuFor = "filter"
        menu.show(filterBtn, 0, filterBtn.height + Tokens.space.s4, "Filter and order", e)
    }
    function openMoreMenu() {
        if (!menu) return
        menuFor = "more"
        menu.show(moreBtn, moreBtn.width / 2, moreBtn.height + Tokens.space.s4, "Servers", [
            { icon: glyphs.probe, label: probing ? "Checking who's online…" : "Check who's online  (F5)", run: () => root.moreRequested("probe") },
            { icon: glyphs.select, label: selecting ? "Done selecting  (Esc)" : "Select servers", run: () => root.moreRequested("select") },
            { icon: glyphs.folder, label: "New group…", run: () => root.moreRequested("newGroup") },
            { sep: true },
            { icon: glyphs.terminal, label: "Run a command…", run: () => root.moreRequested("command") },
            { icon: glyphs.history, label: "Past updates…", run: () => root.moreRequested("history") },
            { sep: true },
            { icon: glyphs["import"], label: "Import…", run: () => root.moreRequested("import") },
            { icon: glyphs["export"], label: "Export…", run: () => root.moreRequested("export") },
            { icon: glyphs.settings, label: "Settings", run: () => root.moreRequested("settings") }
        ])
    }

    // ── state ──
    readonly property var glyphs: ({
        server: "\u{F048B}", activity: "\u{F09AA}", filter: "\u{F0232}", cards: "\u{F0570}", list: "\u{F0572}",
        scan: "\u{F0437}", update: "\u{F06B0}", plus: "\u{F0415}", more: "\u{F01D8}", search: "\u{F0349}", close: "\u{F0156}",
        check: "\u{F012C}", probe: "\u{F0453}", select: "\u{F0132}", folder: "\u{F024B}", terminal: "\u{F018D}",
        history: "\u{F02DA}", "import": "\u{F02FA}", "export": "\u{F021D}", settings: "\u{F0493}"
    })
    readonly property var currentFilter: (filters ?? []).find(f => f.key === filter) ?? null
    readonly property string allKey: (filters ?? [])[0]?.key ?? "all"
    readonly property int serverCount: (filters ?? [])[0]?.count ?? 0
    // one primary: Update when something waits (or is ticked), else Scan
    readonly property bool selectionUpdate: selecting && selectedCount > 0
    readonly property bool wantsUpdate: selectionUpdate || updateCount > 0
    readonly property int updateNumber: selectionUpdate ? selectedCount : updateCount
    property string menuFor: ""
    readonly property bool menuOpen: menu !== null && menu.visible

    // ── what fits ──
    readonly property real gap: Tokens.space.s8                      // AppHeader's spacing between its buttons
    readonly property real ctl: Tokens.size.control
    readonly property real fieldWidth: Tokens.size.control * 7
    function need(l) {
        const title = l >= 3 ? 0 : Math.ceil(hdr.titleItem.implicitWidth) + Tokens.space.s12 + gap
        const search = l >= 1 ? ctl : fieldWidth
        const scan = l >= 2 ? scanBtn.compactWidth : scanBtn.fullWidth
        const update = !wantsUpdate ? 0 : (l >= 2 ? updateBtn.compactWidth : updateBtn.fullWidth) + gap
        const filt = l >= 4 ? filterBtn.compactWidth : filterBtn.fullWidth
        return Tokens.space.s6 + title + search + gap + pageSwitch.implicitWidth + gap + filt + gap + viewSwitch.implicitWidth + gap
             + scan + gap + update + ctl + gap + ctl
    }
    readonly property int level: {
        for (let l = 0; l < 4; l++) if (need(l) <= width) return l
        return 4
    }
    readonly property bool narrow: level >= 1
    // the narrow search: open while it is used or holds text
    property bool opened: false
    readonly property bool searchOpen: !narrow || opened || field.text !== ""
    readonly property bool covering: narrow && searchOpen          // the field lies over the page switch
    onNarrowChanged: opened = narrow && field.activeFocus
    // nothing animates into place when the window opens
    property bool ready: false
    onWidthChanged: if (!ready && width > 0) Qt.callLater(() => root.ready = true)

    onQueryChanged: if (field.text !== query) field.text = query
    Component.onCompleted: if (field.text !== query) field.text = query

    Layout.fillWidth: true
    implicitHeight: hdr.implicitHeight
    implicitWidth: need(4)

    property real titleOpacity: level >= 3 ? 0 : 1
    Behavior on titleOpacity { enabled: root.ready; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
    Binding { target: hdr.titleItem; property: "opacity"; value: root.titleOpacity }

    AppHeader {
        id: hdr
        anchors.fill: parent
        title: "Servers"

        // the search: a field when there is room, else an icon button whose field opens over the page switch
        Item {
            id: slot
            z: 2
            property real slotWidth: root.narrow ? root.ctl : root.fieldWidth
            Behavior on slotWidth { enabled: root.ready; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            implicitWidth: slotWidth
            implicitHeight: field.implicitHeight

            IconButton {
                id: searchBtn
                anchors.verticalCenter: parent.verticalCenter
                icon: root.glyphs.search
                tooltip: "Search servers, groups, tags, notes  (Ctrl+F)"
                interactive: !root.searchOpen
                dimDisabled: false
                opacity: root.searchOpen ? 0 : 1
                visible: opacity > 0
                Behavior on opacity { enabled: root.ready; NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                onClicked: root.focusSearch()
            }
            SearchField {
                id: field
                anchors.verticalCenter: parent.verticalCenter
                property real fieldW: !root.narrow ? root.fieldWidth : root.searchOpen ? root.ctl + root.gap + pageSwitch.implicitWidth : root.ctl
                Behavior on fieldW { enabled: root.ready; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                width: fieldW
                placeholderText: "Search  (Ctrl+F)"
                Accessible.name: "Search servers, groups, tags, notes"
                enabled: root.searchOpen
                opacity: root.searchOpen ? 1 : 0
                visible: root.searchOpen || opacity > 0
                Behavior on opacity { enabled: root.ready; NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                onTextChanged: if (text !== root.query) root.queryEdited(text)
                onActiveFocusChanged: if (!activeFocus && text === "") root.opened = false
                Keys.onEscapePressed: root.closeSearch()

                // narrow and empty: where the field's own ✕ (clear) would be, one that folds it again
                Pressable {
                    id: foldBtn
                    readonly property bool wanted: root.covering && field.text === ""
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.space.s6
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.size.controlSmall
                    height: Tokens.size.controlSmall
                    tooltip: "Close the search  (Esc)"
                    interactive: wanted
                    dimDisabled: false
                    opacity: wanted ? 1 : 0
                    visible: opacity > 0
                    scale: pressed ? Properties.onPressedButtonScale : hovered ? Properties.onEnteredButtonScale : 1
                    Behavior on opacity { enabled: root.ready; NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                    Behavior on scale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
                    onClicked: root.closeSearch()
                    Text {
                        anchors.centerIn: parent
                        text: root.glyphs.close
                        color: foldBtn.hovered ? Colors.ink : Colors.fade(0.5)
                        font.pixelSize: Tokens.font.label
                        font.family: Properties.fontFamily
                        Behavior on color { ColorAnimation { duration: Anim.fast } }
                    }
                }
            }
        }

        Segmented {
            id: pageSwitch
            accessibleName: "Page"
            options: [{ label: "Servers", icon: root.glyphs.server, value: "servers" },
                      { label: root.activeCount > 0 ? "Activity " + root.activeCount : "Activity", icon: root.glyphs.activity, value: "activity" }]
            value: root.page
            onEdited: v => root.pageRequested(v)
            // under the open narrow search: out of the way, also for Tab
            enabled: !root.covering
            opacity: root.covering ? 0 : 1
            Behavior on opacity { enabled: root.ready; NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
        }

        ServersHeaderButton {
            id: filterBtn
            animate: root.ready
            icon: root.glyphs.filter
            text: root.currentFilter ? root.currentFilter.label + " " + root.currentFilter.count : "Nothing left here"
            shortText: String(root.currentFilter?.count ?? 0)
            compact: root.level >= 4
            chevron: true
            chevronOpen: root.menuOpen && root.menuFor === "filter"
            active: root.filter !== root.allKey
            tip: "Which servers show, and their order  (now: " + (root.sortMode === "worst" ? "worst first" : "my order") + ")"
            onClicked: root.openFilterMenu()
        }

        Segmented {
            id: viewSwitch
            small: true
            accessibleName: "View: cards or list"
            options: [{ label: "", icon: root.glyphs.cards, value: "cards" }, { label: "", icon: root.glyphs.list, value: "list" }]
            value: root.view
            onEdited: v => root.viewPicked(v)
        }

        ServersHeaderButton {
            id: scanBtn
            animate: root.ready
            icon: root.glyphs.scan
            text: root.scanning ? "Scanning…" : "Scan"
            compact: root.level >= 2
            busy: root.scanning
            variant: !root.wantsUpdate && root.activeCount === 0 && !root.scanning && root.serverCount > 0 ? "primary" : "default"
            tip: "Look for updates on every server, then run the health checks. Changes nothing  (Ctrl+R)" + (root.lastScan !== "" ? "  ·  " + root.lastScan : "")
            onClicked: root.scanRequested()
        }

        ServersHeaderButton {
            id: updateBtn
            animate: root.ready
            icon: root.glyphs.update
            // says what it will take: "Update 9 servers…"
            text: root.selectionUpdate ? "Update " + root.selectedCount + " selected…"
                : "Update " + root.updateCount + (root.updateCount === 1 ? " server…" : " servers…")
            shortText: String(root.updateNumber)
            compact: root.level >= 2
            shown: root.wantsUpdate
            variant: "primary"
            tip: {
                const names = root.selectionUpdate ? [] : (root.updateNames ?? [])
                const who = names.length === 0 ? "" : names.slice(0, 6).join(", ") + (names.length > 6 ? " and " + (names.length - 6) + " more" : "") + "  ·  "
                return who + "Shows what will happen and in which order before anything starts"
            }
            onClicked: root.updateRequested(updateBtn)
        }

        IconButton {
            icon: root.glyphs.plus
            tooltip: "Add server  (Ctrl+N)"
            onClicked: root.addRequested()
        }
        IconButton {
            id: moreBtn
            icon: root.glyphs.more
            tooltip: "More: check who's online, select servers, new group, run a command, past updates, import, export, settings"
            active: root.menuOpen && root.menuFor === "more"
            onClicked: root.openMoreMenu()
        }
    }
}
