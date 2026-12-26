import QtQuick
import Quickshell.Widgets
import Quickshell
import qs.components
import qs.services
import QtQuick.Shapes
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects


ColumnLayout {
    id: profileRoot
    anchors.fill: parent
    anchors.topMargin: 25

        // display name from the settings app (Profile), else the user name
        property string whoami: ""
        // asked once when the card is created (argv only, the pipes are done here)
        Component.onCompleted: {
            Jobs.run(["whoami"], (c, out) => whoami = (out ?? "").trim())
            Jobs.run(["uname", "-r"], (c, out) => kernelRect.iconText = "󰣇 " + (out ?? "").trim().split("-")[0])
            Jobs.run(["pacman", "-Q"], (c, out) => pkgRect.iconText = (out ?? "").split("\n").filter(l => l !== "").length + " ")
        }

    spacing: 50

    // Avatar — rounded by clipping (was an OpacityMask layer: an extra
    // offscreen texture just for the corners)
    ClippingRectangle {
        id: faceRect
        Layout.alignment: Qt.AlignHCenter
        width: 160
        height: 160
        // the hero avatar's own corner (DESIGN.md → Exceptions: dashboard); a theme's cut (ORV v10: cuts.avatar)
        readonly property real cut: ((Properties.themeShape ?? {}).cuts ?? {}).avatar ?? 0
        radius: cut > 0 ? 0 : 22
        color: Colors.surfaceWell
        property bool hovered: false

        Image {
            anchors.fill: parent
            // ?r= changes with a new picture from the settings app (no stale cache)
            source: "file://" + Quickshell.env("HOME") + "/.face?r=" + (Settings.profile.faceRev ?? 0)
            cache: false
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: true
            sourceSize.width: 160
            sourceSize.height: 160
            antialiasing: true
        }
        // the cut corners: triangles in the card's colour over the picture
        Loader {
            anchors.fill: parent
            z: 1
            active: faceRect.cut > 0
            sourceComponent: Shape {
                id: faceCut
                readonly property real c: faceRect.cut
                ShapePath {
                    strokeColor: "transparent"; fillColor: Colors.surfaceCardRaised
                    PathSvg { path: `M 0 0 L ${faceCut.c} 0 L 0 ${faceCut.c} Z M ${faceRect.width} 0 L ${faceRect.width - faceCut.c} 0 L ${faceRect.width} ${faceCut.c} Z M ${faceRect.width} ${faceRect.height} L ${faceRect.width - faceCut.c} ${faceRect.height} L ${faceRect.width} ${faceRect.height - faceCut.c} Z M 0 ${faceRect.height} L ${faceCut.c} ${faceRect.height} L 0 ${faceRect.height - faceCut.c} Z` }
                }
            }
        }
        MouseArea {
            id: faceMouseArea
            anchors.fill: parent
            hoverEnabled: true
            propagateComposedEvents: true
        }
    }

    Item {
        id:username
        Layout.alignment: Qt.AlignHCenter
        width: 160
        height: 50

        ButtonBackground {
            transform: PressSquash { item: usernameRect; pressed: usernameMouseArea.pressed }
            id: usernameRect
            hovered: usernameMouseArea.containsMouse
            iconText: Settings.profile.name || profileRoot.whoami
            iconSize: 24
            fontBold: true
        }
        MouseArea {
            id: usernameMouseArea
            anchors.fill: parent
            hoverEnabled: true
            onEntered: usernameRect.scale = 1.1
            onExited: usernameRect.scale = 1.0
            onPressed: usernameRect.scale = Anim.pressScale
            onReleased: usernameRect.scale = containsMouse ? 1.1 : 1.0
            onCanceled: usernameRect.scale = 1.0
        }

        
        
    }
    ColumnLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: -10

            RowLayout {
                Item {
                    width: 90
                    height: 50
                    clip: false  // turn off clip, use layer instead
                    ButtonBackground {
                        transform: PressSquash { item: kernelRect; pressed: kernelMouseArea.pressed }
                        id: kernelRect
                        hovered: kernelMouseArea.containsMouse
                        iconText: ""
                        iconSize: Properties.iconSize
                        fontBold: true
                    }
                    MouseArea {
                        id: kernelMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: kernelRect.scale = 1.1
                        onExited: kernelRect.scale = 1.0
                        onPressed: kernelRect.scale = Anim.pressScale
                        onReleased: kernelRect.scale = containsMouse ? 1.1 : 1.0
                        onCanceled: kernelRect.scale = 1.0
                    }
                }

                Item {
                    width: 90
                    height: 50
                    clip: false  // turn off clip, use layer instead
                    ButtonBackground {
                        transform: PressSquash { item: pkgRect; pressed: pkgMouseArea.pressed }
                        id: pkgRect
                        hovered: pkgMouseArea.containsMouse
                        iconText: ""
                        iconSize: Properties.iconSize
                        fontBold: true
                    }
                    MouseArea {
                        id: pkgMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: pkgRect.scale = 1.1
                        onExited: pkgRect.scale = 1.0
                        onPressed: pkgRect.scale = Anim.pressScale
                        onReleased: pkgRect.scale = containsMouse ? 1.1 : 1.0
                        onCanceled: pkgRect.scale = 1.0
                    }
                }
            }
            Item { Layout.fillHeight: true }
    }
}