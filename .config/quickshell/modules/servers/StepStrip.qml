import QtQuick
import qs.components
import qs.services

// The steps of a task on one server, as a row of marks: done = a green dot, left out =
// a hollow ring, the one it is on = a pill with its number and name, still to come = a
// faint dot. The steps come from the run model (ServerRuns: per[name].steps).
//
//   StepStrip { steps: p.steps }            // [{ key, name, state: "done" | "skip" | "now" | "later" }]
//   StepStrip { steps: p.steps; quiet: true }   // the server waits: the pill is grey
//   Layout.preferredWidth: strip.fullWidth   // the room its widest state needs (longest name as the pill)
Row {
    id: root

    property var steps: []
    property bool labels: true              // false: the current step is a longer dot without its name
    property bool quiet: false              // grey instead of the accent (a server that waits)

    readonly property int count: (steps ?? []).length
    readonly property int dot: Tokens.space.s8
    readonly property int pill: Tokens.space.s20
    readonly property color tone: quiet ? Colors.textMuted : Colors.accent
    function label(i) { return (i + 1) + " " + (steps[i]?.name ?? "") }
    readonly property real fullWidth: {
        if (!count) return 0
        let w = dot * 2
        if (labels) for (let i = 0; i < count; i++) w = Math.max(w, Math.ceil(fm.advanceWidth(label(i))) + 2 * Tokens.space.s8)
        return w + (count - 1) * (dot + spacing)
    }
    readonly property var words: ({ done: "done", skip: "left out", now: "running now", later: "still to come" })

    spacing: Tokens.space.s4
    height: pill

    FontMetrics { id: fm; font.pixelSize: Tokens.font.caption; font.bold: true; font.family: Properties.fontFamily }

    Repeater {
        // (a number, not the array: the marks stay and animate when the steps move on)
        model: root.count
        Rectangle {
            id: mark
            required property int index
            readonly property var step: root.steps[index] ?? ({})
            readonly property string at: step.state ?? "later"
            readonly property bool now: at === "now"
            anchors.verticalCenter: parent.verticalCenter
            width: now ? (root.labels ? Math.ceil(name.implicitWidth) + 2 * Tokens.space.s8 : root.dot * 2) : root.dot
            height: now && root.labels ? root.pill : root.dot
            radius: height / 2
            color: now ? Colors.alpha(root.tone, 0.2) : at === "skip" ? "transparent" : at === "done" ? Colors.green : Colors.fade(0.16)
            border.width: now || at === "skip" ? Tokens.border.thin : 0
            border.color: now ? Colors.alpha(root.tone, 0.6) : Colors.line(0.28)
            Behavior on width { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            Behavior on height { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            Behavior on color { ColorAnimation { duration: Anim.normal } }
            Text {
                id: name
                anchors.centerIn: parent
                visible: opacity > 0
                opacity: mark.now && root.labels ? 1 : 0
                text: root.label(mark.index)
                color: root.tone
                font.pixelSize: Tokens.font.caption
                font.bold: true
                font.family: Properties.fontFamily
                font.features: Tokens.font.tnum
                Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
            }
            HoverHandler { id: hover }
            HoverTip { text: root.label(mark.index) + ": " + (root.words[mark.at] ?? ""); shown: hover.hovered }
        }
    }
}
