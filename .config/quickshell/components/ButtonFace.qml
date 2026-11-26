import QtQuick
import qs.services

// A hand-built button's theme face (stage 7c, 2026-11-22): for hosts that paint their own Rectangle with a
// ButtonGradient (dashboard calendar / music, sidebars, sliding highlights) instead of ButtonBackground.
// With a theme button edge (ORV ticks, Cyberpunk chamfer, Bleach lean) it draws that frame and the host
// drops its own fill, border and inner tint while `on`; else it draws nothing (Blur and the gradient
// themes: the host's ButtonGradient already carries the theme's colours). `content(fallback)` is the
// label / icon colour on it: the theme's button text on a solid fill, else `fallback`.
//
//   Rectangle { id: b; gradient: ButtonGradient { hovered: h; clear: face.on }; border.width: face.on ? 0 : 1
//       ButtonFace { id: face; hovered: h }
//       Text { color: face.content(Colors.ink) } }
Item {
    id: root
    property bool hovered: false
    property bool pressed: false
    property string variant: "default"
    // "button" / "small" (under 28 px, like ButtonBackground) / "tile"
    property string kind: height > 0 && height < 28 ? "small" : "button"
    property bool wanted: true

    readonly property bool on: edge.on
    readonly property bool solid: on ? edge.solid : false
    function content(fallback) {
        if (on) return edge.solid ? (variant === "primary" && Colors.hasRole("onPrimary") ? Colors.primaryText : Colors.buttonText) : fallback
        return Colors.onFill(hovered, fallback)
    }

    anchors.fill: parent
    z: -1
    ButtonEdge { id: edge; wanted: root.wanted; kind: root.kind; variant: root.variant; hovered: root.hovered; pressed: root.pressed }
}
