import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// The list view of the Servers app: one table over the full width. One label line at the
// top (a click sorts inside each group), then per group a heading (fold, count, its menu)
// and its servers as rows (ServerRow). It sizes itself (implicitHeight); the window puts
// it into the page's Flickable and hands it the groups, already filtered and in order:
//
//   ServerList {
//       groups: [{ gid, title, icon, servers: [server, …], editable }]
//       dragName: win.dragName
//       onEdit: s => …; onRowMenu: (s, item, x, y) => …; onGroupMenu: (gid, item, x, y) => …
//       onUpdateRequested: (names, item) => …
//       onRowDragStarted: (s, scenePos, grab) => …; onRowDragMoved: p => …; onRowDragEnded: …
//   }
//   list.dropTarget(scenePos) → { gid, before } or null   (before: the row it lands before, "" = the end)
//
// Widths (its own width, see `fullFrom`): from `fullFrom` every column; below it OS and Restart go (a
// reboot / restart is then a word in State); under `twoLineBelow` the rows have two lines
// and there is no label line. The room of the row buttons is always kept free: State is
// cut before it.
Item {
    id: root

    property var groups: []
    property string dragName: ""             // the row being dragged (set by the window)
    // test only: server name → "hover" | "focus" | "selected" (ServerRow.forceState), and a label drawn hovered
    property var forceStates: ({})
    property string forceLabel: ""

    signal edit(var server)
    signal rowMenu(var server, Item item, real x, real y)
    signal groupMenu(string gid, Item item, real x, real y)
    signal updateRequested(var names, Item item)
    signal rowDragStarted(var server, point scenePos, point grab)
    signal rowDragMoved(point scenePos)
    signal rowDragEnded()

    // ── widths: the list's own width, which is the window's less about 46 px (page margins
    // and the scroll bar's lane): two lines under a 640 px window; every column from `fullFrom`
    // and only while State keeps its room (see `full`) ──
    property int twoLineBelow: 600
    property int fullFrom: 1000
    property int roomyFrom: 1150
    readonly property bool twoLine: width < twoLineBelow
    // every column only while State keeps room for a few words ("gitlab fails"): in a window of
    // 1050 px it would keep some 40 px, so OS and Restart go below about 1140 px already
    readonly property real stateMin: capW("0".repeat(16))
    readonly property bool full: width >= fullFrom && stateRoom(colsFor(true)) >= stateMin
    readonly property real gap: width >= roomyFrom ? Tokens.space.s12 : Tokens.space.s8
    readonly property real rowGap: Tokens.space.s4
    readonly property real rowHeight: probe.implicitHeight

    // the columns' widths come from what has to fit into them, in the shell's font
    FontMetrics { id: capM; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily }
    FontMetrics { id: boldM; font.pixelSize: Tokens.font.body; font.family: Properties.fontFamily; font.bold: true }
    function capW(text) { return Math.ceil(capM.advanceWidth(text)) }
    function boldW(text) { return Math.ceil(boldM.advanceWidth(text)) }
    function labelW(text) { return capW(text) + Tokens.space.s4 + capW("\u{F054F}") }
    readonly property int nameChars: 14      // longer names are cut ("…")
    ServerBadge { id: rebootProbe; visible: false; small: true; text: "reboot needed" }
    ServerBadge { id: recheckProbe; visible: false; small: true; text: "rechecking in 00:00" }
    ServerBadge { id: updatingProbe; visible: false; small: true; text: "updating" }
    // a row that is never shown: its height and the room of its buttons
    ServerRow { id: probe; visible: false; enabled: false; twoLine: root.twoLine; server: ({ name: "", archived: false, sftp: true }) }
    readonly property real dotW: Tokens.space.s6 + Tokens.space.s6
    // what State keeps with these columns: the rest of the row, less the buttons' room
    function stateRoom(c) {
        let used = probe.padLeft + probe.padRight + probe.actionsWidth
        for (const x of c) used += x.width + gap
        return width - used
    }
    readonly property var cols: colsFor(full)
    function colsFor(full) {
        const c = [{ key: "name", label: "Server", width: probe.indent + boldW("0".repeat(nameChars)) }]
        if (full) c.push({ key: "os", label: "OS", width: capW("0".repeat(12)) })
        c.push({ key: "packages", label: "Packages", width: Math.max(labelW("Packages"), boldW("000")) })
        c.push({ key: "security", label: "Security", width: Math.max(labelW("Security"), boldW("000")) })
        c.push({ key: "containers", label: "Containers", width: Math.max(labelW("Containers"), boldW("00") + Tokens.space.s6 + capW("+ 0 plain")) })
        if (full) c.push({ key: "restart", label: "Restart", width: Math.max(labelW("Restart"), rebootProbe.implicitWidth, capW("00 containers")) })
        c.push({ key: "checks", label: "Checks", width: Math.max(labelW("Checks"), dotW + recheckProbe.implicitWidth,
                                                                  dotW + capW("00/00") + Tokens.space.s6 + updatingProbe.implicitWidth) })
        c.push({ key: "state", label: "State", width: 0 })
        return c
    }

    // ── the groups, keyed: the delegates are rebuilt only when the set of groups changes,
    // not each time the window hands over a new (equal) list ──
    property var gids: []
    function syncGroups() {
        const k = (groups ?? []).map(g => g.gid)
        if (k.join("\n") !== gids.join("\n")) gids = k
    }
    onGroupsChanged: syncGroups()
    Component.onCompleted: syncGroups()
    function groupOf(gid) { return (groups ?? []).find(g => g.gid === gid) ?? null }

    // ── dragging a row: where it would go ──
    property string dragFrom: ""             // the group the dragged row comes from
    property var drop: null                  // the last dropTarget() answer
    onDragNameChanged: if (dragName === "") { drop = null; dragFrom = "" }
    // a drop among the rows of its own group gives it its place: only while no label sorts
    readonly property bool canPlace: ServerStore.listSort.key === ""
    // where a row dropped at this point (scene coordinates) would go: the group, and the
    // name of the row it lands before ("" = the end); null outside the groups
    function dropTarget(scenePos) {
        const p = col.mapFromItem(null, scenePos.x, scenePos.y)
        let hit = null
        if (p.x >= 0 && p.x <= col.width) {
            for (let i = 0; i < groupRep.count; i++) {
                const it = groupRep.itemAt(i)
                if (!it || !it.g) continue
                if (p.y >= it.y - col.spacing / 2 && p.y < it.y + it.height + col.spacing / 2) { hit = { gid: it.gid, before: it.beforeAt(p.y - it.y) }; break }
            }
        }
        drop = hit
        return hit
    }

    implicitHeight: col.implicitHeight

    Column {
        id: col
        width: root.width
        spacing: Tokens.space.s4

        ServerListLabels {
            width: parent.width
            visible: !root.twoLine
            cols: root.cols
            gap: root.gap
            leftPad: probe.padLeft
            sortKey: ServerStore.listSort.key
            desc: ServerStore.listSort.desc
            forceHover: root.forceLabel
            onSortRequested: key => ServerStore.setListSort(key)
        }

        Repeater {
            id: groupRep
            model: root.gids
            Column {
                id: grp
                required property string modelData
                readonly property string gid: modelData
                readonly property var g: root.groupOf(modelData)
                readonly property var servers: g?.servers ?? []
                readonly property var order: servers.map(s => s.name)
                readonly property bool folded: ServerStore.isCollapsed(gid)
                readonly property bool dropHere: root.dragName !== "" && root.drop !== null && root.drop.gid === gid
                readonly property bool hot: dropHere && root.dragFrom !== gid
                readonly property bool placing: dropHere && root.dragFrom === gid && root.canPlace && gid !== "__archived" && !folded
                                                && root.drop.before !== root.dragName
                width: col.width
                spacing: Tokens.space.s4

                // the rows, keyed by name: a new order, a scan or a tick of a countdown changes
                // what a row shows, it never rebuilds the rows (hover and focus stay)
                ListModel { id: rowsModel }
                readonly property string nameKey: order.slice().sort().join("\n")
                function syncRows() {
                    for (let i = rowsModel.count - 1; i >= 0; i--) if (!order.includes(rowsModel.get(i).sname)) rowsModel.remove(i)
                    const have = []
                    for (let i = 0; i < rowsModel.count; i++) have.push(rowsModel.get(i).sname)
                    for (const n of order) if (!have.includes(n)) rowsModel.append({ sname: n })
                }
                onNameKeyChanged: syncRows()
                Component.onCompleted: syncRows()

                // the name of the row a drop at this height (from the group's top) lands before
                function beforeAt(y) {
                    if (folded) return ""
                    const yy = y - body.y
                    const names = order.filter(n => n !== root.dragName)
                    for (const n of names) {
                        const top = order.indexOf(n) * (root.rowHeight + root.rowGap)
                        if (yy < top + root.rowHeight / 2) return n
                    }
                    return ""
                }

                ServerListHeading {
                    id: head
                    width: parent.width
                    title: grp.g?.title ?? ""
                    icon: grp.g?.icon ?? ""
                    count: grp.servers.length
                    folded: grp.folded
                    hot: grp.hot
                    hint: grp.gid === "__archived" ? "drop to archive it" : grp.gid === "__ungrouped" ? "drop to take it out of its group" : "drop to move it here"
                    onClicked: ServerStore.setCollapsed(grp.gid, !grp.folded)
                    onMenu: (item, x, y) => root.groupMenu(grp.gid, item, x, y)
                }

                // the body folds by animating its height
                Item {
                    id: body
                    readonly property real full: grp.servers.length === 0 ? empty.implicitHeight
                        : grp.servers.length * (root.rowHeight + root.rowGap) - root.rowGap
                    width: parent.width
                    height: implicitHeight
                    implicitHeight: grp.folded ? 0 : full
                    opacity: grp.folded ? 0 : 1
                    // clipped only while it folds / is folded
                    clip: Math.abs(implicitHeight - full) > 0.5
                    // hidden only once folded all the way
                    visible: !grp.folded || implicitHeight > 0.5
                    Behavior on implicitHeight { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                    Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

                    Item {
                        id: content
                        width: parent.width
                        height: body.full
                        // drops in from slightly above when unfolding
                        y: grp.folded ? -Tokens.space.s12 : 0
                        Behavior on y { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }

                        Text {
                            id: empty
                            visible: grp.servers.length === 0
                            x: Tokens.space.s12
                            width: parent.width - 2 * x
                            text: "No servers in this group yet: add them from a server's menu or its editor"
                            color: Colors.textFaint
                            font.pixelSize: Tokens.font.caption
                            font.family: Properties.fontFamily
                            wrapMode: Text.Wrap
                            bottomPadding: Tokens.space.s6
                        }

                        Repeater {
                            model: rowsModel
                            // a wrapper, so the entrance animation never touches the row's own opacity
                            Item {
                                id: cell
                                required property string sname
                                readonly property int at: Math.max(0, grp.order.indexOf(sname))
                                readonly property var server: grp.servers.find(s => s.name === sname) ?? ({ name: sname, archived: false, sftp: false })
                                width: content.width
                                height: root.rowHeight
                                y: at * (root.rowHeight + root.rowGap)
                                z: row.focusShown ? 1 : 0
                                // a new order (a label clicked, a row dropped): it glides to its place
                                property bool settled: false
                                Behavior on y { enabled: cell.settled; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                // appearing (first show, a filter letting it back in): fade + rise, one after the other
                                opacity: 0
                                transform: Translate { id: rise; y: Tokens.space.s8 }
                                SequentialAnimation {
                                    id: appear
                                    PauseAnimation { duration: Math.min(cell.at, 10) * Anim.ms(25) }
                                    ParallelAnimation {
                                        NumberAnimation { target: cell; property: "opacity"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
                                        NumberAnimation { target: rise; property: "y"; to: 0; duration: Anim.medium; easing.type: Anim.standard }
                                    }
                                }
                                Component.onCompleted: { appear.start(); Qt.callLater(() => cell.settled = true) }

                                ServerRow {
                                    id: row
                                    anchors.fill: parent
                                    server: cell.server
                                    cols: root.cols
                                    colGap: root.gap
                                    twoLine: root.twoLine
                                    forceState: root.forceStates[cell.sname] ?? ""
                                    dragged: root.dragName === cell.sname
                                    onEdit: root.edit(cell.server)
                                    onMenu: (item, x, y) => root.rowMenu(cell.server, item, x, y)
                                    onUpdateRequested: item => root.updateRequested([cell.sname], item)
                                    onDragStarted: (p, g) => { root.dragFrom = grp.gid; root.rowDragStarted(cell.server, p, g) }
                                    onDragMoved: p => root.rowDragMoved(p)
                                    onDragEnded: root.rowDragEnded()
                                }
                            }
                        }

                        // where the dragged row would land: a line in the gap before that row
                        // (after the last one when it goes to the end)
                        Rectangle {
                            readonly property int at: root.drop && root.drop.before !== "" ? Math.max(0, grp.order.indexOf(root.drop.before)) : grp.order.length
                            visible: opacity > 0
                            opacity: grp.placing ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                            width: parent.width
                            height: Tokens.border.selected + Tokens.border.thin
                            radius: height / 2
                            y: at * (root.rowHeight + root.rowGap) - root.rowGap / 2 - height / 2
                            color: Colors.accent
                            z: 2
                        }
                    }
                }
            }
        }
    }
}
