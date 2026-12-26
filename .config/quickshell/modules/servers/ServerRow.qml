import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import "../../services/lib/ServerLogic.js" as Logic

// One server as a row of the list view (ServerList): colour edge, dot, logo and name, then
// what the label line names (OS, packages, security updates, containers, restart, health
// checks, state) and its buttons. "…" is always there; Scan, terminal and files come with
// the pointer or keyboard focus; Update… when something waits, Stop while a task runs.
// `twoLine`: the narrow row, name / state / buttons on the first line, the numbers with
// their words on the second. A click opens the details, a right click the menu.
//
//   ServerRow { server: s; cols: list.cols; colGap: list.gap; onEdit: …; onMenu: (item, x, y) => … }
//
// cols: [{ key, label, width }] with the keys name · os · packages · security · containers ·
// restart · checks · state (drawn in this order); a key that is missing is not drawn,
// `state` takes the room that is left. The room of the buttons (`actionsWidth`) is kept
// free on every row, so State ends before them whether they show or not.
Pressable {
    id: root

    required property var server
    property var cols: []
    property real colGap: Tokens.space.s12
    property bool twoLine: false
    property bool dragged: false             // set by the list while this one is dragged
    // test only: "hover" | "focus" | "selected", OR-ed into the real state (offscreen shots)
    property string forceState: ""

    signal edit()
    signal menu(Item item, real x, real y)
    signal updateRequested(Item item)
    // dragging it onto a group / to another place (scene coordinates; the window maps them)
    signal dragStarted(point scenePos, point grab)
    signal dragMoved(point scenePos)
    signal dragEnded()

    readonly property string name: server.name
    readonly property var info: ServerStore.info[name] ?? ({})
    readonly property bool archived: server.archived === true
    readonly property var colMap: { const m = {}; for (const c of cols) m[c.key] = c; return m }
    function has(key) { return !twoLine && colMap[key] !== undefined }
    function colWidth(key) { return colMap[key]?.width ?? 0 }

    // archive / restore / delete: fades away before the list changes
    readonly property bool leaving: ServerStore.leaving[name] === true

    // the task the row shows (an update wins over a scan), or null
    readonly property var task: ServerRuns.taskOf(name) ?? null
    readonly property bool working: task !== null
    readonly property var badges: ServerStore.badges(name) ?? []
    readonly property var checkView: ServerStore.checkView(name) ?? ({ state: "none", ok: 0, total: 0, until: 0 })
    readonly property var words: ServerStore.stateWords(name) ?? ({ text: "", color: Colors.textSecondary })
    function badge(key) { return badges.find(b => b.key === key) ?? null }

    readonly property color statusColor: ServerStore.statusColor(name)
    readonly property color greyTone: ServerStore.toneColor("grey")
    // Select mode (the window's Select button): the tick takes the dot's place
    readonly property bool selecting: (ServerStore.selecting && !archived) || forceState === "selected"
    readonly property bool selected: (selecting && ServerStore.selection.includes(name)) || forceState === "selected"
    readonly property string statusText: working ? task.title + ": " + task.text : info.checking ? "checking…"
        : info.reachable === false ? "offline" + (info.error ? ": " + info.error.replace(/^ssh: /, "") : "")
        : info.scanned && !info.scanOk ? "online, but the scan failed: " + (info.scanError ?? "").replace(/^ssh: /, "")
        : info.reachable === null || info.reachable === undefined ? "not checked yet"
        : "online" + (info.live ? "" : " at the last scan")

    // nothing known (offline, never scanned): "–" for the numbers; `faded`: the last numbers, maybe out of date
    readonly property bool dead: info.reachable === false || info.scanned !== true
    readonly property bool faded: !dead && (info.scanOk !== true || info.stale === true)
    // something an update would do
    readonly property bool waits: !archived && !dead && ServerStore.pendingChoice(name) !== "skip"
    readonly property int restartPending: dead ? 0 : (info.restartPending ?? 0)
    readonly property bool reboot: !dead && info.reboot === true

    // the words of the State column: the task's line, else what stateWords says. Without a
    // Restart column a pending reboot / restart is named here too
    readonly property string stateIcon: working ? "" : words.tone === "red" || words.tone === "warning" ? "\u{F0026}" : words.tone === "green" ? "\u{F012C}" : ""
    readonly property string restartWord: has("restart") || twoLine || working ? ""
        : reboot && badges.length > 0 && badges[0].key !== "reboot" ? "reboot needed"
        : restartPending > 0 && (words.text ?? "") !== "Restart waits" ? restartPending + " to restart" : ""
    readonly property string stateText: working ? (task.waiting ? task.text : (task.text || task.short || ""))
        : (words.text ?? "") + (restartWord !== "" ? "  ·  " + restartWord : "")
    readonly property string stateTip: {
        const parts = []
        if (working) parts.push(task.title + ": " + task.text)
        const all = badges.map(b => b.text)
        if (all.length > 0) parts.push(all.join("  ·  "))
        else if (!working) parts.push(words.text ?? "")
        if (restartPending > 0) parts.push(plural(restartPending, "container waits", "containers wait") + " for a restart")
        return parts.filter(x => x).join("\n")
    }
    function plural(n, one, many) { return n + " " + (n === 1 ? one : many) }
    function countdown(until) { return Logic.countdown(until, ServerRuns.now > 0 ? ServerRuns.now : Date.now()) }

    readonly property int btn: Tokens.size.controlSmall + Tokens.space.s2
    readonly property int dotSize: Tokens.space.s8
    readonly property int logoSize: Tokens.icon.lg + Tokens.space.s2
    readonly property int padLeft: Tokens.space.s14 + Tokens.space.s2
    readonly property int padRight: Tokens.space.s8
    // where the second line starts: under the name
    readonly property int indent: dotSize + logoSize + 2 * Tokens.space.s8

    tooltip: ""
    accessibleName: name
    showFocusRing: false
    focusRadius: Tokens.radius.md
    implicitHeight: twoLine ? Tokens.size.row + Tokens.space.s20 : Tokens.size.row
    opacity: leaving ? 0 : dragged ? Tokens.alpha.dragged : archived ? 0.6 : 1
    scale: leaving ? 0.97 : 1
    Behavior on opacity { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on scale { NumberAnimation { duration: Anim.medium; easing.type: Anim.exit } }

    // hover that stays on while the pointer is over one of its buttons (Pressable's own
    // `hovered` goes off there: the button takes the hover)
    HoverHandler { id: rowHover }
    readonly property bool over: (rowHover.hovered && !dragged) || forceState === "hover"
    readonly property bool focusInside: activeFocus || scanB.activeFocus || termB.activeFocus || filesB.activeFocus
        || moreB.activeFocus || updateB.activeFocus || stopB.activeFocus
    readonly property bool focusShown: focusInside || forceState === "focus"
    // Scan, terminal and files are there
    readonly property bool open: over || focusShown || selected

    onClicked: root.edit()
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onRightClicked: root.menu(root, rowHover.hovered ? rowHover.point.position.x : padLeft + indent, rowHover.hovered ? rowHover.point.position.y : height)
    Keys.onMenuPressed: root.menu(root, padLeft + indent, height)

    DragHandler {
        id: dragH
        target: null
        dragThreshold: 12
        onActiveChanged: active ? root.dragStarted(centroid.scenePosition, centroid.pressPosition) : root.dragEnded()
        onCentroidChanged: if (active) root.dragMoved(centroid.scenePosition)
    }

    // a run's result for this server: a green glow (fine) or a shake + red outline (failed).
    // Only for a result that comes in while the row is on screen and a run is going: a row
    // that is (re)built starts with the last run's result, that isn't news
    readonly property string result: ServerRuns.resultOf(name)
    property bool ready: false
    Component.onCompleted: ready = true
    onResultChanged: {
        if (!ready || !ServerRuns.anyBusy) return
        if (["ok", "up-to-date", "healthy"].includes(result)) glowAnim.restart()
        else if (["failed", "unreachable", "unhealthy", "rolled-back"].includes(result)) shakeAnim.restart()
    }
    SequentialAnimation {
        id: glowAnim
        PropertyAction { target: glow; property: "border.color"; value: Colors.green }
        NumberAnimation { target: glow; property: "opacity"; from: 0; to: 0.9; duration: Anim.fast; easing.type: Anim.standard }
        NumberAnimation { target: glow; property: "opacity"; to: 0; duration: Anim.slower; easing.type: Anim.exit }
    }
    SequentialAnimation {
        id: shakeAnim
        PropertyAction { target: glow; property: "border.color"; value: Colors.red }
        ParallelAnimation {
            SequentialAnimation {
                NumberAnimation { target: shakeT; property: "x"; to: -7; duration: Anim.ms(50) }
                NumberAnimation { target: shakeT; property: "x"; to: 6; duration: Anim.ms(70) }
                NumberAnimation { target: shakeT; property: "x"; to: -4; duration: Anim.ms(60) }
                NumberAnimation { target: shakeT; property: "x"; to: 2; duration: Anim.ms(50) }
                NumberAnimation { target: shakeT; property: "x"; to: 0; duration: Anim.ms(40) }
            }
            SequentialAnimation {
                NumberAnimation { target: glow; property: "opacity"; to: 0.9; duration: Anim.fast }
                PauseAnimation { duration: Anim.medium }
                NumberAnimation { target: glow; property: "opacity"; to: 0; duration: Anim.slower; easing.type: Anim.exit }
            }
        }
    }
    // held: shrinks a little and springs back (capped like ServerCard, the row is wide);
    // shakeT: a failed run
    transform: [
        Scale {
            origin.x: root.width / 2; origin.y: root.height / 2
            xScale: root.pressed ? 1 - Math.min(1 - Anim.pressScale, Tokens.space.s8 / Math.max(1, root.width)) : 1
            yScale: xScale
            Behavior on xScale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
        },
        Translate { id: shakeT },
        PressSquash { item: root; pressed: root.pressed }
    ]

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: Tokens.radius.md
        color: root.selected ? Qt.tint(Colors.card, Colors.alpha(Colors.accent, root.over ? 0.2 : 0.14))
             : root.open ? Qt.tint(Colors.card, Colors.fillHover) : Colors.card
        border.width: root.selected ? Tokens.border.control : Tokens.border.panel
        border.color: root.selected ? Colors.accent : root.over ? Colors.alpha(root.statusColor, 0.55) : Properties.cardBorder
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }
        // the status line on the left edge
        Rectangle {
            y: Tokens.space.s8
            width: Tokens.border.selected + Tokens.border.thin
            height: parent.height - 2 * Tokens.space.s8
            radius: width / 2
            color: root.statusColor
            Behavior on color { ColorAnimation { duration: Anim.medium } }
        }
    }
    FocusRing { shown: root.activeFocus || root.forceState === "focus"; controlRadius: Tokens.radius.md }
    Rectangle {
        id: glow
        anchors.fill: parent
        anchors.margins: -Tokens.border.selected
        radius: Tokens.radius.md + Tokens.border.selected
        color: "transparent"
        border.width: Tokens.border.selected
        border.color: Colors.green
        opacity: 0
    }

    // the cells used by both layouts are ServerRowWho / Num / Label / Containers / Checks /
    // StateLine / RebootBadge (each takes this row as `row`)

    // ── one line: the cells under the labels ──
    RowLayout {
        id: line
        visible: !root.twoLine
        anchors.fill: parent
        anchors.leftMargin: root.padLeft
        anchors.rightMargin: root.padRight + actions.width + root.colGap
        spacing: root.colGap

        ServerRowWho { row: root; visible: root.has("name"); Layout.preferredWidth: root.colWidth("name"); Layout.minimumWidth: root.colWidth("name"); Layout.maximumWidth: root.colWidth("name") }
        ServerRowLabel {
            visible: root.has("os")
            Layout.preferredWidth: root.colWidth("os"); Layout.minimumWidth: root.colWidth("os"); Layout.maximumWidth: root.colWidth("os")
            text: root.info.osName ? root.info.osName.replace(/ GNU\/Linux| \(.*\)$/g, "") : "–"
            color: root.info.osName ? Colors.textSecondary : Colors.textDisabled
            opacity: root.dead ? 0.6 : 1
        }
        ServerRowNum { row: root; visible: root.has("packages"); Layout.preferredWidth: root.colWidth("packages"); Layout.minimumWidth: root.colWidth("packages"); Layout.maximumWidth: root.colWidth("packages"); n: root.info.packages ?? 0 }
        ServerRowNum { row: root; visible: root.has("security"); Layout.preferredWidth: root.colWidth("security"); Layout.minimumWidth: root.colWidth("security"); Layout.maximumWidth: root.colWidth("security"); n: root.info.security ?? 0; tone: Colors.red }
        Item {
            visible: root.has("containers")
            Layout.preferredWidth: root.colWidth("containers"); Layout.minimumWidth: root.colWidth("containers"); Layout.maximumWidth: root.colWidth("containers"); Layout.fillHeight: true
            ServerRowContainers { row: root; anchors.verticalCenter: parent.verticalCenter }
        }
        Item {
            visible: root.has("restart")
            Layout.preferredWidth: root.colWidth("restart"); Layout.minimumWidth: root.colWidth("restart"); Layout.maximumWidth: root.colWidth("restart"); Layout.fillHeight: true
            ServerRowRebootBadge { row: root; anchors.verticalCenter: parent.verticalCenter }
            ServerRowLabel {
                id: restartL
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width)
                visible: !root.reboot
                text: root.restartPending > 0 ? root.plural(root.restartPending, "container", "containers") : "–"
                color: root.restartPending > 0 ? Colors.orange : Colors.textDisabled
                HoverHandler { id: restartHover }
                HoverTip {
                    shown: restartHover.hovered && root.restartPending > 0
                    text: root.plural(root.restartPending, "container has", "containers have") + " the new image downloaded and still "
                        + (root.restartPending === 1 ? "runs" : "run") + " the old one: restart from the details"
                }
            }
        }
        Item {
            visible: root.has("checks")
            Layout.preferredWidth: root.colWidth("checks"); Layout.minimumWidth: root.colWidth("checks"); Layout.maximumWidth: root.colWidth("checks"); Layout.fillHeight: true
            ServerRowChecks { row: root; anchors.verticalCenter: parent.verticalCenter }
        }
        // State takes what is left and never pushes the fixed columns: its text is cut instead
        ServerRowStateLine { row: root; visible: root.has("state"); Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.minimumWidth: 0 }
        Item { visible: !root.has("state"); Layout.fillWidth: true }
    }

    // ── two lines (narrow): name, state and buttons, then the numbers with their words ──
    Column {
        id: lines
        visible: root.twoLine
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: root.padLeft; anchors.rightMargin: root.padRight
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.space.s2
        RowLayout {
            width: parent.width - actions.width - Tokens.space.s8
            height: root.btn
            spacing: Tokens.space.s8
            ServerRowWho { row: root; fill: false; Layout.minimumWidth: root.indent + Tokens.space.s32; Layout.maximumWidth: implicitWidth }
            ServerRowRebootBadge { row: root; visible: opacity > 0 && root.twoLine }
            ServerRowStateLine { row: root; Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.minimumWidth: 0 }
        }
        Row {
            x: root.indent
            width: parent.width - x
            height: Tokens.space.s16
            spacing: Tokens.space.s14
            clip: true
            ServerRowNum { row: root; anchors.verticalCenter: parent.verticalCenter; n: root.info.packages ?? 0; one: "package"; many: "packages" }
            ServerRowContainers { row: root; anchors.verticalCenter: parent.verticalCenter; words: true }
            ServerRowNum { row: root; anchors.verticalCenter: parent.verticalCenter; n: root.info.security ?? 0; one: "security"; many: "security"; tone: Colors.red }
            ServerRowLabel {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.restartPending > 0
                text: "\u{F0709} " + root.restartPending + " restart"
                color: Colors.orange
            }
            ServerRowChecks { row: root; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // ── the buttons: [Scan, terminal, files] · "…" · Update… / Stop ──
    // Fixed places from the right: the slot of Update… / Stop keeps its room when it is empty,
    // so "…" sits at the same x on every row and nothing moves when the pointer comes.
    Item {
        id: actions
        anchors.right: parent.right
        anchors.rightMargin: root.padRight
        y: root.twoLine ? lines.y : 0
        height: root.twoLine ? root.btn : parent.height
        width: hoverBtns.width + Tokens.space.s4 + root.btn + Tokens.space.s6 + slot.width

        Row {
            id: hoverBtns
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: moreB.left
            anchors.rightMargin: Tokens.space.s4
            width: 3 * root.btn + 2 * spacing
            layoutDirection: Qt.RightToLeft
            spacing: Tokens.space.s2
            opacity: root.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
            IconButton {
                id: filesB
                implicitWidth: root.btn; implicitHeight: root.btn; iconSize: Tokens.icon.sm
                visible: root.server.sftp === true
                icon: "\u{F024B}"; tooltip: "Files (SFTP)"
                onClicked: ServerStore.sftp(root.name)
            }
            IconButton {
                id: termB
                implicitWidth: root.btn; implicitHeight: root.btn; iconSize: Tokens.icon.sm
                icon: "\u{F018D}"; tooltip: "Terminal (SSH)"
                onClicked: ServerStore.ssh(root.name)
            }
            IconButton {
                id: scanB
                implicitWidth: root.btn; implicitHeight: root.btn; iconSize: Tokens.icon.sm
                visible: !root.archived
                icon: "\u{F0437}"; tooltip: "Scan"
                busy: root.working && root.task.mode === "scan"
                onClicked: ServerRuns.scanAll([root.name])
            }
        }
        IconButton {
            id: moreB
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: slot.left
            anchors.rightMargin: Tokens.space.s6
            implicitWidth: root.btn; implicitHeight: root.btn; iconSize: Tokens.icon.sm
            icon: "\u{F01D8}"; tooltip: "More"
            onClicked: root.menu(this, width / 2, height)
        }
        Item {
            id: slot
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            readonly property Item shown: root.working ? stopB : root.waits ? updateB : null
            width: Math.max(stopB.implicitWidth, updateB.implicitWidth)
            height: root.btn
            // a task is on it: stop this server only (a wait ends right away, a running install finishes first)
            ActionButton {
                id: stopB
                anchors.right: parent.right
                implicitHeight: root.btn
                variant: "ghost"
                icon: "\u{F073A}"
                text: "Stop"
                tooltip: "Stop this server's task (a wait ends right away, a running install finishes first)"
                interactive: root.working && root.task.canStop !== false
                opacity: slot.shown === stopB ? (interactive ? 1 : Tokens.alpha.disabled) : 0
                visible: opacity > 0
                onClicked: ServerRuns.stopTask(root.task.runId, root.name)
            }
            ActionButton {
                id: updateB
                anchors.right: parent.right
                implicitHeight: root.btn
                icon: "\u{F06B0}"
                text: "Update…"
                opacity: slot.shown === updateB ? 1 : 0
                visible: opacity > 0
                onClicked: root.updateRequested(this)
            }
        }
    }
    // the room the buttons take (the list sizes the `actions` column with it)
    readonly property real actionsWidth: actions.width
}
