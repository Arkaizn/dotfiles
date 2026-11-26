// qs/services/ButtonGradient.qml
import QtQuick
import qs.services

Gradient {
    property bool hovered: false
    // a pressed button (Bleach: a solid buttonPressed fill) and the primary variant (the theme's `primary`)
    property bool pressed: false
    property bool primary: false
    // fully transparent (a host whose theme draws its own fill: CutCard, ButtonEdge). Rectangle.gradient
    // can't be switched back to null once set (the old gradient stays drawn), so hosts keep it and clear it
    property bool clear: false
    // a theme with a hover colour but no base button colour (Ghoul): hover is a gradient buttonHover → buttonPressed
    readonly property bool roleHover: hovered && Colors.hasRole("buttonHover") && !Colors.hasRole("button")
    // a theme with its own button colours (Bleach, Cyberpunk, Spider; kit --btn-top / --btn-bot): rest = button
    // fading down (a translucent tint fades to 30 %, an opaque fill to buttonPressed), hover / on = buttonHover,
    // pressed = buttonPressed where the rest is a tint (Bleach's orange), primary = the theme's primary
    readonly property bool themed: Colors.hasRole("button")
    readonly property bool opaqueRest: Colors.button.a > 0.6
    readonly property bool pressedFill: pressed && !opaqueRest && Colors.hasRole("buttonPressed")
    function mixc(a, b, t) { return Qt.rgba(a.r * (1 - t) + b.r * t, a.g * (1 - t) + b.g * t, a.b * (1 - t) + b.b * t, a.a * (1 - t) + b.a * t) }
    readonly property color themedTop: primary ? Colors.primary : pressedFill ? Colors.buttonPressed : hovered ? Colors.buttonHover : Colors.button
    readonly property color themedBottom: primary ? Qt.darker(Colors.primary, 1.06) : pressedFill ? Colors.buttonPressed
                                        : hovered ? (opaqueRest ? mixc(Colors.buttonHover, Colors.button, 0.5) : Qt.darker(Colors.buttonHover, 1.06))
                                        : (opaqueRest ? (Colors.hasRole("buttonPressed") ? Colors.buttonPressed : Qt.darker(Colors.button, 1.25))
                                                      : Colors.alpha(Colors.button, Colors.button.a * 0.3))
    // a theme's own glass gradient (kit --btn-top / --btn-bot and the hover pair; AoT, Ninjago, Re:Zero, SAO, Ghoul):
    // the same look as Blur's, in the theme's tint
    readonly property bool kitGradient: Colors.hasRole("btnTop")
    readonly property color kitTop: hovered ? Colors.role("btnTopHover", Colors.role("btnTop", "transparent")) : Colors.role("btnTop", "transparent")
    readonly property color kitBottom: hovered ? Colors.role("btnBottomHover", Colors.role("btnBottom", "transparent")) : Colors.role("btnBottom", "transparent")
    // the fill is solid: text and icons on it take onButton / onPrimary (content())
    readonly property bool solid: !clear && themed && themedTop.a > 0.6
    function content(fallback) {
        if (!solid) return fallback
        return primary && Colors.hasRole("onPrimary") ? Colors.primaryText : Colors.buttonText
    }

    // light mode: white glass instead of grey
    // (top / bottom as properties too: CutCard draws the same gradient on a Shape)
    readonly property color top: clear ? "transparent" : themed ? themedTop : kitGradient ? kitTop : roleHover ? Colors.buttonHover : Colors.light ? (hovered ? Colors.neutral(1, 0.95) : Colors.neutral(1, 0.75))
                                              : (hovered ? Colors.neutral(0.7, 0.5) : Colors.neutral(0.5, 0.45))
    readonly property color bottom: clear ? "transparent" : themed ? themedBottom : kitGradient ? kitBottom : roleHover ? Colors.buttonPressed : Colors.light ? (hovered ? Colors.neutral(1, 0.7) : Colors.neutral(1, 0.45))
                                                 : (hovered ? Colors.neutral(0.4, 0.2) : Colors.neutral(0.2, 0.2))
    GradientStop { position: 0.0; color: top }
    GradientStop { position: 1.0; color: bottom }
}