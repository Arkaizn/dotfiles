import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import qs.services
import qs.services.lib
import qs.components
import "../../components/outline.js" as Outline

// ── A single notification popup ──
// Delegate of NotifPopup's Repeater over Notifs.popupModel.
//
// Enter: slides in from the right (or left, `side`) while its slot grows open.
// Exit:  slides out toward its screen edge (from wherever it is, so a drag just
//        continues), then the slot collapses so the cards below move up.
// Drag toward the edge (right, left for left-side positions) past the threshold
// or click anywhere → dismiss.
Item {
    id: root

    // model roles
    required property int index
    required property int uid
    required property string appName
    required property string appIcon
    required property string glyph          // the shell's own senders, when there's no icon
    required property string image
    required property string summary
    required property string body
    required property int urgency
    required property int timeout
    required property bool closing

    // set by NotifPopup
    property var window
    property real xOffset: 0
    property real yOffset: 0
    // 1 = slides in from / is swiped out to the right, -1 = the left (popups on the left)
    property int side: 1

    readonly property int gap: 8
    readonly property real dismissThreshold: 90
    readonly property bool critical: urgency === NotificationUrgency.Critical
    readonly property var actions: Notifs.actionsFor(uid)
    // what the theme's notification look changes here (ThemeParts.LOOKS; {} with Blur): who draws the
    // fill, the ink on it, room above the card, extra left padding
    readonly property var frameLook: ThemeParts.look(Looks.parts.popups, "popups", ["frame", "numeral"])
    readonly property real frameRoom: frameLook.room ?? 0
    // the low-battery notification with a theme's HP bar (SAO: extras.hpBar): room under the text for it
    readonly property bool hpCard: (Looks.parts.extras ?? {}).hpBar === true && appName === "Battery"
    readonly property int hpFoot: hpCard ? 24 : 0
    readonly property real hpX: content.x
    // ORV's scenario windows (extras.scenario, ThemeParts.scenarioOf): a bracketed title strip, the low-battery
    // notice as the gold Main Scenario, updates as a Sub Scenario; null = the plain layout (Blur, other themes)
    readonly property var scenario: (Looks.parts.extras ?? {}).scenario === true ? ThemeParts.scenarioOf(appName, summary, body) : null
    readonly property bool systemGold: scenario?.gold === true      // SystemFrame: the gold window
    readonly property color ink: frameLook.ink ? Colors.role(frameLook.ink, Colors.ink) : Colors.ink
    function inkA(a) { return Colors.alpha(ink, a) }

    // 0 → slot collapsed, 1 → slot fully open
    property real reveal: 0
    // a theme's exit has played: the card (and its blur) stay gone while the slot closes
    property bool exited: false
    // 1 → 0 over the timeout; paused while hovered
    property real progress: 1

    height: (card.height + gap + frameRoom) * reveal
    // the theme's shadow (stage 4) may reach past the slot once the card is in (with Blur: always clipped)
    readonly property bool slotClip: reveal < 1 || shadowRoom === 0
    clip: slotClip && (Anim.squash <= 0 || surfaceOpen.custom)
    // squash and stretch on the way in (Anim.squash; the demo's notification, MOTION_DEMOS.html): the
    // card's scale is 1 + sqx across and 1 + sqy down. `squashRoom`: the room around the slot for it
    property real sqx: 0
    property real sqy: 0
    readonly property real k: Anim.squash
    property bool exitPlain: false      // swiped away: it leaves from where it is, without gathering itself
    readonly property int exitPull: k > 0 && !exitPlain ? Anim.ms(150) : 0    // the exit: gathering itself
    readonly property int exitGo: k > 0 ? Anim.ms(230) : 0      // … and leaving
    readonly property int squashRoom: Anim.squash > 0 ? 34 : 0
    readonly property int shadowRoom: ThemeParts.shadowSpec(Looks.parts.effects, Looks.parts.shape, "popup").room
    // the card's outline for it: its cut (Bleach) or its rounded box (frames draw inside that box)
    readonly property string shadowPath: {
        if (shadowRoom <= 0 || card.width <= 0 || card.height <= 0) return ""
        if (notifCut.on) {
            const sh = Properties.themeShape ?? {}
            const which = (sh.cutCornersFor ?? {}).notification ?? sh.cutCorners ?? "all"
            return Outline.shaped(card.width, card.height, Outline.cardCorners(card.width * 4, card.height * 4, notifCut.cut, which), 0, false, 0)
        }
        return Outline.rounded(card.width, card.height, Math.min(card.radius, card.height / 2), 0)
    }

    Component.onCompleted: {
        if (surfaceOpen.custom) {
            // a theme's own entrance (Looks.parts.surfaceOpen): no slide-in; the slot grows, the overlay plays
            card.x = 0
            slotOpen.start()
            surfaceOpen.play(true)
        } else {
            card.x = side * (width + 20)
            if (Anim.squash > 0) { sqx = 0.2 * k; sqy = -0.2 * k; squashEnter.start() }
            else enterAnim.start()
        }
        if (!critical) timeoutAnim.start()
        window?.addRegion(blur)
    }
    Component.onDestruction: window?.removeRegion(blur)

    onClosingChanged: if (closing) {
        enterAnim.stop()
        squashEnter.stop()
        sqx = 0; sqy = 0
        slotOpen.stop()
        snapBack.stop()
        timeoutAnim.stop()
        // a theme's exit: the overlay plays out, then the slot closes (slotClose)
        if (surfaceOpen.custom && card.x === 0) surfaceOpen.play(false)
        else { exitPlain = card.x !== 0; exitAnim.start() }
    }

    // ── Animations ────────────────────────────────────────────
    ParallelAnimation {
        id: enterAnim
        NumberAnimation { target: root; property: "reveal"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
        NumberAnimation { target: card; property: "x"; to: 0; duration: Anim.slow; easing.type: Anim.standard }
    }

    // Total must stay under Notifs.exitDuration, after which the model entry is removed.
    // the demo's entrance: flies in wide and flat, goes a little past its place narrow and tall, gives
    // once, rests. The slot opens meanwhile.
    ParallelAnimation {
        id: squashEnter
        readonly property int d: Anim.ms(460)
        NumberAnimation { target: root; property: "reveal"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
        SequentialAnimation {
            ParallelAnimation {
                NumberAnimation { target: card; property: "x"; to: -8 * root.side * root.k; duration: squashEnter.d * 0.6; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqx"; to: -0.12 * root.k; duration: squashEnter.d * 0.6; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqy"; to: 0.12 * root.k; duration: squashEnter.d * 0.6; easing.type: Easing.InOutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: card; property: "x"; to: 3 * root.side * root.k; duration: squashEnter.d * 0.22; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqx"; to: 0.03 * root.k; duration: squashEnter.d * 0.22; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqy"; to: -0.03 * root.k; duration: squashEnter.d * 0.22; easing.type: Easing.InOutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: card; property: "x"; to: 0; duration: squashEnter.d * 0.18; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqx"; to: 0; duration: squashEnter.d * 0.18; easing.type: Easing.InOutQuad }
                NumberAnimation { target: root; property: "sqy"; to: 0; duration: squashEnter.d * 0.18; easing.type: Easing.InOutQuad }
            }
        }
    }

    SequentialAnimation {
        id: exitAnim
        ParallelAnimation {
            NumberAnimation { target: card; property: "x"; to: root.exitPull > 0 ? -20 * root.side * root.k : card.x; duration: root.exitPull; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "sqx"; to: root.exitPull > 0 ? -0.12 * root.k : 0; duration: root.exitPull; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "sqy"; to: root.exitPull > 0 ? 0.12 * root.k : 0; duration: root.exitPull; easing.type: Easing.OutQuad }
        }
        ParallelAnimation {
            NumberAnimation { target: card; property: "x"; to: root.k > 0 ? root.side * (root.width + 60) : card.x; duration: root.exitGo; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "sqx"; to: 0.2 * root.k; duration: root.exitGo; easing.type: Easing.InQuad }
            NumberAnimation { target: root; property: "sqy"; to: -0.2 * root.k; duration: root.exitGo; easing.type: Easing.InQuad }
        }
        // plain: slides out. With the squash (Anim.squash): it gathers itself first (pulls back a little,
        // narrow and tall), then leaves stretched (wide and flat): the entrance played backwards
        NumberAnimation {
            target: card; property: "x"; to: root.side * (root.width + 20)
            duration: Anim.squash > 0 ? 0 : Anim.normal; easing.type: Anim.exit
        }
        NumberAnimation { target: root; property: "reveal"; to: 0; duration: Anim.normal; easing.type: Anim.standard }
    }

    // the slot alone, for a theme's entrance / exit (SurfaceOpen draws the card meanwhile)
    NumberAnimation { id: slotOpen; target: root; property: "reveal"; to: 1; duration: Anim.medium; easing.type: Anim.standard }
    NumberAnimation { id: slotClose; target: root; property: "reveal"; to: 0; duration: Anim.normal; easing.type: Anim.standard }

    NumberAnimation {
        id: snapBack
        target: card; property: "x"; to: 0
        duration: Anim.medium; easing.type: Anim.pop
    }

    NumberAnimation {
        id: timeoutAnim
        target: root; property: "progress"
        from: 1; to: 0
        duration: root.timeout
        paused: running && (cardHover.hovered || dragArea.pressed)
        onFinished: Notifs.hidePopup(root.uid)
    }

    // Blur behind this card, in window coordinates so it follows the slide/drag.
    Region {
        id: blur
        // (with the card's squash: wider toward the inside)
        // (follows the card's squash, which is around its centre)
        x: root.xOffset + root.x + card.x - card.width * root.sqx / 2
        y: root.yOffset + root.y + card.y - Math.min(card.height, root.height) * root.sqy / 2
        width: root.exited ? 0 : card.width * (1 + root.sqx)
        height: Math.min(card.height, root.height) * (1 + root.sqy)
        radius: card.radius
        // while a theme's entrance / exit plays: only what is drawn (SurfaceOpen.cover)
        Region { intersection: Intersection.Intersect; readonly property bool on: surfaceOpen.playing
                 x: on ? root.xOffset + root.x + surfaceOpen.x + surfaceOpen.cover.x : 0
                 y: on ? root.yOffset + root.y + surfaceOpen.y + surfaceOpen.cover.y : 0
                 width: on ? surfaceOpen.cover.width : 100000; height: on ? surfaceOpen.cover.height : 100000 }
    }

    // ── Card ──────────────────────────────────────────────────
    SurfaceShadow {
        x: card.x; y: card.y; width: card.width; height: card.height
        opacity: card.opacity
        visible: card.visible
        surface: "popup"
        path: root.shadowPath
        settled: root.reveal >= 1 && !surfaceOpen.playing
    }
    // the slot clips the card while it opens; around it there is `squashRoom` for the card being
    // wider or taller than it is for a moment (it was cut off there before)
    Item {
        x: -root.squashRoom
        y: -root.squashRoom / 2
        width: root.width + root.squashRoom * 2
        height: root.height + root.squashRoom
        clip: root.slotClip
        Item {
            x: root.squashRoom
            y: root.squashRoom / 2
            width: root.width
            height: root.height
            Rectangle {
                id: card
                // squash and stretch (Anim.squash): see squashEnter
                transform: Scale {
                    origin.x: card.width / 2
                    origin.y: card.height / 2
                    xScale: 1 + root.sqx
                    yScale: 1 + root.sqy
                }
                y: root.frameRoom
                width: root.width
                height: content.implicitHeight + 24 + root.hpFoot
                radius: Properties.popupRadius
                // a theme's frame that draws fill and border itself (ORV rails, AoT paper, Cyberpunk HUD, SAO window)
                readonly property bool sysFrame: root.frameLook.fill === true
                color: sysFrame || notifCut.on ? "transparent" : Properties.panelColor
                border.width: sysFrame || notifCut.on ? 0 : Properties.panelBorderWidth
                border.color: root.critical ? Colors.alpha(Colors.danger, 0.63)
                            : cardHover.hovered ? Qt.lighter(Properties.panelBorder, 1.6) : Properties.panelBorder
                // fade as it's dragged away
                opacity: 1 - Math.max(0, root.side * x) / (root.width * 1.4)
                visible: !root.exited

                // a theme's cut notification (Bleach: shape.cuts.notification, bottom right)
                ThemeCut {
                    id: notifCut
                    key: "notification"
                    fill: Properties.panelColor
                    // bleach/v1: a 1.5 px white outline along the cut, orange on a critical one
                    stroke: root.critical ? Colors.accent : Colors.alpha(Colors.ink, cardHover.hovered ? 1 : 0.9)
                    strokeWidth: 1.5
                }
                // the theme's notification look (ThemeParts.js: popups frame / numeral, ORV's scenario)
                PartSlots { anchors.fill: parent; part: "popups"; fields: ["frame", "numeral"]; host: root }
                PartSlots { anchors.fill: parent; part: "extras"; fields: ["scenario", "hpBar"]; host: root }

                Behavior on border.color { ColorAnimation { duration: Anim.fast } }

                HoverHandler { id: cardHover }

                // Drag toward the edge to dismiss, click to activate. Sits below the buttons (z: -1).
                MouseArea {
                    id: dragArea
                    z: -1
                    anchors.fill: parent
                    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    drag.target: card
                    drag.axis: Drag.XAxis
                    drag.minimumX: root.side > 0 ? 0 : -root.width
                    drag.maximumX: root.side > 0 ? root.width : 0
                    drag.threshold: 6

                    property bool dragged: false
                    onPressed: {
                        dragged = false
                        snapBack.stop()
                        // grabbed mid slide-in: finish the entrance so it doesn't fight the drag
                        if (enterAnim.running) enterAnim.complete()
                        if (squashEnter.running) squashEnter.complete()
                    }
                    onPositionChanged: if (drag.active) dragged = true
                    onReleased: {
                        if (!dragged) return
                        if (root.side * card.x > root.dismissThreshold) Notifs.dismiss(root.uid)
                        else snapBack.start()
                    }
                    onClicked: if (!dragged) Notifs.activate(root.uid)
                }

                ColumnLayout {
                    id: content
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.s12; leftMargin: Tokens.space.s12 + (root.frameLook.pad ?? 0) }
                    spacing: Tokens.space.s8

                    // the scenario's title strip (ORV)
                    Text {
                        visible: root.scenario !== null
                        Layout.fillWidth: true
                        Layout.rightMargin: 26
                        Layout.leftMargin: 26
                        horizontalAlignment: Text.AlignHCenter
                        text: "\u25c7  " + (root.scenario?.title ?? "") + "  \u25c7"
                        color: root.systemGold ? Colors.gold : Colors.frame
                        font { family: Properties.fontFamily; bold: true; pixelSize: Tokens.font.caption }
                        elide: Text.ElideRight
                    }
                    // its conditions: key (dim) and value, tight like the kit's kv rows
                    ColumnLayout {
                        visible: (root.scenario?.rows ?? []).length > 0
                        Layout.fillWidth: true
                        spacing: 1
                    Repeater {
                        model: root.scenario?.rows ?? []
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Tokens.space.s10
                            Text {
                                text: parent.modelData[0]
                                Layout.preferredWidth: 104
                                color: root.inkA(0.6)
                                font { family: Properties.fontFamily; pixelSize: Tokens.font.caption }
                            }
                            Text {
                                text: parent.modelData[1]
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                color: parent.modelData[2] === "gold" ? Colors.gold : parent.modelData[2] === "danger" ? Colors.danger : root.inkA(0.9)
                                font { family: Properties.fontFamily; pixelSize: Tokens.font.caption; bold: parent.modelData[2] === "gold" }
                            }
                        }
                    }
                    }

                    RowLayout {
                        visible: !(root.scenario?.hideText ?? false)
                        Layout.fillWidth: true
                        spacing: Tokens.space.s10

                        // Notification image (avatar, album art, …) or the app icon
                        Rectangle {
                            readonly property string src: root.image || root.appIcon
                            visible: root.scenario === null && (src !== "" || root.glyph !== "")
                            Layout.preferredWidth: 42
                            Layout.preferredHeight: 42
                            Layout.alignment: Qt.AlignTop
                            radius: Tokens.radius.lg
                            color: root.inkA(0.13)
                            clip: true

                            Text {
                                visible: parent.src === ""
                                anchors.centerIn: parent
                                text: root.glyph
                                color: Colors.accent
                                font.pixelSize: Tokens.font.headline
                                font.family: Properties.fontFamily
                            }
                            Image {
                                anchors.fill: parent
                                anchors.margins: root.image ? 0 : 6
                                source: parent.src
                                sourceSize: Qt.size(84, 84)
                                fillMode: root.image ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            spacing: Tokens.space.s2

                            Text {
                                text: root.appName
                                // the theme's label: caps + tracking (Tokens.font.label*), its colour role, or hidden (ThemeParts.LOOKS)
                                visible: root.frameLook.label !== "none" && root.scenario === null
                                color: root.frameLook.label && root.frameLook.label !== "none" ? Colors.role(root.frameLook.label, Colors.accent) : root.inkA(0.53)
                                font { family: Properties.fontFamily; bold: true; pixelSize: Tokens.font.caption; capitalization: Tokens.font.labelCaps; letterSpacing: Tokens.font.labelTracking * Tokens.font.caption }
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                                // leave room for the mute and close buttons
                                Layout.rightMargin: 56
                            }

                            Text {
                                text: root.summary
                                textFormat: Text.PlainText
                                color: root.inkA(0.9)
                                // the theme's display type (Blur: the body family, bold)
                                font { family: Tokens.font.displayFamily; weight: Tokens.font.displayWeight(Font.Bold); capitalization: Tokens.font.displayCaps; italic: Tokens.font.displayItalic; pixelSize: Tokens.font.label }
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                font.family: Properties.fontFamily
                                visible: root.body !== ""
                                text: root.body
                                textFormat: Text.StyledText
                                color: root.inkA(0.69)
                                font.pixelSize: Tokens.font.small
                                wrapMode: Text.Wrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                                onLinkActivated: link => Qt.openUrlExternally(link)
                            }
                        }
                    }

                    // Action buttons (the "default" action is the card click itself)
                    RowLayout {
                        visible: root.actions.length > 0
                        Layout.fillWidth: true
                        spacing: Tokens.space.s6

                        Repeater {
                            model: root.actions

                            NotifActionButton {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                label: modelData.text
                                onClicked: Notifs.invokeAction(root.uid, modelData.identifier)
                            }
                        }
                    }
                }

                // mute this app (Settings → Notifications → Per-app rules): shows while the
                // pointer is on the card; the popup goes, the notification stays in the center
                NotifActionButton {
                    id: muteButton
                    anchors { top: parent.top; right: parent.right; topMargin: Tokens.space.s8; rightMargin: Tokens.space.s8 + 26 + Tokens.space.s4 }
                    width: 26; height: 26
                    hitMargin: 2
                    label: "󰂛"
                    fontSize: 12
                    ink: root.ink
                    bare: root.frameLook.ink !== undefined
                    tooltip: "Mute " + root.appName + ": no more popups (still in the notification center)"
                    readonly property bool shown: (cardHover.hovered || hovered || activeFocus) && root.appName !== "" && root.appName !== "Unknown"
                    opacity: shown ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
                    onClicked: Notifs.mutePopup(root.uid, root.appName)
                }

                NotifActionButton {
                    anchors { top: parent.top; right: parent.right; margins: Tokens.space.s8 }
                    width: 26; height: 26
                    hitMargin: 2
                    label: "✕"
                    fontSize: 11
                    ink: root.ink
                    bare: root.frameLook.ink !== undefined
                    onClicked: Notifs.dismiss(root.uid)
                }

                // Remaining-time bar
                Rectangle {
                    visible: !root.critical
                    anchors { left: parent.left; bottom: parent.bottom; leftMargin: card.radius; bottomMargin: Tokens.space.s1 }
                    width: (parent.width - card.radius * 2) * root.progress
                    height: 2
                    radius: 1
                    color: root.inkA(0.25)
                }
            }
        }
    }

    // the theme's surface-open animation over the card (Looks.parts.surfaceOpen; not with Blur)
    SurfaceOpen {
        id: surfaceOpen
        target: card
        role: "notification"
        x: card.x; y: card.y; width: card.width; height: card.height
        onFinished: opening => { if (!opening) { root.exited = true; slotClose.start() } }
    }
}
