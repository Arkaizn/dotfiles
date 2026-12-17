import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// A group in the Servers app: a header (chevron, icon, name, count, what needs
// attention, its one menu button) and its servers as cards (a grid; the list view is ServerList).
// Clicking the header folds it; folding animates the height. In the window the groups
// are columns placed by hand (ServersWindow: sections.relayout): `glide` lets a move
// to a new place animate, `maxColumns: 1` lists the servers downwards.
//
//   GroupSection { gid: "docker"; title: "Docker"; icon: "󰡨"; servers: [...]; shown: s => bool }
ColumnLayout {
    id: root

    property string gid: ""                 // group id, "__ungrouped" or "__archived"
    property string title: ""
    property string icon: ""
    property var servers: []                // every server of the group
    property var shown: s => true           // the search / filter
    property bool editable: false           // a real group: has a menu
    // off while the details pane is being resized: the cards follow the width directly
    property bool animateMoves: true
    // its place (set by the window): animated while the window says so
    property bool glide: false
    property int maxColumns: 0              // cards per row at most (0: as many as fit)
    Behavior on x { enabled: root.glide && root.animateMoves; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
    Behavior on y { enabled: root.glide && root.animateMoves; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
    Behavior on width { enabled: root.glide && root.animateMoves; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
    readonly property var visibleServers: servers.filter(s => shown(s))
    readonly property bool collapsed: ServerStore.isCollapsed(gid)

    signal edit(var server)
    signal cardMenu(var server, Item item, real x, real y)
    signal groupMenu(Item item, real x, real y)
    signal updateRequested(var names, Item item)
    // dragging a card (the window does the rest)
    signal cardDragStarted(var server, point scenePos, point grab)
    signal cardDragMoved(point scenePos)
    signal cardDragEnded()
    property string dragName: ""             // the card being dragged
    property bool hot: false                 // a dragged card is over this group: drop target
    // a card of this group is being dragged over its own cards: where it would go
    property bool reordering: false
    property string dropBefore: ""           // the card it lands before ("" = at the end)
    // where a card dropped at this point (scene coordinates) would go: the name of the card
    // it lands before, "" for the end
    function dropTarget(scenePos) {
        const p = flow.mapFromItem(null, scenePos.x, scenePos.y)
        const cells = []
        for (let i = 0; i < flow.children.length; i++) {
            const c = flow.children[i]
            if (c.modelData && c.visible && c.modelData.name !== root.dragName) cells.push(c)
        }
        // one card per row: above a card's middle is before it
        if (content.columns === 1) {
            for (let i = 0; i < cells.length; i++) if (p.y < cells[i].y + cells[i].height / 2) return cells[i].modelData.name
            return ""
        }
        for (let i = 0; i < cells.length; i++) {
            const c = cells[i]
            const inRow = p.y < c.y + c.height + flow.spacing / 2
            // above this row, or in it and left of the card's middle: before it
            if (inRow && (p.y < c.y - flow.spacing / 2 || p.x < c.x + c.width / 2)) return c.modelData.name
        }
        return ""
    }
    // the names of its cards as they are shown now (the order a drop is worked out in)
    readonly property string lastShown: { const n = shownNames().filter(x => x !== dragName); return reordering && n.length ? n[n.length - 1] : "" }
    function shownNames() {
        const out = []
        for (let i = 0; i < flow.children.length; i++) if (flow.children[i].modelData && flow.children[i].visible) out.push(flow.children[i].modelData.name)
        return out
    }

    visible: visibleServers.length > 0 || (editable && servers.length === 0 && shownEmpty)
    property bool shownEmpty: true          // an empty group still shows (so you can fill it)
    spacing: Tokens.space.s8

    // the header's numbers tick to new values
    property real shownTotal: servers.length
    property real shownVisible: visibleServers.length
    Behavior on shownTotal { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on shownVisible { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }

    readonly property int offline: visibleServers.filter(s => ServerStore.info[s.name]?.reachable === false).length
    readonly property int reboot: visibleServers.filter(s => ServerStore.info[s.name]?.reboot === true && ServerStore.info[s.name]?.reachable !== false).length
    readonly property int failing: visibleServers.filter(s => (ServerStore.info[s.name]?.checksFailed ?? 0) > 0).length
    readonly property int pending: visibleServers.filter(s => { const i = ServerStore.info[s.name]; return i && i.packages + i.containers > 0 }).length

    // what needs attention, in words (while a card hovers over it: what a drop does), and its
    // colour; in a narrow column it gets its own line under the header, so nothing is cut off
    readonly property string statusText: hot ? (gid === "__archived" ? "drop to archive it" : gid === "__ungrouped" ? "drop to take it out of its group" : "drop to move it here")
        : [offline ? offline + " offline" : "", failing ? failing + " failing checks" : "",
           reboot ? reboot + " reboot needed" : "", pending ? pending + " with updates" : ""].filter(x => x).join("  ·  ")
    readonly property color statusColor: hot ? Colors.accent : failing ? Colors.red : reboot ? Colors.warning : pending ? Colors.orange : offline ? Colors.fade(0.5) : Colors.textMuted
    readonly property bool statusBelow: width < 560
    // a real group, or one whose servers can be updated / scanned together (not the archive)
    readonly property bool hasMenu: editable || (gid !== "__archived" && visibleServers.length > 0)

    // ── header ──
    Pressable {
        id: head
        Layout.fillWidth: true
        implicitHeight: 34
        accessibleName: root.title + (root.collapsed ? ", folded" : "")
        onClicked: ServerStore.setCollapsed(root.gid, !root.collapsed)
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onRightClicked: if (root.hasMenu) root.groupMenu(head, 40, head.height)

        Rectangle {
            anchors.fill: parent
            radius: Tokens.radius.md
            color: root.hot ? Colors.alpha(Colors.accent, 0.16) : head.hovered ? Colors.fade(0.05) : "transparent"
            border.width: root.hot ? 1.5 : 0
            border.color: Colors.alpha(Colors.accent, 0.7)
            scale: root.hot ? 1.01 : 1
            Behavior on color { ColorAnimation { duration: Anim.fast } }
            Behavior on scale { NumberAnimation { duration: Anim.fast; easing.type: Anim.pop } }
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.space.s6
            anchors.rightMargin: Tokens.space.s4
            spacing: Tokens.space.s8
            Chevron { open: !root.collapsed }
            Text {
                text: root.icon
                color: Colors.accent
                font.pixelSize: Tokens.font.subtitle
                font.family: Properties.fontFamily
            }
            Text {
                text: root.title
                color: Colors.ink
                font.pixelSize: Tokens.font.subtitle
                font.bold: true
                font.family: Properties.fontFamily
            }
            Rectangle {
                implicitWidth: cnt.implicitWidth + 12
                implicitHeight: 18
                radius: 9
                color: Colors.fade(0.08)
                Text {
                    id: cnt
                    anchors.centerIn: parent
                    text: root.visibleServers.length === root.servers.length ? String(Math.round(root.shownTotal))
                        : Math.round(root.shownVisible) + " / " + Math.round(root.shownTotal)
                    color: Colors.textMuted
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }
            }
            Text {
                Layout.fillWidth: true
                text: root.statusBelow ? "" : root.statusText
                color: root.statusColor
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
            // the one button: update this group, scan it, and for a real group rename, order, delete
            // (the window builds the menu)
            IconButton {
                visible: root.hasMenu
                implicitWidth: Tokens.size.controlSmall + Tokens.space.s2; implicitHeight: implicitWidth; iconSize: Tokens.icon.sm
                icon: "󰇘"
                tooltip: root.editable ? "Group: update, scan, rename, order, delete" : "Group: update, scan"
                onClicked: root.groupMenu(this, width / 2, height)
            }
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.space.s6
        Layout.topMargin: -Tokens.space.s6
        visible: root.statusBelow && root.statusText !== ""
        text: root.statusText
        color: root.statusColor
        font.pixelSize: Tokens.font.caption
        font.family: Properties.fontFamily
        wrapMode: Text.Wrap
        Behavior on color { ColorAnimation { duration: Anim.fast } }
    }

    // ── body: folds by animating its height ──
    Item {
        id: body
        Layout.fillWidth: true
        // clipped only while it folds / is folded: a hovered card lifts above its top edge
        clip: Math.abs(implicitHeight - content.implicitHeight) > 0.5
        implicitHeight: root.collapsed ? 0 : content.implicitHeight
        opacity: root.collapsed ? 0 : 1
        // hidden only once folded all the way (hiding it while unfolded would keep its cards from being laid out)
        visible: !root.collapsed || implicitHeight > 0.5
        Behavior on implicitHeight { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

        Item {
            id: content
            width: body.width
            implicitHeight: root.servers.length === 0 ? empty.implicitHeight : flow.implicitHeight
            // drops in from slightly above when unfolding
            y: root.collapsed ? -12 : 0
            Behavior on y { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }

            Text {
                id: empty
                visible: root.servers.length === 0
                x: Tokens.space.s12
                text: "No servers in this group yet: add them from a server's menu or its editor"
                color: Colors.textFaint
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                bottomPadding: Tokens.space.s6
            }

            // cards: as many columns as fit (at least 270 px wide), filling the width
            readonly property int columns: root.maxColumns === 1 ? 1
                : Math.max(1, Math.min(root.maxColumns > 0 ? root.maxColumns : 99, Math.floor((width + flow.spacing) / (270 + flow.spacing))))
            // floored: a fraction of a pixel too wide would push the last card of a row onto the next one
            readonly property real cardWidth: Math.floor((width - (columns - 1) * flow.spacing) / columns) - 1

            Flow {
                id: flow
                width: parent.width
                // (a card's corner rectangle stands s10 above its top edge: the gap keeps it off the card above)
                spacing: Tokens.space.s12
                // moving (filter, the details pane opening, the window resizing): each card glides
                // there itself (the Behaviors on its cell), so a width change animates too
                // (the corner rectangles of the first row stand above the cards: room below the header)
                topPadding: Tokens.space.s6
                // appearing (first show, a filter letting it back in): fade + rise, one after the
                // other. Each cell runs it itself: a Flow `add` transition is cancelled by the next
                // relayout (cards change height as their task band / tags grow in) and left cards
                // at opacity 0.
                Repeater {
                    model: root.servers
                    // a wrapper, so the entrance animation never touches the card's own opacity
                    Item {
                        id: cell
                        required property var modelData
                        required property int index
                        width: content.cardWidth
                        height: card.implicitHeight
                        visible: root.shown(modelData)
                        opacity: 0
                        transform: Translate { id: rise; y: Tokens.space.s8 }
                        onVisibleChanged: if (visible) entrance.restart()
                        SequentialAnimation {
                            id: entrance
                            PropertyAction { target: cell; property: "opacity"; value: 0 }
                            PropertyAction { target: rise; property: "y"; value: Tokens.space.s8 }
                            PauseAnimation { duration: Math.min(cell.index, 10) * Anim.ms(25) }
                            ParallelAnimation {
                                NumberAnimation { target: cell; property: "opacity"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
                                NumberAnimation { target: rise; property: "y"; to: 0; duration: Anim.medium; easing.type: Anim.standard }
                            }
                        }
                        // only after the first layout: opening the window doesn't fly them in from the corner
                        property bool settled: false
                        Component.onCompleted: {
                            Qt.callLater(() => cell.settled = true)
                            if (visible) entrance.restart()
                        }
                        readonly property bool glide: settled && root.animateMoves
                        Behavior on x { enabled: cell.glide; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                        Behavior on y { enabled: cell.glide; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                        Behavior on width { enabled: cell.glide; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                        // where the dragged card would land: a line in the gap before this one
                        // (after the last one when it goes to the end)
                        Rectangle {
                            readonly property bool before: root.reordering && root.dropBefore === cell.modelData.name
                            readonly property bool atEnd: root.reordering && root.dropBefore === "" && cell.modelData.name === root.lastShown
                            // one card per row: a line across the gap above (or below the last one)
                            readonly property bool across: content.columns === 1
                            visible: opacity > 0
                            opacity: before || atEnd ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                            x: across ? 0 : atEnd ? parent.width + flow.spacing / 2 - width / 2 : -flow.spacing / 2 - width / 2
                            y: !across ? 0 : atEnd ? parent.height + flow.spacing / 2 - height / 2 : -flow.spacing / 2 - height / 2
                            width: across ? parent.width : 3
                            height: across ? 3 : parent.height
                            radius: width / 2
                            color: Colors.accent
                            z: 2
                        }
                        ServerCard {
                            id: card
                            anchors.fill: parent
                            server: cell.modelData
                            onEdit: root.edit(cell.modelData)
                            onMenu: (item, x, y) => root.cardMenu(cell.modelData, item, x, y)
                            onUpdateRequested: item => root.updateRequested([cell.modelData.name], item)
                            dragged: root.dragName === cell.modelData.name
                            onDragStarted: (p, g) => root.cardDragStarted(cell.modelData, p, g)
                            onDragMoved: p => root.cardDragMoved(p)
                            onDragEnded: root.cardDragEnded()
                        }
                    }
                }
            }
        }
    }
}
