import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "../settings"

// Polkit agent: the password dialog for anything that needs admin rights
// (global DNS and hostname in the settings app, but also every other app —
// without an agent those requests just fail). Opens on the focused screen,
// dims it, and fades / scales the card in.
Scope {
    id: root
    // the theme's words for this dialog (dialogs.words; {} with Blur): title / button labels only, never the request
    readonly property var words: (Looks.parts.dialogs ?? {}).words ?? {}
    // a theme's paper dialog (ThemeParts.LOOKS ink, AoT): everything written in that ink; {} / Colors.ink otherwise
    readonly property var dialogLook: ThemeParts.look(Looks.parts.dialogs, "dialogs", ["frame"])
    readonly property color paperInk: dialogLook.ink ? Colors.role(dialogLook.ink, Colors.ink) : "transparent"
    readonly property color ink: dialogLook.ink ? paperInk : Colors.ink
    function inkA(a) { return Colors.alpha(ink, a) }

    PolkitAgent {
        id: agent
        // another agent may already run (then this one stays idle)
        onIsRegisteredChanged: {
            console.info("polkit agent registered:", isRegistered)
            Health.polkitAgent = isRegistered       // for the health check
        }
        Component.onCompleted: Health.polkitAgent = isRegistered
    }

    readonly property var flow: agent.flow
    property bool shown: false
    property bool failedOnce: false
    // YubiKey: watched while the dialog is up; PAM's key messages (pam_u2f's "touch the
    // device", a missing key file, …) only when a key is set up and plugged in
    onShownChanged: { Yubikey.watch(shown); if (shown) Yubikey.refresh(); if (surfaceOpen.custom) surfaceOpen.play(shown) }
    Component.onDestruction: if (shown) Yubikey.watch(false)
    function keyNoise(m) { return /touch|u2f|fido|yubi|authfile|mapping|security key|token/i.test(m) }

    Connections {
        target: agent
        function onAuthenticationRequestStarted() {
            root.failedOnce = false
            Compositor.focusedOutput(name => {
                win.screen = Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0]
                root.shown = true
            })
        }
        function onIsActiveChanged() { if (!agent.isActive) root.shown = false }
    }

    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            root.failedOnce = true
            field.text = ""
            field.error = false
            field.error = true
        }
        function onIsResponseRequiredChanged() { if (root.flow?.isResponseRequired) field.forceActiveFocus() }
    }

    function submit() {
        if (!flow || !flow.isResponseRequired) return
        flow.submit(field.text)
        field.text = ""
    }

    function cancel() {
        if (flow) flow.cancelAuthenticationRequest()
        shown = false
    }

    PanelWindow {
        id: win
        visible: root.shown || backdrop.opacity > 0
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:polkit"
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
            readonly property string frameTag: "AUTH_0x1F"        // shown by a theme's HUD frame (Cyberpunk)
            color: sysFrame ? "transparent" : Colors.alpha(Colors.background, 0.94)
            border.width: sysFrame ? 0 : Properties.panelBorderWidth
            readonly property bool systemGold: true      // a password request: the gold system window (ORV v10)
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

                // lock icon in a soft circle
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 56; height: 56; radius: 28
                    color: Colors.alpha(root.dialogLook.ink ? root.ink : Colors.accent, 0.15)
                    border.width: Tokens.border.thin
                    border.color: Colors.alpha(root.dialogLook.ink ? root.ink : Colors.accent, 0.4)
                    Text {
                        anchors.centerIn: parent
                        text: "󰌾"
                        color: root.dialogLook.ink ? root.ink : Colors.accent
                        font.pixelSize: 26
                        font.family: Properties.fontFamily
                    }
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.words.polkitTitle ?? "Authentication required"
                    color: root.ink
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.displayWeight(Font.Bold)
                    font.family: Tokens.font.displayFamily
                    font.capitalization: Tokens.font.displayCaps
                    font.italic: Tokens.font.displayItalic
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.flow?.message ?? ""
                    color: root.inkA(0.7)
                    font.pixelSize: Tokens.font.small
                    font.family: Properties.fontFamily
                    wrapMode: Text.WordWrap
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: text !== ""
                    text: {
                        const id = root.flow?.selectedIdentity
                        const n = id?.displayName ?? id?.name ?? ""
                        return n !== "" ? "as " + n : ""
                    }
                    color: root.inkA(0.45)
                    font.pixelSize: Tokens.font.caption
                    font.family: Properties.fontFamily
                }

                SearchField {
                    ink: root.paperInk
                    id: field
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.space.s4
                    icon: "󰌋"
                    password: !(root.flow?.responseVisible ?? false)
                    placeholderText: (root.flow?.inputPrompt ?? "").replace(/:\s*$/, "") || "Password"
                    enabled: root.flow?.isResponseRequired ?? false
                    onAccepted: root.submit()
                    Keys.onEscapePressed: root.cancel()
                }

                // wrong password / PAM messages
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    readonly property string raw: root.flow?.supplementaryMessage ?? ""
                    readonly property string msg: !Yubikey.usable && root.keyNoise(raw) ? "" : raw
                    visible: msg !== "" || root.failedOnce
                    text: msg !== "" ? msg : "Wrong password, try again"
                    color: (root.flow?.supplementaryIsError ?? false) || root.failedOnce ? Colors.red : root.inkA(0.6)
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
                        onClicked: root.cancel()
                    }
                    ActionButton {
                        ink: root.paperInk; inkOn: Colors.role("paper", Colors.background)
                        Layout.fillWidth: true
                        icon: "󰄬"
                        text: root.words.polkitOk ?? "Authenticate"
                        primary: true
                        interactive: (root.flow?.isResponseRequired ?? false) && field.text !== ""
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

        // focus the field as soon as the dialog shows (a theme animation: when it ends)
        onVisibleChanged: if (visible && !surfaceOpen.custom) Qt.callLater(() => field.forceActiveFocus())
    }
}
