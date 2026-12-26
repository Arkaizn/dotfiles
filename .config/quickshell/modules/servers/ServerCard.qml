import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// One server in the Servers app, as a card: status dot and edge, logo, name; three
// tiles (packages, containers, security updates); its tags; the running task as a band
// that grows the card; the health checks as a count; Update… when something waits, Stop
// while a task runs. Top right is empty at rest: Scan / terminal / files / "…" come with
// the pointer, keyboard focus or selection. Its worst state sits as one rectangle on the
// top edge, "+N" beside it names the rest (ServerStore.badges). The list view's row is
// ServerRow.
//
//   ServerCard { server: s; onEdit: …; onMenu: (item, x, y) => …; onUpdateRequested: item => … }
Pressable {
    id: root

    required property var server
    readonly property string name: server.name
    readonly property var info: ServerStore.info[name] ?? ({})
    readonly property bool archived: server.archived

    signal edit()
    signal menu(Item item, real x, real y)
    signal updateRequested(Item item)
    // dragging it onto a group (scene coordinates; the window maps them)
    signal dragStarted(point scenePos, point grab)
    signal dragMoved(point scenePos)
    signal dragEnded()
    property bool dragged: false             // set by the window while this one is dragged

    // test only: "hover" | "focus" | "selected", OR-ed into the real state (the offscreen
    // harness has no pointer)
    property string forceState: ""

    // archive / restore / delete: shrinks away before the list changes
    readonly property bool leaving: ServerStore.leaving[name] === true

    // the task the card shows (an update wins over a scan), or null
    readonly property var task: ServerRuns.taskOf(name)
    readonly property bool working: task !== null && task !== undefined
    // worst first; the corner shows the first, "+N" the rest
    readonly property var badges: ServerStore.badges(name) ?? []
    readonly property var checkView: ServerStore.checkView(name) ?? ({ state: "none", ok: 0, total: 0, until: 0 })

    // offline / not scanned: grey · failing checks, unhealthy containers, security updates:
    // red · reboot needed: amber · updates waiting: orange · nothing to do: green
    readonly property color statusColor: ServerStore.statusColor(name)
    // Select mode (the window's Select button): a click ticks it instead of opening the details
    readonly property bool selecting: (ServerStore.selecting && !archived) || forceState === "selected"
    readonly property bool selected: (selecting && ServerStore.selection.includes(name)) || forceState === "selected"
    readonly property string statusText: working ? task.title + ": " + task.text : info.checking ? "checking…"
        : info.reachable === false ? "offline" + (info.error ? ": " + info.error.replace(/^ssh: /, "") : "")
        : info.scanned && !info.scanOk ? "online, but the scan failed: " + info.scanError.replace(/^ssh: /, "")
        : info.reachable === null || info.reachable === undefined ? "not checked yet"
        : "online" + (info.live ? "" : " at the last scan")

    // nothing known (offline, never scanned): "–" in the tiles; `faded`: the last numbers, maybe out of date
    readonly property bool dead: info.reachable === false || info.scanned !== true
    readonly property bool faded: !dead && (info.scanOk !== true || info.stale === true)
    readonly property bool narrow: width < Tokens.space.s20 * 15
    // something an update would do
    readonly property bool waits: !archived && !dead && ServerStore.pendingChoice(name) !== "skip"

    readonly property int logoSize: Tokens.size.control - Tokens.space.s2
    readonly property int iconBtn: Tokens.size.controlSmall + Tokens.space.s2
    readonly property int textBtn: Tokens.size.control - Tokens.space.s2
    readonly property int pad: Tokens.space.s14
    readonly property int gap: Tokens.space.s10

    tooltip: ""
    accessibleName: name
    focusRadius: Tokens.radius.card
    implicitHeight: col.implicitHeight + 2 * pad
    opacity: leaving ? 0 : dragged ? 0.3 : archived ? 0.6 : 1
    scale: leaving ? 0.85 : 1
    Behavior on opacity { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on scale { NumberAnimation { duration: Anim.medium; easing.type: Anim.exit } }

    // hover that stays on while the pointer is over one of its buttons (Pressable's own
    // `hovered` goes off there: the button takes the hover)
    HoverHandler { id: cardHover }
    readonly property bool over: (cardHover.hovered && !dragged) || forceState === "hover"
    readonly property bool focusInside: activeFocus || scanB.activeFocus || termB.activeFocus || filesB.activeFocus
        || moreB.activeFocus || updateB.activeFocus || stopB.activeFocus
    readonly property bool focusShown: focusInside || forceState === "focus"
    // the four buttons are there
    readonly property bool open: over || focusShown || selected

    DragHandler {
        id: dragH
        target: null
        dragThreshold: 12
        onActiveChanged: active ? root.dragStarted(centroid.scenePosition, centroid.pressPosition) : root.dragEnded()
        onCentroidChanged: if (active) root.dragMoved(centroid.scenePosition)
    }

    // a run's result for this server: a green glow (fine) or a shake + red edge (failed)
    readonly property string result: ServerRuns.resultOf(name)
    // Only for a result that comes in while this card is on screen and a run is going.
    // A card that is (re)built — at startup, on a reload, when the details pane opens and
    // the cards reflow — starts with the last run's result: that isn't news, no glow.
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
        ParallelAnimation {
            NumberAnimation { target: glow; property: "opacity"; from: 0; to: 0.9; duration: Anim.fast; easing.type: Anim.standard }
            NumberAnimation { target: glow; property: "scale"; from: 0.98; to: 1.02; duration: Anim.medium; easing.type: Anim.standard }
        }
        NumberAnimation { target: glow; property: "opacity"; to: 0; duration: Anim.slower; easing.type: Anim.exit }
    }
    SequentialAnimation {
        id: shakeAnim
        PropertyAction { target: glow; property: "border.color"; value: Colors.red }
        PropertyAction { target: glow; property: "scale"; value: 1 }
        ParallelAnimation {
            SequentialAnimation {
                NumberAnimation { target: shakeT; property: "x"; to: -7; duration: 50 }
                NumberAnimation { target: shakeT; property: "x"; to: 6; duration: 70 }
                NumberAnimation { target: shakeT; property: "x"; to: -4; duration: 60 }
                NumberAnimation { target: shakeT; property: "x"; to: 2; duration: 50 }
                NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 40 }
            }
            SequentialAnimation {
                NumberAnimation { target: glow; property: "opacity"; to: 0.9; duration: Anim.fast }
                PauseAnimation { duration: Anim.medium }
                NumberAnimation { target: glow; property: "opacity"; to: 0; duration: Anim.slower; easing.type: Anim.exit }
            }
        }
    }
    onClicked: root.edit()
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onRightClicked: root.menu(root, root.width / 2, Math.min(root.height, 40))

    // hover: lifts a little, the border brightens; held: shrinks a little and springs back
    // (capped like a wide button's hover growth); shakeT: a failed run
    transform: [
        Translate { y: root.over ? -Tokens.space.s2 : 0; Behavior on y { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } } },
        Scale {
            origin.x: root.width / 2; origin.y: root.height / 2
            xScale: root.pressed ? 1 - Math.min(1 - Anim.pressScale, Tokens.space.s8 / Math.max(1, root.width)) : 1
            yScale: xScale
            Behavior on xScale { NumberAnimation { duration: Anim.button; easing.type: Anim.standard } }
        },
        Translate { id: shakeT },
        PressSquash { item: root; pressed: root.pressed }
    ]

    Card {
        id: bg
        anchors.fill: parent
        color: root.selected ? Colors.alpha(Colors.accent, root.over ? 0.16 : 0.11) : root.over ? Colors.fillHover : Colors.card
        border.width: root.selected ? Tokens.border.control : Tokens.border.thin
        border.color: root.selected ? Colors.accent : root.over ? Colors.alpha(root.statusColor, 0.55) : Properties.cardBorder
        Behavior on color { ColorAnimation { duration: Anim.fast } }
        Behavior on border.color { ColorAnimation { duration: Anim.fast } }
        // the status line on the left edge
        Rectangle {
            x: 0; y: bg.radius
            width: 2 * Tokens.border.control; height: parent.height - 2 * bg.radius
            radius: width / 2
            color: root.statusColor
            Behavior on color { ColorAnimation { duration: Anim.medium } }
        }
    }

    Rectangle {
        id: glow
        anchors.fill: parent
        anchors.margins: -(2 * Tokens.border.control)
        radius: bg.radius + 2 * Tokens.border.control
        color: "transparent"
        border.width: Tokens.border.selected
        border.color: Colors.green
        opacity: 0
    }
    // the forced focus look (a real focus draws Pressable's own ring)
    FocusRing { shown: root.forceState === "focus" && !root.activeFocus; controlRadius: bg.radius }

    // the worst state as one rectangle on the top edge, "+N" for the others
    Row {
        id: corner
        z: 3
        anchors.right: parent.right
        anchors.rightMargin: Tokens.space.s12
        y: -Tokens.space.s10
        spacing: Tokens.space.s4
        ServerBadge {
            strong: true
            width: Math.min(implicitWidth, root.width - 2 * Tokens.space.s12 - (more.visible ? more.width + corner.spacing : 0))
            text: root.badges.length > 0 ? root.badges[0].text : ""
            tone: root.badges.length > 0 ? root.badges[0].color : ServerStore.toneColor("grey")
            tip: root.badges.length > 0 ? (root.badges[0].tip ?? "") : ""
        }
        ServerBadge {
            id: more
            strong: true
            text: root.badges.length > 1 ? "+" + (root.badges.length - 1) : ""
            tone: ServerStore.toneColor("grey")
            tip: root.badges.slice(1).map(b => b.text).join("\n")
        }
    }

    component Dot: Item {
        implicitWidth: 10; implicitHeight: 10
        Rectangle {
            id: core
            anchors.centerIn: parent
            width: Tokens.space.s8; height: width; radius: width / 2
            color: root.statusColor
            Behavior on color { ColorAnimation { duration: Anim.medium } }
        }
        // soft pulse while it's being checked
        Rectangle {
            anchors.centerIn: parent
            width: Tokens.space.s8; height: width; radius: width / 2
            color: "transparent"
            border.width: Tokens.border.control
            border.color: root.statusColor
            opacity: 0
            SequentialAnimation on scale {
                running: (root.info.checking === true || root.working) && Anim.ambient
                loops: Animation.Infinite
                NumberAnimation { from: 1; to: 2.4; duration: 900; easing.type: Anim.loop }
                PauseAnimation { duration: 200 }
            }
            SequentialAnimation on opacity {
                running: (root.info.checking === true || root.working) && Anim.ambient
                loops: Animation.Infinite
                NumberAnimation { from: 0.8; to: 0; duration: 900; easing.type: Anim.loop }
                PauseAnimation { duration: 200 }
            }
        }
        HoverTip { text: root.statusText; shown: dotArea.containsMouse }
        MouseArea { id: dotArea; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; acceptedButtons: Qt.NoButton }
    }

    function plural(n, one, many) { return n + " " + (n === 1 ? one : many) }
    // "1:20" until the engine's verify gives up (ServerRuns.now ticks while something is inside verify)
    function countdown(until) {
        const left = Math.max(0, Math.round((until - (ServerRuns.now || Date.now())) / 1000))
        return Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0")
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        anchors.leftMargin: root.pad + Tokens.space.s2
        // each part brings its own room above it, so a part that grows in grows with its gap
        spacing: 0

        // ── status, logo, name; the buttons come in beside the name (which is cut for them) ──
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s8
            Dot { visible: !root.selecting }
            SelectMark { visible: root.selecting; selected: root.selected }
            ServerLogo { name: root.name; size: root.logoSize; opacity: root.dead ? 0.5 : 1 }
            Text {
                Layout.fillWidth: true
                text: root.name
                color: root.dead ? Colors.textSecondary : Colors.ink
                font.pixelSize: Tokens.font.label
                font.bold: true
                font.family: Properties.fontFamily
                elide: Text.ElideRight
            }
            Item {
                implicitWidth: root.open ? actions.implicitWidth : 0
                implicitHeight: root.iconBtn
                Behavior on implicitWidth { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                Row {
                    id: actions
                    anchors.right: parent.right
                    spacing: Tokens.space.s4
                    opacity: root.open ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                    IconButton { id: scanB; implicitWidth: root.iconBtn; implicitHeight: root.iconBtn; iconSize: Tokens.icon.sm; icon: "\u{F0437}"
                                 tooltip: "Scan: look for updates, then run the health checks"
                                 visible: !root.archived; busy: root.working && root.task.mode === "scan"
                                 onClicked: ServerRuns.scanAll([root.name]) }
                    IconButton { id: termB; implicitWidth: root.iconBtn; implicitHeight: root.iconBtn; iconSize: Tokens.icon.sm; icon: "\u{F018D}"
                                 tooltip: "Terminal (SSH)"; onClicked: ServerStore.ssh(root.name) }
                    IconButton { id: filesB; implicitWidth: root.iconBtn; implicitHeight: root.iconBtn; iconSize: Tokens.icon.sm; icon: "\u{F024B}"
                                 tooltip: "Files (SFTP)"; visible: root.server.sftp; onClicked: ServerStore.sftp(root.name) }
                    IconButton { id: moreB; implicitWidth: root.iconBtn; implicitHeight: root.iconBtn; iconSize: Tokens.icon.sm; icon: "\u{F01D8}"
                                 tooltip: "More"; onClicked: root.menu(this, width / 2, height) }
                }
            }
        }

        // ── what waits: packages, containers, security updates ──
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.gap
            spacing: Tokens.space.s8
            ServerTile {
                Layout.fillWidth: true; Layout.preferredWidth: 1
                narrow: root.narrow; faded: root.faded
                value: root.dead ? "–" : String(root.info.packages ?? 0)
                label: root.info.packages === 1 ? "package" : "packages"
                tip: root.dead ? "" : root.plural(root.info.packages ?? 0, "package update", "package updates")
                     + (root.info.security > 0 ? ", " + root.info.security + " of them security" : "")
            }
            ServerTile {
                Layout.fillWidth: true; Layout.preferredWidth: 1
                narrow: root.narrow; faded: root.faded
                value: root.dead ? "–" : String(root.info.containers ?? 0)
                label: root.info.containers === 1 ? "container" : "containers"
                pill: !root.dead && (root.info.restartPending ?? 0) > 0 ? "\u{F0709} " + root.info.restartPending : ""
                tip: root.dead ? "" : [root.plural(root.info.containers ?? 0, "container has a new image", "containers have new images"),
                    (root.info.restartPending ?? 0) > 0 ? root.info.restartPending + (root.info.restartPending === 1 ? " container has" : " containers have")
                        + " the new image downloaded and still run" + (root.info.restartPending === 1 ? "s" : "") + " the old one: restart from the details" : ""]
                    .filter(x => x).join("\n")
            }
            ServerTile {
                Layout.fillWidth: true; Layout.preferredWidth: 1
                narrow: root.narrow; faded: root.faded
                value: root.dead ? "–" : String(root.info.security ?? 0)
                label: "security"
                tone: Colors.red
                tip: root.dead ? "" : "Security updates: most don't need a reboot; if one does, the card says so after the update"
            }
        }

        // ── tags: only when it has some ──
        ServerTags {
            Layout.fillWidth: true
            gap: root.gap
            tags: root.server.tags ?? []
            tone: ServerStore.toneColor("purple")
        }

        // ── the running task: the card grows while it runs ──
        TaskBand {
            Layout.fillWidth: true
            gap: root.gap
            task: root.task
            narrow: root.narrow
        }

        // ── health checks as a count; Update… when something waits, Stop while a task runs ──
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.gap
            Layout.preferredHeight: root.textBtn
            spacing: Tokens.space.s6
            RowLayout {
                id: checks
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.space.s6
                readonly property string st: root.info.reachable === false ? "none" : root.checkView.state
                // grey while an update is on it: its checks don't count
                readonly property bool grey: st === "updating" || st === "rechecking"
                Text {
                    visible: checks.st === "ok"
                    text: "\u{F012C}"
                    color: Colors.green
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }
                Text {
                    // at 270 px the countdown tag and Stop leave no room for the count
                    visible: text !== "" && !(root.narrow && checks.st === "rechecking")
                    text: checks.st === "none" ? (root.info.reachable === false ? "checks not run" : "no checks yet")
                        : root.checkView.total > 0 ? root.checkView.ok + "/" + root.checkView.total + (checks.grey ? "" : " ok") : ""
                    color: checks.st === "failed" ? Colors.red : checks.grey ? Colors.textDisabled
                         : checks.st === "none" ? Colors.textMuted : Colors.textSecondary
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                    font.features: Tokens.font.tnum
                    Behavior on color { ColorAnimation { duration: Anim.fast } }
                }
                ServerBadge {
                    text: checks.st === "updating" ? "updating" : checks.st === "rechecking" ? "rechecking in " + root.countdown(root.checkView.until) : ""
                    tone: ServerStore.toneColor("grey")
                    steady: checks.st === "rechecking"
                    tip: checks.st === "updating" ? "An update is running on it: its health checks don't count until it is through"
                        : "Updated: the health checks are run again until they pass. Red only when the time is over"
                }
                Item { Layout.fillWidth: true }
                HoverHandler { id: checksHover }
                HoverTip {
                    shown: checksHover.hovered && text !== "" && !checks.grey
                    text: (root.info.checks ?? []).map(c => c.name + ": " + (c.ok ? "ok" : c.detail)).join("\n")
                }
            }
            Item {
                id: slot
                readonly property Item on: root.working ? stopB : root.waits ? updateB : null
                implicitWidth: on ? on.implicitWidth : 0
                implicitHeight: root.textBtn
                Behavior on implicitWidth { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                // a run is on it: stop this server only (a stuck wait ends right away, a running install finishes first)
                ActionButton {
                    id: stopB
                    anchors.right: parent.right
                    implicitHeight: root.textBtn
                    variant: "ghost"
                    icon: "\u{F073A}"
                    text: "Stop"
                    tooltip: "Stop this server's task (a wait ends right away, a running install finishes first)"
                    opacity: slot.on === stopB ? (interactive ? 1 : Tokens.alpha.disabled) : 0
                    visible: opacity > 0
                    interactive: root.working && root.task.canStop !== false
                    onClicked: ServerRuns.stopTask(root.task.runId, root.name)
                }
                ActionButton {
                    id: updateB
                    anchors.right: parent.right
                    implicitHeight: root.textBtn
                    icon: "\u{F06B0}"
                    text: "Update…"
                    opacity: slot.on === updateB ? 1 : 0
                    visible: opacity > 0
                    onClicked: root.updateRequested(this)
                }
            }
        }
    }
}
