import Quickshell
import QtQuick
import Quickshell.Widgets
import Qt5Compat.GraphicalEffects
import qs.services
import qs.components

// Media player on the bar: album art + a 3-bar visualizer (Media's shared
// cava). Left click: show the controls · right click: next player · scroll: switch player.
// Sources: Media.sources (local players, and remote sessions through the
// mediasync bridge; then the selection is the bridge's, shared with the dashboard).
// Own button behaviour (not BarButton): its controls take clicks.
// Music.qml wraps it (turned on a left / right bar).
Item {
    id: music
    // implicitWidth: Properties.buttonWidth + visualizer.width + albumArt.width
    implicitHeight: PanelGeometry.barButtonHeight

    implicitWidth: expanded ? Properties.buttonWidth + visualizer.width + albumArt.width + controlsRow.width + 10
                            : Properties.buttonWidth + visualizer.width + albumArt.width 

    readonly property var players: Media.sources
    readonly property var player: Media.bridgeActive ? Media.selected
                                : players.length > 0 ? players[Math.min(currentPlayerIndex, players.length - 1)] : null
    property bool hovered: hoverHandler.hovered   // back to real hover for gradient
    property bool expanded: false
    property int currentPlayerIndex: 0
    readonly property bool isPlaying: player?.isPlaying ?? false
    // cava hears this computer only: real levels while it hears something,
    // else (remote session, muted player) the bars play their own animation
    readonly property bool hearsIt: isPlaying && !(player?.remote ?? false) && Media.visualizerLive

    // the bars' own animation is only computed while this bar shows it
    readonly property bool bouncing: visible && isPlaying && !hearsIt
    onBouncingChanged: bouncing ? Media.acquireBounce() : Media.releaseBounce()
    Component.onCompleted: { Media.acquireVisualizer(); if (bouncing) Media.acquireBounce() }
    Component.onDestruction: { Media.releaseVisualizer(); if (bouncing) Media.releaseBounce() }

    readonly property bool shown: player !== null     // Music.qml shows / hides by this
    visible: shown

    // animation for hover effect
    Behavior on implicitWidth {
        NumberAnimation {
            duration: Anim.slow
            easing.type: Anim.standard
        }
    }

    // needs to be here because of the albim image that cannot be passed to the buttonBackground
    Behavior on scale {
        NumberAnimation {
            duration: Anim.button
            easing.type: Anim.standard
        }
    }

    // step: 1 the next player, -1 the previous one (both wrap around)
    function nextPlayer(step) {
        step = step === -1 ? -1 : 1
        if (music.players.length === 0) return
        if (Media.bridgeActive) { if (step > 0) Media.selectNext(); else Media.selectPrevious() }
        else music.currentPlayerIndex = (music.currentPlayerIndex + step + music.players.length) % music.players.length
    }

    // scroll: the next (down) / previous (up) player, one per notch
    WheelHandler {
        enabled: music.players.length > 1
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: e => {
            if (wheelPause.running) return
            acc += e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x
            if (Math.abs(acc) < 120) return
            music.nextPlayer(acc < 0 ? 1 : -1)
            acc = 0
            wheelPause.restart()
        }
    }
    // a touchpad swipe keeps sending: one switch per swipe
    Timer { id: wheelPause; interval: 250 }

    ButtonBackground {
        id: buttonBackground
        iconText: ""
        hovered: music.hovered
    }

    Item {
        anchors.fill: parent
        anchors.verticalCenter: parent.verticalCenter

        // rounded by clipping (was an OpacityMask layer on every bar: an
        // offscreen texture just for the corners, redrawn with the bar)
        ClippingRectangle {
            id: artClip
            anchors.left: parent.left
            anchors.leftMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            width: music.height * 0.75
            height: width
            radius: Tokens.radius.md
            color: "transparent"
            visible: albumArt.status === Image.Ready

            Image {
                id: albumArt
                anchors.fill: parent
                source: music.player && music.player.trackArtUrl !== "" ? music.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                // a ~24 px thumbnail on every bar: decode it small (fixed, so the
                // bar's height animation doesn't reload it)
                sourceSize.width: 64
                sourceSize.height: 64
            }
        }

        Text {
            font.family: Properties.fontFamily
            anchors.left: parent.left
            anchors.leftMargin: Tokens.space.s10
            anchors.verticalCenter: parent.verticalCenter
            visible: albumArt.status === Image.Error || albumArt.status === Image.Null
            text: Icons.get("music")
            font.pixelSize: music.height * 0.5
            color: buttonBackground.contentColor(Properties.color)
        }

        // remote session (e.g. the phone): a small marker on the cover
        Rectangle {
            visible: music.player?.remote ?? false
            x: artClip.x + artClip.width - width + 3
            y: artClip.y + artClip.height - height + 3
            width: 13; height: 13; radius: 7
            color: Colors.accent
            Text {
                font.family: Properties.fontFamily
                anchors.centerIn: parent
                text: Icons.get("mediaRemote")
                font.pixelSize: Tokens.font.micro
                color: Colors.background
            }
        }

        Row {
            id: visualizer
            anchors.right: parent.right
            anchors.rightMargin: Tokens.space.s10
            spacing: 3
            anchors.verticalCenter: parent.verticalCenter
            height: 20

            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    width: 3
                    anchors.verticalCenter: parent.verticalCenter  // parent is the Row
                    // real levels (Media.visualizer) or the "playing" animation (Media.bounce):
                    // both are stepped by the Media service, not animated per display frame
                    height: music.hearsIt ? (Media.visualizer[index] ?? 3) : music.isPlaying ? Media.bounce[index] : 3
                    radius: width / 2
                    color: buttonBackground.contentColor(Properties.color)
                    opacity: music.isPlaying ? 1.0 : 0.6

                    Behavior on height {
                        enabled: !music.isPlaying         // settling when it stops; while playing the steps are the motion
                        NumberAnimation { duration: Anim.fast; easing.type: Anim.standard }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Anim.normal }
                    }
                }
            }
        }
    

        // Media controls — fade + slide in on hover
        Row {
            id: controlsRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            anchors.centerIn: parent
            opacity: music.expanded ? 1.0 : 0.0
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation { duration: 0; easing.type: Anim.standard }
            }

            // Previous
            Text {
                font.family: Properties.fontFamily
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.get("previous")
                font.pixelSize: Tokens.font.titleLarge //music.height * 0.38
                color: buttonBackground.contentColor(Properties.color)
                opacity: !(music.player?.canGoPrevious ?? false) ? 0.25 : prevHover.containsMouse ? 1.0 : 0.65

                Behavior on opacity { NumberAnimation { duration: Anim.fast } }

                MouseArea {
                    id: prevHover
                    anchors.fill: parent
                    anchors.margins: -4      // bare glyphs: the gaps between them and the room above / below count too
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (music.player?.canGoPrevious) music.player.previous()
                }
            }

            // Play / Pause
            Text {
                font.family: Properties.fontFamily
                anchors.verticalCenter: parent.verticalCenter
                text: music.isPlaying ? Icons.get("pause") : Icons.get("play")
                font.pixelSize: Tokens.font.subtitle
                color: buttonBackground.contentColor(Properties.color)
                opacity: music.player?.remote && !music.player.canTogglePlaying ? 0.25 : playHover.containsMouse ? 1.0 : 0.65

                Behavior on opacity { NumberAnimation { duration: Anim.fast } }

                MouseArea {
                    id: playHover
                    anchors.fill: parent
                    anchors.margins: -4      // bare glyphs: the gaps between them and the room above / below count too
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // on click, like the other controls
                    onClicked: {
                        if (music.isPlaying) music.player?.pause()
                        else music.player?.play()
                    }
                }
            }

            // Next
            Text {
                font.family: Properties.fontFamily
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.get("next")
                font.pixelSize: Tokens.font.titleLarge
                color: buttonBackground.contentColor(Properties.color)
                opacity: !(music.player?.canGoNext ?? false) ? 0.25 : nextHover.containsMouse ? 1.0 : 0.65

                Behavior on opacity { NumberAnimation { duration: Anim.fast } }

                MouseArea {
                    id: nextHover
                    anchors.fill: parent
                    anchors.margins: -4      // bare glyphs: the gaps between them and the room above / below count too
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (music.player?.canGoNext) music.player.next()
                }
            }
        }
    }
    
    HoverHandler {
        id: hoverHandler
        cursorShape: Qt.PointingHandCursor
    }

    transform: PressSquash { item: music; pressed: tapHandler.pressed }
    scale: tapHandler.pressed ? Anim.pressScale
         : hoverHandler.hovered ? Properties.onEnteredButtonScale
         : Properties.onExitedButtonScale

    TapHandler {
        id: tapHandler
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onTapped: (eventPoint, button) => {
            if (button === Qt.RightButton)
                nextPlayer()
            else if (button === Qt.LeftButton)
                music.expanded = !music.expanded
        }
    }
}