import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "../settings"

// The shell's own password / PIN prompt (services/SecretPrompt.qml): looks
// like the polkit dialog. RDP connections ask here for their password or
// smartcard PIN; with several certificates on the card you pick one too.
Scope {
    id: root
    // the theme's words for this dialog (dialogs.words; {} with Blur): title / button labels only, never the request
    readonly property var words: (Looks.parts.dialogs ?? {}).words ?? {}
    // a theme's paper dialog (ThemeParts.LOOKS ink, AoT): everything written in that ink; {} / Colors.ink otherwise
    readonly property var dialogLook: ThemeParts.look(Looks.parts.dialogs, "dialogs", ["frame"])
    readonly property color paperInk: dialogLook.ink ? Colors.role(dialogLook.ink, Colors.ink) : "transparent"
    readonly property color ink: dialogLook.ink ? paperInk : Colors.ink
    function inkA(a) { return Colors.alpha(ink, a) }

    readonly property var req: SecretPrompt.request
    property bool shown: false
    onShownChanged: if (surfaceOpen.custom) surfaceOpen.play(shown)
    property int choice: 0
    // kept while the card fades out (the request is gone by then)
    property var last: null

    Connections {
        target: SecretPrompt
        function onRequestChanged() {
            if (!SecretPrompt.request) { root.shown = false; return }
            root.last = SecretPrompt.request
            root.choice = 0
            field.text = ""
            Compositor.focusedOutput(name => {
                win.screen = Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0]
                root.shown = true
                if (!surfaceOpen.custom) Qt.callLater(() => field.forceActiveFocus())
            })
        }
    }

    readonly property var view: last ?? ({ choices: [] })
    readonly property bool ready: field.text.length >= (view.minLength ?? 1)

    function submit() {
        if (!root.req || !root.ready) return
        const t = field.text
        field.text = ""
        SecretPrompt.answer(t, root.choice)
    }

    PanelWindow {
        id: win
        visible: root.shown || backdrop.opacity > 0
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:secret"
        WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Rectangle {
            id: backdrop
            anchors.fill: parent
            color: Colors.shade(0.5)
            opacity: root.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
            MouseArea { anchors.fill: parent; onClicked: {} }   // swallow clicks
        }

        // the theme's shadow under the card (stage 4, SurfaceShadow; nothing with Blur)
        SurfaceShadow {
            x: card.x; y: card.y; width: card.width; height: card.height
            scale: card.scale; opacity: card.opacity
            surface: "dialog"
            boxRadius: card.radius
            settled: root.shown && !surfaceOpen.playing && card.opacity === 1
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 420
            height: col.implicitHeight + 44
            radius: Properties.panelRadius
            // a theme's frame that draws fill and border itself (ThemeParts.LOOKS: ORV rails, Cyberpunk HUD, SAO window)
            readonly property bool sysFrame: ThemeParts.look(Looks.parts.dialogs, "dialogs", ["frame"]).fill === true
            readonly property string frameTag: "KEYRING"        // shown by a theme's HUD frame (Cyberpunk)
            color: sysFrame ? "transparent" : Colors.alpha(Colors.background, 0.94)
            border.width: sysFrame ? 0 : Properties.panelBorderWidth
            border.color: Properties.panelBorder
            // the theme's dialog look (ThemeParts.js: dialogs frame)
            PartSlots { anchors.fill: parent; part: "dialogs"; fields: ["frame"]; host: card }

            // a theme's own dialog entrance (SurfaceOpen below) replaces the fade + scale
            opacity: surfaceOpen.custom ? (root.shown || surfaceOpen.playing ? 1 : 0) : (root.shown ? 1 : 0)
            scale: surfaceOpen.custom || root.shown ? 1 : 0.9
            Behavior on opacity { enabled: !surfaceOpen.custom; NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
            Behavior on scale { enabled: !surfaceOpen.custom; NumberAnimation { duration: Anim.medium; easing.type: Anim.pop; easing.overshoot: 1.4 } }

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22 }
                spacing: Tokens.space.s12

                // icon in a soft circle
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 56; height: 56; radius: 28
                    color: Colors.alpha(root.dialogLook.ink ? root.ink : Colors.accent, 0.15)
                    border.width: Tokens.border.thin
                    border.color: Colors.alpha(root.dialogLook.ink ? root.ink : Colors.accent, 0.4)
                    Text {
                        anchors.centerIn: parent
                        text: root.view.icon ?? "󰌋"
                        color: root.dialogLook.ink ? root.ink : Colors.accent
                        font.pixelSize: 26
                        font.family: Properties.fontFamily
                    }
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.view.title ?? ""
                    color: root.ink
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.displayWeight(Font.Bold)
                    font.family: Tokens.font.displayFamily
                    font.capitalization: Tokens.font.displayCaps
                    font.italic: Tokens.font.displayItalic
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: text !== ""
                    text: root.view.message ?? ""
                    color: root.inkA(0.7)
                    font.pixelSize: Tokens.font.small
                    font.family: Properties.fontFamily
                    wrapMode: Text.WordWrap
                }

                // several certificates on the card: which one
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: (root.view.choices ?? []).length > 1
                    spacing: Tokens.space.s4
                    Repeater {
                        model: root.view.choices ?? []
                        Rectangle {
                            id: opt
                            required property var modelData
                            required property int index
                            readonly property bool picked: root.choice === index
                            Layout.fillWidth: true
                            implicitHeight: optCol.implicitHeight + 14
                            radius: 9
                            color: picked ? Colors.alpha(Colors.accent, 0.15)
                                 : optMouse.containsMouse ? root.inkA(0.06) : root.inkA(0.03)
                            border.width: Tokens.border.thin
                            border.color: picked ? Colors.alpha(Colors.accent, 0.5) : "transparent"
                            Behavior on color { ColorAnimation { duration: Anim.fast } }
                            ColumnLayout {
                                id: optCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.space.s10 }
                                spacing: Tokens.space.s1
                                Text {
                                    Layout.fillWidth: true
                                    text: opt.modelData.label
                                    color: root.ink
                                    font.pixelSize: Tokens.font.small
                                    font.bold: opt.picked
                                    font.family: Properties.fontFamily
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: opt.modelData.desc ?? ""
                                    color: root.inkA(0.5)
                                    font.pixelSize: Tokens.font.micro
                                    font.family: Properties.fontFamily
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: optMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.choice = opt.index; field.forceActiveFocus() }
                            }
                        }
                    }
                }

                SearchField {
                    ink: root.paperInk
                    id: field
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.space.s4
                    icon: "󰌋"
                    password: true
                    placeholderText: root.view.placeholder ?? "Password"
                    enabled: root.req !== null
                    onAccepted: root.submit()
                    Keys.onEscapePressed: SecretPrompt.cancel()
                    Keys.onUpPressed: root.choice = Math.max(0, root.choice - 1)
                    Keys.onDownPressed: root.choice = Math.min((root.view.choices ?? []).length - 1, root.choice + 1)
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: text !== ""
                    text: root.view.hint ?? ""
                    color: root.inkA(0.45)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.space.s4
                    spacing: Tokens.space.s8
                    ActionButton {
                        ink: root.paperInk; inkOn: Colors.role("paper", Colors.background)
                        Layout.fillWidth: true
                        icon: "󰅖"
                        text: root.words.cancel ?? "Cancel"
                        onClicked: SecretPrompt.cancel()
                    }
                    ActionButton {
                        ink: root.paperInk; inkOn: Colors.role("paper", Colors.background)
                        Layout.fillWidth: true
                        icon: "󰄬"
                        text: root.view.action ?? "OK"
                        primary: true
                        interactive: root.req !== null && root.ready
                        onClicked: root.submit()
                    }
                }
            }
        }

        // the theme's surface-open animation (Looks.parts.surfaceOpen; not with Blur). The
        // password field gets focus only when it has finished, so typing never lands in a
        // moving box; with Reduce motion it finishes at once.
        SurfaceOpen {
            id: surfaceOpen
            target: card
            role: "dialog"
            x: card.x; y: card.y; width: card.width; height: card.height
            z: 5
            onFinished: opening => { if (opening && root.shown) field.forceActiveFocus() }
        }

        onVisibleChanged: if (visible && !surfaceOpen.custom) Qt.callLater(() => field.forceActiveFocus())
    }
}
