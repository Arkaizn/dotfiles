import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services
import "../../services/lib/ServerLogic.js" as ServerLogic

// The update confirmation: what happens on every server (the eight steps), which server
// when (the wave groups of servers.json), and the choices for this update. Nothing
// starts until "Update N servers" is pressed (ServerRuns.start: it starts at once, next
// to whatever runs; a server that is busy with another changing task waits for it).
// Four kinds:
//   custom     per server: skip / security / packages / containers / everything
//              (preselected from Settings → Servers → Update defaults); one update per
//              choice, all started together
//   security   just the security packages (Arch servers: the full upgrade, it has no
//              safe partial one); containers and other packages stay
//   all        everything pending: packages, containers
//   critical   everything, but only on servers with security updates or a reboot waiting
//              (the id stays "critical": IPC confirmUpdate and the notifications use it)
//   UpdateDialog { id: u }   u.start("security", ["r-arch1"])   (servers: [] = every one that has something)
Modal {
    id: root

    // (never wider than the window: at its narrowest the rows wrap instead of being cut off)
    cardWidth: Math.min(Tokens.size.row * 23, root.width - 2 * Tokens.space.s24)
    // a narrow window: one server per line, the steps in two rows, the kinds under the title
    readonly property bool narrow: cardWidth < Tokens.size.row * 17
    property string kind: "all"
    property var picked: []                 // server names (security / all / critical)
    property var choice: ({})               // custom: { name: "skip" | "security" | "os" | "containers" | "all" }
    property string reboot: ServerStore.prefs.rebootMode === "auto" ? "auto" : "none"
    property string snapshot: ServerStore.snapshotMode
    property string snapshotFail: ServerStore.snapshotFail
    // what this update would work on: names (custom: the ones that aren't skipped)
    readonly property var chosen: kind === "custom" ? ServerStore.active.map(s => s.name).filter(n => (choice[n] ?? "skip") !== "skip") : picked
    readonly property bool anyGuest: chosen.some(n => !!ServerStore.get(n)?.guest)
    // custom: one update per choice
    readonly property var runOrder: ["all", "os", "containers", "security"]
    readonly property var runs: kind !== "custom" ? [] : runOrder.map(c => ({ only: c, servers: chosen.filter(n => choice[n] === c) })).filter(r => r.servers.length)
    // opened for some servers (a card, a group, a selection): the others stay folded away
    property var asked: []
    property bool showOthers: false
    function other(name) { return asked.length > 0 && !asked.includes(name) && !showOthers && !chosen.includes(name) }
    readonly property int otherCount: candidates.filter(s => other(s.name)).length

    readonly property var kinds: [{ label: "Everything", value: "all" }, { label: "Security only", value: "security" },
                                  { label: "Security or reboot", value: "critical" }, { label: "Choose per server", value: "custom" }]

    function needs(name, k) {
        const i = ServerStore.info[name]
        if (!i || i.reachable === false) return false
        if (k === "security") return i.security > 0
        if (k === "critical") return i.critical
        return i.packages + i.containers + (i.aioNew ?? 0) > 0 || i.reboot
    }
    // the servers this kind can update (archived never); custom: every one
    readonly property var candidates: kind === "custom" ? ServerStore.active
                                    : ServerStore.active.filter(s => needs(s.name, kind) || picked.includes(s.name))

    function start(k, servers) {
        kind = ["custom", "security", "all", "critical"].includes(k) ? k : "all"
        showIdle = false
        showOthers = false
        asked = servers && servers.length ? servers.slice() : []
        snapshot = ServerStore.snapshotMode
        snapshotFail = ServerStore.snapshotFail
        if (kind === "custom") {
            const asked = servers && servers.length ? servers : null
            const c = {}
            for (const s of ServerStore.active) {
                let v = ServerStore.updateChoiceFor(s.name)
                if (asked) {
                    // selected by hand: those are updated (their default, or everything), the rest skipped
                    if (!asked.includes(s.name)) v = "skip"
                    else if (v === "skip" && ServerStore.info[s.name]?.reachable !== false) v = "all"
                }
                c[s.name] = v
            }
            choice = c
        } else {
            picked = (servers && servers.length ? servers : ServerStore.active.map(s => s.name)).filter(n => needs(n, kind))
            if (servers && servers.length && picked.length === 0) picked = servers.slice()    // asked for these: show them anyway
        }
        open()
    }
    function toggle(name) { picked = picked.includes(name) ? picked.filter(n => n !== name) : picked.concat([name]) }
    function setChoice(name, v) { const c = Object.assign({}, choice); c[name] = v; choice = c }
    function setAll(v) {
        const c = {}
        for (const s of ServerStore.active) c[s.name] = v === "defaults" ? ServerStore.updateChoiceFor(s.name)
                                                       : v === "pending" ? ServerStore.pendingChoice(s.name) : v
        choice = c
    }
    // switching between the quick kinds and custom keeps what was ticked
    function switchKind(v) {
        if (v === kind) return
        if (v === "custom") {
            const c = {}
            for (const s of ServerStore.active)
                c[s.name] = picked.includes(s.name) ? (kind === "security" ? "security" : "all") : "skip"
            choice = c
        } else {
            const from = kind === "custom" ? chosen : picked
            picked = from.filter(n => needs(n, v))
        }
        kind = v
    }
    // custom: the choices as the defaults of those servers (Settings → Servers shows them)
    function saveDefaults() {
        const m = Object.assign({}, ServerStore.prefs.updatePer ?? {})
        for (const s of ServerStore.active) {
            const v = choice[s.name] ?? "skip"
            // the same as the general default: no own entry
            if (v === ServerStore.updateDefault) delete m[s.name]; else m[s.name] = v
        }
        ServerStore.setPref("updatePer", m)
        saved.restart()
    }
    Timer { id: saved; interval: 1800 }

    // what an update of this server does, for this kind / choice
    function summary(name, what) {
        const i = ServerStore.info[name] ?? {}
        const k = what ?? kind
        const parts = []
        if (i.reachable === false) return "not reachable"
        if (!i.scanOk) parts.push(i.scanned ? "last scan failed" : "not scanned yet")
        if (k === "skip") return parts.join("  ·  ") || "not updated"
        const pk = (i.packages ?? 0) + " package" + (i.packages === 1 ? "" : "s")
        const ct = (i.containers ?? 0) + " container" + (i.containers === 1 ? "" : "s")
        if (k === "security") {
            parts.push((i.security ?? 0) + " security package" + (i.security === 1 ? "" : "s"))
            if (i.pm === "pacman") parts.push("Arch: full upgrade (" + pk + ")")
        } else if (k === "os") {
            if (i.packages) parts.push(pk + (i.security ? " (" + i.security + " security)" : ""))
            if (i.containers) parts.push("containers stay")
        } else if (k === "containers") {
            if (i.containers) parts.push(ct)
            if (i.packages) parts.push("packages stay")
        } else {
            if (i.packages) parts.push(pk + (i.security ? " (" + i.security + " security)" : ""))
            if (i.containers) parts.push(ct)
        }
        if (i.reboot && k !== "containers") parts.push("reboot needed")
        if (i.stale) parts.push("scan is out of date")
        return parts.join("  ·  ") || "nothing pending at the last scan"
    }
    function notes(name, what) {
        const s = ServerStore.get(name), i = ServerStore.info[name] ?? {}
        const k = what ?? kind
        const n = []
        if (k === "skip") return ""
        const withCt = k !== "security" && k !== "os" && (i.containers ?? 0) > 0 && i.ctMode === "update"
        const withPk = k !== "containers" && (k === "security" ? (i.security ?? 0) > 0 : (i.packages ?? 0) > 0)
        const withPlain = k !== "security" && k !== "os" && (i.plainNew ?? 0) > 0 && s?.plainContainers && i.ctMode === "update"
        const withAio = k !== "security" && k !== "os" && (i.aioNew ?? 0) > 0
        // (only downloading images changes nothing that runs: no snapshot for that)
        if (s?.guest && (withCt || withPk || withPlain || withAio)) n.push(root.snapshot === "off" || s.noSnapshot ? "no snapshot" + (s.noSnapshot && root.snapshot !== "off" ? " (off for this server" + (s.noSnapshotReason ? ": " + s.noSnapshotReason : "") + ")" : "")
                                                       : "󰆓 snapshot on " + s.guest.node + " first" + (root.snapshot === "drop" ? ", deleted if it passes" : ""))
        // its snapshot needs the Proxmox host: say so now when that can't be reached
        if (s?.guest && root.snapshot !== "off" && !s.noSnapshot) {
            const h = ServerStore.info[s.guest.node]
            if (!ServerStore.get(s.guest.node)) n.push("⚠ its host " + s.guest.node + " isn't in the list: the snapshot will fail")
            else if (h && (h.reachable === false || (h.scanned && !h.scanOk))) n.push("⚠ " + s.guest.node + " can't be reached: the snapshot will fail"
                                                                                       + (root.snapshotFail === "skip" ? " and this server is skipped" : ""))
        }
        if (k !== "security" && k !== "os" && (i.containers ?? 0) > 0 && i.ctMode === "pull") n.push("containers: images only downloaded, nothing restarts")
        if (k !== "security" && k !== "os" && (i.plainNew ?? 0) > 0 && s?.plainContainers && i.ctMode === "update") n.push(i.plainNew + " plain " + (i.plainNew === 1 ? "container" : "containers") + " through Watchtower")
        if (withAio) n.push("Nextcloud AIO through its own update script (stops and starts all of it, takes minutes)")
        else if (k !== "security" && k !== "os" && (i.aioWaiting ?? 0) > 0) n.push("Nextcloud AIO left alone (Edit → Nextcloud AIO)")
        // what goes down, and when (the things one wants to know before pressing the button)
        const mayReboot = root.reboot === "auto" && !i.proxmox && !s?.noReboot && k !== "containers" && (withPk || i.reboot)
        if (withCt) n.push("restarts " + i.containers + (i.containers === 1 ? " container" : " containers") + (mayReboot ? " (once, with the reboot if there is one)" : ""))
        if (mayReboot) n.push(i.reboot ? "reboots" : "reboots if the update needs it")
        else if (i.reboot && !i.proxmox && !s?.noReboot && k !== "containers") n.push("the reboot it needs stays for you")
        const ahead = root.waitsFor(name)
        if (ahead.length) n.push("waits for " + ahead.join(", ") + " (updating now, an earlier wave)")
        if (i.proxmox) n.push("Proxmox: never rebooted automatically")
        else if (s?.noReboot) n.push("never rebooted automatically")
        if ((s?.excludeContainers ?? []).length && k !== "security" && k !== "os") n.push("skips " + s.excludeContainers.join(", "))
        return n.join("  ·  ")
    }

    // servers of an earlier wave that a running update is still working on: this one waits for them
    function waitsFor(name) {
        const waves = ServerStore.data.waves ?? []
        const mine = waves.findIndex(w => w.includes(name))
        if (mine <= 0) return []
        const early = waves.slice(0, mine).reduce((a, w) => a.concat(w), [])
        return ServerRuns.busyRuns.filter(r => r.mode === "update").reduce((a, r) => a.concat(r.servers.filter(x => early.includes(x) && (r.per[x]?.status ?? "") === "" && !a.includes(x))), [])
    }
    // custom: servers with nothing waiting and nothing chosen are folded away
    property bool showIdle: false
    function idle(name) {
        const i = ServerStore.info[name] ?? {}
        return (choice[name] ?? "skip") === "skip" && i.reachable !== false && (i.packages ?? 0) + (i.containers ?? 0) === 0 && !i.reboot
    }
    readonly property int idleCount: kind === "custom" ? ServerStore.active.filter(s => idle(s.name)).length : 0

    // servers a running update is working on right now: the new one waits for them
    readonly property var clash: ServerRuns.busyRuns.filter(r => r.mode === "update").reduce((a, r) => a.concat(r.servers.filter(s => root.chosen.includes(s) && (r.per[s]?.status ?? "") === "" && !a.includes(s))), [])
    function go() {
        const o = { reboot: root.reboot, snapshot: root.snapshot, snapshotFail: root.snapshotFail }
        if (root.kind === "custom")
            for (const r of root.runs) ServerRuns.start("update", r.servers, Object.assign({ only: r.only === "all" ? "" : r.only }, o))
        else ServerRuns.start("update", root.picked, Object.assign({ only: root.kind === "security" ? "security" : "" }, o))
        ServerStore.selecting = false
        root.close()
    }

    readonly property string count: chosen.length === 1 ? chosen[0] : chosen.length + " servers"
    readonly property string title: chosen.length === 0 ? "Update servers"
        : ({ custom: "Update " + count + ", your choice per server", security: "Security updates on " + count, all: "Update " + count,
             critical: "Update " + count + " with security updates or a reboot" })[kind]
    readonly property string subtitle: "Nothing starts until you press Update.  "
        + (kind === "custom" ? "Your defaults are preselected (Settings → Servers)."
           : kind === "security" ? "Only the security packages; containers and other packages stay."
           : "Packages and containers; rolled back if the update breaks something.")

    // ── the eight steps, with what this update makes of each ──
    readonly property bool withContainers: kind === "custom" ? runs.some(r => r.only === "all" || r.only === "containers") : kind !== "security"
    readonly property bool withPackages: kind === "custom" ? runs.some(r => r.only !== "containers") : true
    readonly property var steps: ServerLogic.steps("update", true).map(s => {
        const off = s.key === "snapshot" ? snapshot === "off" || !anyGuest
                  : s.key === "images" || s.key === "containers" ? !withContainers
                  : s.key === "packages" ? !withPackages
                  : s.key === "reboot" ? reboot !== "auto" : false
        const text = s.key === "look" ? "The server is scanned again first"
                   : s.key === "checks" ? "What already fails is not blamed on the update"
                   : s.key === "snapshot" ? (snapshot === "off" ? "Off this time" : !anyGuest ? "No Proxmox guest among them"
                                             : snapshot === "drop" ? "Of each Proxmox guest; deleted when the update passes" : "Of each Proxmox guest; kept as a way back")
                   : s.key === "images" ? (withContainers ? "New container images are downloaded" : "Containers stay as they are")
                   : s.key === "containers" ? (withContainers ? (reboot === "auto" ? "Recreated; with a reboot coming, right before it" : "Recreated on the new images") : "Containers stay as they are")
                   : s.key === "packages" ? (!withPackages ? "Packages stay as they are" : kind === "security" ? "Only the security packages" : "Installed")
                   : s.key === "reboot" ? (reboot === "auto" ? "Only if needed and allowed" : "Not this time; a needed one is reported")
                   : "Health checks again; asks you if the update broke something"
        return { key: s.key, name: s.name, off: off, text: text }
    })

    // ── which server when: one row per wave that has servers here ──
    function shownIn(name) { return !other(name) && (kind !== "custom" || showIdle || !idle(name)) }
    readonly property var shownNames: candidates.map(s => s.name).filter(n => shownIn(n))
    readonly property var plan: {
        const groups = ServerStore.waveGroups ?? []
        // (group names only when the servers shown sit in more than one group)
        const many = groups.filter(g => g.some(w => w.some(n => shownNames.includes(n)))).length > 1
        const out = [], listed = []
        let wn = 0, lastWave = 0
        groups.forEach((g, gi) => {
            const mine = g.map(w => w.filter(n => shownNames.includes(n)))
            const rows = mine.filter(w => w.length).length
            let first = true
            g.forEach((w, wi) => {
                wn++
                const names = mine[wi]
                for (const n of names) listed.push(n)
                if (!names.length) return
                let how
                if (many) how = first ? (gi === 0 || !out.length ? (names.length > 1 ? "together" : rows > 1 ? "one after another" : "")
                                                    : "starts by itself after group " + out[out.length - 1].group + (rows > 1 ? ", one wave after another" + (names.length > 1 ? "; first these, together" : "") : names.length > 1 ? ", together" : ""))
                                      : "then" + (names.length > 1 ? ", together" : "")
                else how = (names.length > 1 ? "together" : "alone") + (lastWave ? ", after wave " + lastWave : "")
                out.push({ title: many ? (first ? "Group " + (gi + 1) : "") : "Wave " + wn, how: how, names: names, group: gi + 1 })
                first = false
                lastWave = wn
            })
        })
        const rest = shownNames.filter(n => !listed.includes(n))
        if (rest.length) out.push({ title: out.length ? "After the waves" : "", how: out.length ? "in no wave" + (rest.length > 1 ? ", together" : "") : "", names: rest, group: 0 })
        return out
    }
    // the chosen ones sit in more than one group: say how the second starts
    readonly property bool spansGroups: { const g = []; for (const n of chosen) { const x = ServerStore.groupOfServer(n); if (x > 0 && !g.includes(x)) g.push(x) } return g.length > 1 }
    readonly property string leftOut: {
        const out = ServerStore.active.filter(s => !candidates.some(c => c.name === s.name))
                               .map(s => s.name + (ServerStore.info[s.name]?.reachable === false ? " (not reachable)" : kind === "security" ? " (no security updates)" : " (nothing waiting)"))
        return out.length ? "Not in it: " + out.slice(0, 6).join(", ") + (out.length > 6 ? " and " + (out.length - 6) + " more" : "") + ".  " : ""
    }

    ColumnLayout {
        id: outer
        width: parent.width
        spacing: Tokens.space.s12

        ColumnLayout {
            id: top
            Layout.fillWidth: true
            spacing: Tokens.space.s12

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s12
                Rectangle {
                    readonly property color tone: root.kind === "security" ? Colors.orange : root.kind === "critical" ? Colors.warning : Colors.accent
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: Tokens.size.controlLarge; implicitHeight: Tokens.size.controlLarge; radius: Tokens.radius.xl
                    color: Colors.tint(tone, 0.14)
                    Text { anchors.centerIn: parent; text: root.kind === "custom" ? "\u{F0486}" : root.kind === "all" ? "\u{F06B0}" : "\u{F0483}"; color: parent.tone
                           font.pixelSize: Tokens.font.title; font.family: Properties.fontFamily }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.space.s1
                    Text {
                        Layout.fillWidth: true
                        text: root.title
                        color: Colors.ink; font.pixelSize: Tokens.font.subtitle; font.bold: true; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.subtitle
                        color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                    }
                }
                Segmented {
                    visible: !root.narrow
                    Layout.alignment: Qt.AlignTop
                    small: true
                    options: root.kinds
                    value: root.kind
                    onEdited: v => root.switchKind(v)
                }
                IconButton { Layout.alignment: Qt.AlignTop; icon: "\u{F0156}"; tooltip: "Close  (Esc)"; onClicked: root.close() }
            }
            Segmented {
                visible: root.narrow
                Layout.fillWidth: true
                small: true
                options: root.kinds
                value: root.kind
                onEdited: v => root.switchKind(v)
            }

            SectionTitle { text: "On every server, in this order" }
            GridLayout {
                Layout.fillWidth: true
                columns: root.narrow ? 4 : 8
                columnSpacing: Tokens.space.s6
                rowSpacing: Tokens.space.s6
                uniformCellWidths: true
                Repeater {
                    model: root.steps.length
                    Rectangle {
                        id: tile
                        required property int index
                        readonly property var step: root.steps[index] ?? ({})
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: tileCol.implicitHeight + 2 * Tokens.space.s10
                        radius: Tokens.radius.md
                        color: step.off ? "transparent" : Colors.fillSubtle
                        border.width: Tokens.border.thin
                        border.color: Colors.lineSubtle
                        opacity: step.off ? 0.6 : 1
                        Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                        Behavior on color { ColorAnimation { duration: Anim.normal } }
                        ColumnLayout {
                            id: tileCol
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: Tokens.space.s10
                            spacing: Tokens.space.s4
                            Text {
                                Layout.fillWidth: true
                                text: (tile.index + 1) + "  " + (tile.step.name ?? "")
                                color: Colors.ink; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: tile.step.text ?? ""
                                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s8
                SectionTitle { text: "Which server when" }
                Item { Layout.fillWidth: true }
                ActionButton {
                    visible: root.otherCount > 0 || (root.showOthers && root.asked.length > 0)
                    variant: "ghost"; implicitHeight: Tokens.size.controlSmall
                    icon: root.showOthers ? "\u{F0143}" : "\u{F0140}"
                    text: root.showOthers ? "Only the ones asked for" : root.otherCount + (root.otherCount === 1 ? " more server" : " more servers") + " could be updated: show"
                    onClicked: root.showOthers = !root.showOthers
                }
                ActionButton {
                    visible: root.kind === "custom" && root.idleCount > 0
                    variant: "ghost"; implicitHeight: Tokens.size.controlSmall
                    icon: root.showIdle ? "\u{F0143}" : "\u{F0140}"
                    text: root.showIdle ? "Hide the " + root.idleCount + " with nothing waiting" : root.idleCount + (root.idleCount === 1 ? " server has" : " servers have") + " nothing waiting: show"
                    onClicked: root.showIdle = !root.showIdle
                }
            }
            // custom: set every server at once, or back to the defaults
            // (a Flow: in a narrow window the buttons go onto a second line instead of widening the dialog)
            Flow {
                Layout.fillWidth: true
                visible: root.kind === "custom"
                spacing: Tokens.space.s6
                Text { height: Tokens.size.controlSmall; verticalAlignment: Text.AlignVCenter; text: "All servers:"; color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
                ActionButton { implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F06B0}"; text: "What's pending"; tooltip: "Everything on servers where the last scan found something, the rest skipped"; onClicked: root.setAll("pending") }
                ActionButton { implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F0483}"; text: "Security"; onClicked: root.setAll("security") }
                ActionButton { implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F073A}"; text: "None"; onClicked: root.setAll("skip") }
                ActionButton { implicitHeight: Tokens.size.controlSmall; variant: "ghost"; icon: "\u{F099B}"; text: "My defaults"; tooltip: "What Settings → Servers → Update defaults says"; onClicked: root.setAll("defaults") }
                ActionButton {
                    implicitHeight: Tokens.size.controlSmall
                    variant: "ghost"
                    icon: saved.running ? "\u{F012C}" : "\u{F0193}"
                    text: saved.running ? "Saved" : "Save as defaults"
                    tooltip: "Next time these choices are preselected (change them in Settings → Servers)"
                    onClicked: root.saveDefaults()
                }
            }
        }

        // the servers by group and wave: ticked = updated (custom: a choice per server)
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(list.implicitHeight, Math.max(Tokens.size.row * 3,
                                        root.height - 2 * Tokens.space.s20 - 2 * Tokens.space.s20 - top.implicitHeight - bottom.implicitHeight - 2 * outer.spacing))
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SlimScrollBar {}
            SmoothWheel { flick: flick }
            ColumnLayout {
                id: list
                width: flick.width - (flick.contentHeight > flick.height ? Tokens.space.s14 : 0)
                spacing: Tokens.space.s8
                Repeater {
                    model: root.plan
                    GridLayout {
                        id: wave
                        required property var modelData
                        Layout.fillWidth: true
                        columns: root.narrow ? 1 : 2
                        columnSpacing: Tokens.space.s10
                        rowSpacing: Tokens.space.s4
                        ColumnLayout {
                            Layout.preferredWidth: root.narrow ? -1 : Tokens.size.row * 4
                            Layout.maximumWidth: root.narrow ? -1 : Tokens.size.row * 4
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: root.narrow ? 0 : Tokens.space.s8
                            visible: wave.modelData.title !== "" || wave.modelData.how !== ""
                            spacing: 0
                            Text {
                                visible: text !== ""
                                text: wave.modelData.title
                                color: Colors.ink; font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: wave.modelData.how
                                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                            }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: root.narrow || root.kind === "custom" ? 1 : Math.min(3, wave.modelData.names.length)
                            columnSpacing: Tokens.space.s6
                            rowSpacing: Tokens.space.s6
                            uniformCellWidths: true
                            Repeater {
                                model: root.kind === "custom" ? [] : wave.modelData.names
                                UpdateCell {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    name: modelData
                                    summary: root.summary(modelData)
                                    notes: root.notes(modelData)
                                    checked: root.picked.includes(modelData)
                                    onClicked: root.toggle(modelData)
                                }
                            }
                            Repeater {
                                model: root.kind === "custom" ? wave.modelData.names : []
                                Rectangle {
                                    id: row
                                    required property string modelData
                                    readonly property string name: modelData
                                    readonly property string c: root.choice[name] ?? "skip"
                                    readonly property bool off: ServerStore.info[name]?.reachable === false
                                    readonly property string own: ServerStore.updatePerOf(name)
                                    Layout.fillWidth: true
                                    implicitHeight: rowL.implicitHeight + 2 * Tokens.space.s8
                                    radius: Tokens.radius.md
                                    color: c !== "skip" ? Colors.tint(Colors.accent, 0.07) : Colors.fillSubtle
                                    border.width: Tokens.border.thin
                                    border.color: c !== "skip" ? Colors.alpha(Colors.accent, 0.35) : Colors.lineSubtle
                                    Behavior on color { ColorAnimation { duration: Anim.fast } }
                                    Behavior on border.color { ColorAnimation { duration: Anim.fast } }
                                    RowLayout {
                                        id: rowL
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: Tokens.space.s10
                                        anchors.rightMargin: Tokens.space.s6
                                        spacing: Tokens.space.s10
                                        Rectangle {
                                            implicitWidth: Tokens.space.s8; implicitHeight: Tokens.space.s8; radius: height / 2
                                            color: ServerStore.statusColor(row.name)
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: Tokens.space.s1
                                            Text {
                                                Layout.fillWidth: true
                                                text: row.name + (row.own ? "  ·  default " + ServerStore.choiceLabel(row.own).toLowerCase() : "")
                                                color: row.c === "skip" ? Colors.textSecondary : Colors.ink
                                                font.pixelSize: Tokens.font.small; font.bold: true; font.family: Properties.fontFamily; elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.summary(row.name, row.c)
                                                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum; elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                visible: text !== ""
                                                text: root.notes(row.name, row.c)
                                                color: text.includes("⚠") ? Colors.orange : Colors.textMuted
                                                font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                                            }
                                        }
                                        Segmented {
                                            visible: !root.narrow
                                            small: true
                                            opacity: row.off ? 0.5 : 1
                                            accessibleName: "Update of " + row.name
                                            options: ServerStore.updateChoices.map(o => ({ label: o.label, value: o.value }))
                                            value: row.c
                                            onEdited: v => root.setChoice(row.name, v)
                                        }
                                        Dropdown {
                                            visible: root.narrow
                                            Layout.preferredWidth: Tokens.size.row * 3.5
                                            opacity: row.off ? 0.5 : 1
                                            options: ServerStore.updateChoices.map(o => ({ label: o.label, value: o.value }))
                                            value: row.c
                                            onEdited: v => root.setChoice(row.name, v)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: root.shownNames.length === 0
                    Layout.leftMargin: Tokens.space.s6
                    text: root.candidates.length === 0 ? "Nothing to update for this choice at the last scan" : "Nothing waiting on the servers shown: see the fold above"
                    color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily
                }
            }
        }

        ColumnLayout {
            id: bottom
            Layout.fillWidth: true
            spacing: Tokens.space.s12

            Hint {
                visible: text !== ""
                text: root.leftOut
                      + (root.spansGroups ? "A later group starts by itself when the group before it is done, and is held if a server there fails or is rolled back.  " : "")
                      + (root.anyGuest && root.chosen.some(n => ServerStore.isHost(ServerStore.get(n))) ? "A Proxmox host is updated only while none of its guests is being updated." : "")
            }
            // this update only (the defaults are in Settings → Servers)
            Flow {
                Layout.fillWidth: true
                spacing: Tokens.space.s12
                Row {
                    spacing: Tokens.space.s8
                    Text { height: parent.height; verticalAlignment: Text.AlignVCenter; text: "Reboots"; color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
                    Segmented {
                        small: true
                        accessibleName: "Reboots: " + (root.reboot === "auto" ? "servers that need one reboot, one after the other, and must come back" : "a needed reboot is only reported")
                        options: [{ label: "Don't reboot", value: "none" }, { label: "Reboot when needed", value: "auto" }]
                        value: root.reboot
                        onEdited: v => { root.reboot = v; ServerStore.setPref("rebootMode", v) }
                    }
                }
                Row {
                    visible: root.anyGuest
                    spacing: Tokens.space.s8
                    Text { height: parent.height; verticalAlignment: Text.AlignVCenter; text: "\u{F0193}  Proxmox snapshots"; color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
                    Segmented {
                        small: true
                        accessibleName: "Proxmox snapshots"
                        options: [{ label: "Off", value: "off" }, { label: "Keep", value: "keep" }, { label: "Delete after success", value: "drop" }]
                        value: root.snapshot
                        onEdited: v => root.snapshot = v
                    }
                }
                Row {
                    visible: root.anyGuest && root.snapshot !== "off"
                    spacing: Tokens.space.s8
                    Text { height: parent.height; verticalAlignment: Text.AlignVCenter; text: "If a snapshot can't be taken"; color: Colors.textSecondary; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
                    Segmented {
                        small: true
                        accessibleName: "If a snapshot can't be taken"
                        options: [{ label: "Skip the server", value: "skip" }, { label: "Update anyway", value: "update" }]
                        value: root.snapshotFail
                        onEdited: v => root.snapshotFail = v
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s10
                Text {
                    Layout.fillWidth: true
                    text: (root.runs.length > 1 ? root.runs.length + " updates start together (" + root.runs.map(r => ServerStore.choiceLabel(r.only).toLowerCase() + " " + r.servers.length).join(", ") + ")  ·  " : "")
                          + (root.clash.length ? root.clash.slice(0, 3).join(", ") + (root.clash.length > 3 ? ", …" : "") + (root.clash.length === 1 ? " is" : " are")
                                                 + " being updated right now: " + (root.clash.length === 1 ? "it waits" : "they wait") + " for that to end, the others start at once"
                             : ServerRuns.anyBusy ? "Starts at once, next to what is running" : "Runs in the background; you can close the window")
                    color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; wrapMode: Text.Wrap
                }
                ActionButton { text: "Cancel"; variant: "ghost"; onClicked: root.close() }
                ActionButton {
                    icon: "\u{F06B0}"
                    text: "Update " + (root.chosen.length === 1 ? root.chosen[0] : root.chosen.length + " servers")
                    variant: "primary"
                    interactive: root.chosen.length > 0
                    onClicked: root.go()
                }
            }
        }
    }
}
