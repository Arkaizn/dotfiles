import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "lib/FmFormat.js" as FmFormat
import "lib/FmProgress.js" as FmProgress

// The toolbar's operations button (shown while something runs, and a minute
// after): a bar of the overall progress under it; click → each operation with
// its progress, speed, time left, pause / resume, stop.
//   JobsButton { ops }
// Bars only move forward (FmProgress: shown), rows live as long as their job
// (a progress line changes values, never rebuilds a row): spec 001.
IconButton {
    id: root

    property Item backdrop: null          // shown blurred behind its popover (the window's content)

    required property var ops
    readonly property var running: ops.jobs.filter(j => j.state === "running")
    // the toolbar's bar: the running jobs plus those that ended while they ran (as full),
    // so one finishing doesn't pull the bar back; only a new job may
    readonly property real fraction: {
        const from = Math.min(...running.map(j => j.started))
        return FmProgress.aggregate(ops.jobs.filter(j => j.state === "running" || (j.doneAt ?? 0) >= from))
    }

    visible: ops.jobs.length > 0
    icon: running.length ? "󰇚" : "󰄬"
    active: pop.opened
    tooltip: running.length ? running.length + (running.length === 1 ? " operation running" : " operations running") : "Recent operations"
    onClicked: pop.opened ? pop.close() : pop.open()

    // a new operation from this window: show where its progress is
    property int _seen: 0
    Connections {
        target: root.ops
        function onJobsChanged() {
            const n = root.ops.jobs.length
            if (n > root._seen && root.ops.jobs[n - 1]?.state === "running" && root.visible) pulse.restart()
            root._seen = n
            root._sync()
        }
    }
    Component.onCompleted: _sync()

    // the popup's rows: one per job id, newest first; only a new or a gone job changes it
    ListModel { id: rows }
    function _sync() {
        const ids = root.ops.jobs.map(j => j.id)
        for (let i = rows.count - 1; i >= 0; i--)
            if (!ids.includes(rows.get(i).jobId)) rows.remove(i)
        const have = []
        for (let i = 0; i < rows.count; i++) have.push(rows.get(i).jobId)
        for (const id of ids)
            if (!have.includes(id)) rows.insert(0, { jobId: id })
    }
    SequentialAnimation {
        id: pulse
        NumberAnimation { target: root; property: "scale"; to: 1.15; duration: Anim.fast; easing.type: Anim.standard }
        NumberAnimation { target: root; property: "scale"; to: 1; duration: Anim.normal; easing.type: Anim.pop }
    }

    Rectangle {
        visible: root.running.length > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.space.s4
        height: Tokens.space.s2
        radius: Tokens.radius.xs
        color: Colors.fade(0.12)
        Rectangle {
            // the fraction animates (not the width): a new layout width doesn't slide, and a
            // Behavior skips the first value, so nothing grows up from zero
            property real f: root.fraction
            Behavior on f { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            width: parent.width * f
            height: parent.height
            radius: parent.radius
            color: Colors.accent
        }
    }

    function detail(j) { return FmProgress.detail(j, b => Format.bytes(b)) }

    Popup {
        id: pop
        scale: AppZoom.at(root)
        transformOrigin: Popup.TopRight
        x: root.width - width
        y: root.height + Tokens.space.s6
        width: Tokens.size.row * 9
        padding: Tokens.space.s10
        background: PopoverBackground { backdrop: root.backdrop }
        // a press on its own button doesn't close it: the click then closes it (toggle, no reopen)
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Anim.fast; easing.type: Anim.standard }
            NumberAnimation { property: "scale"; from: 0.96 * AppZoom.at(root); to: AppZoom.at(root); duration: Anim.fast; easing.type: Anim.standard }
        }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Anim.instant } }

        contentItem: ColumnLayout {
            id: list
            spacing: Tokens.space.s10
            Text {
                text: "OPERATIONS"
                color: Colors.fade(0.4)
                font.pixelSize: Tokens.font.micro
                font.bold: true
                font.letterSpacing: 0.6
                font.family: Properties.fontFamily
            }
            Repeater {
                model: rows
                ColumnLayout {
                    id: job
                    required property int jobId
                    // the job's current values; {} for the moment it is gone and its row not yet
                    readonly property var modelData: { root.ops.jobs; return root.ops.job(jobId) ?? ({}) }
                    Layout.fillWidth: true
                    spacing: Tokens.space.s4
                    readonly property bool live: modelData.state === "running"
                    readonly property bool flushing: live && modelData.phase === "flush"
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s6
                        Text {
                            Layout.fillWidth: true
                            text: job.modelData.label ?? ""
                            color: Colors.fade(0.88)
                            font.pixelSize: Tokens.font.small
                            font.family: Properties.fontFamily
                            elide: Text.ElideMiddle
                            textFormat: Text.PlainText
                        }
                        IconButton {
                            visible: job.live && !job.flushing
                            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
                            icon: job.modelData.paused ? "󰐊" : "󰏤"
                            tooltip: job.modelData.paused ? "Go on" : "Pause"
                            onClicked: root.ops.pause(job.modelData.id, !job.modelData.paused)
                        }
                        IconButton {
                            // finishing can't be stopped: the files are complete already
                            visible: !job.flushing
                            implicitWidth: Tokens.size.controlSmall; implicitHeight: Tokens.size.controlSmall; iconSize: Tokens.icon.sm
                            icon: "󰅖"
                            tooltip: job.live ? "Stop" : "Remove from the list"
                            onClicked: job.live ? root.ops.cancel(job.modelData.id) : root.ops.forget(job.modelData.id)
                        }
                    }
                    Rectangle {
                        visible: job.live
                        Layout.fillWidth: true
                        implicitHeight: Tokens.space.s4
                        radius: height / 2
                        color: Colors.fade(0.1)
                        Rectangle {
                            // only forward (shown never drops); the fraction animates, see the toolbar bar
                            property real f: Math.min(1, job.modelData.shown ?? 0)
                            Behavior on f { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                            width: parent.width * f
                            height: parent.height
                            radius: parent.radius
                            color: job.modelData.paused || job.modelData.stalled ? Colors.warning : Colors.accent
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: { return root.detail(job.modelData) + (job.live && !job.flushing && job.modelData.current ? "  ·  " + FmFormat.shown(job.modelData.current) : "") }
                        color: job.modelData.state === "failed" ? Colors.danger : job.live && job.modelData.stalled ? Colors.warning : Colors.fade(0.5)
                        font.pixelSize: Tokens.font.caption
                        font.family: Properties.fontFamily
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }
}
