pragma Singleton
import Quickshell
import QtQuick
import qs.services

// The shell's look: sizes, fonts, panel colors. Defaults are written here;
// the settings app stores changes in settings.json (services/Settings.qml),
// applied by applySettings() below.
Singleton {
    id: root

    // properties / settings
    property int iconSize: 18
    property int spacing: 5
    property int radius: 8
    property int interval: 500 // interval update components in bar
    property int bDuration: 140

    // text and icon color of buttons, fields and bar icons
    property color color: Colors.ink

    // Text / Font
    property int pixelSize: 13
    property string fontFamily: "JetBrainsMono Nerd Font"
    property bool fontBold: false   

    // Margin
    property int barMarginLeft: 10
    property int barMarginRight: 10

    // Scale
    property double onEnteredTextScale: 1.2
    property double onExitedTextScale: 1.0
    property double onEnteredButtonScale: 1.1
    property double onExitedButtonScale: 1.0
    property double onPressedButtonScale: 0.92   // while a button is held down (with squashAmount at 0)
    // squash and stretch, in %: how flat a pressed control gets, how far moving things stretch and
    // settle (services/Anim.qml → squash). 0 = off: the plain press shrink above. The owner picked 70
    // from the demo page on 2026-12-26 (specs/011).
    property int squashAmount: 70
    // how much narrower than its size a panel (dashboard, control centre, launcher) starts when it
    // opens, in %; it grows to its width while it unrolls and shrinks back when closing. 0 = off.
    // Only with squashAmount > 0 (Anim.panelNarrow).
    // 25 = what the launcher did when the owner called it the best of them (12-26).
    property int panelSquash: 25

    // Motion everywhere (Anim.qml): a factor on every duration, and a switch
    // that makes them instant and stops the looping ones
    property real animSpeed: 1.0
    property bool reduceMotion: false

    // Panels — the bar and every popup attached to it (BarPopup)
    // (defaults follow the pywal colors and light / dark: see themeDefaults below)
    property color panelColor: Qt.rgba(Colors.background.r, Colors.background.g, Colors.background.b, 0.86)
    property color panelBorder: Colors.line(0.13)
    property real panelBorderWidth: 1
    property color cardBorder: Colors.line(0.10)   // outline of inner cards (dashboard, notif center)
    property int barRadius: 15       // bar corners
    property int popupRadius: 12     // notification popup cards
    property int panelRadius: 30     // big widgets: dashboard, notification center, wallpapers, launcher
    property int flareRadius: 30     // inverted corners where a popup meets the bar
    property int barInset: 10        // gap between screen edge and the bar

    // Button settings
    property int buttonHeight: 32
    property int buttonWidth: 20
    property int buttonradius: 10

    // ── Settings app ─────────────────────────────────────────────────────────
    // The values above are the defaults. The settings app stores changes in
    // settings.json (services/Settings.qml); they're applied on top of these
    // and reverting one puts the default back.
    readonly property var settingKeys: [
        "iconSize", "spacing", "radius", "interval", "bDuration", "color",
        "pixelSize", "fontFamily", "fontBold",
        "barMarginLeft", "barMarginRight",
        "onEnteredTextScale", "onEnteredButtonScale", "onPressedButtonScale",
        "animSpeed", "reduceMotion", "squashAmount", "panelSquash",
        "panelColor", "panelBorder", "panelBorderWidth", "cardBorder",
        "barRadius", "popupRadius", "panelRadius", "flareRadius", "barInset",
        "buttonHeight", "buttonWidth", "buttonradius"
    ]
    property var defaults: ({})
    // a theme's values for these keys (services/Looks.qml writes it): the default under my
    // own setting. Empty with Blur, and in the greeter (no theme engine there yet).
    property var themeLayer: ({})
    onThemeLayerChanged: applySettings()
    property var walLinked: ({})   // keys currently bound to a pywal color
    // a theme without blur behind its panels (services/Looks.qml writes it, e.g. Bleach
    // 0.94): panelColor never goes below this alpha, mine or the theme's, so nothing
    // shows through unblurred. 0 = no floor (Blur, the greeter).
    property real panelAlphaFloor: 0
    // a theme's shape values that have no setting of their own (services/Looks.qml;
    // empty with Blur and in a greeter without theme data): cardRadius, dialogRadius,
    // fieldRadius, buttonRadius, barButtonRadius, barBorder. Read by Tokens.radius / border.
    property var themeShape: ({})
    // a theme's display type (display family, weight, case, italic, tracking, clock weight):
    // Tokens.font.display*; empty with Blur and in the greeter
    property var themeType: ({})
    // a theme's lock / login screen look (Looks.lockLayer; in the greeter Greeter.applyLook): words,
    // colon colour, clock effect and weight. Empty with Blur: the lockscreen parts show today's look
    property var themeLock: ({})
    function floored(c) { return c.a >= panelAlphaFloor ? c : Qt.rgba(c.r, c.g, c.b, panelAlphaFloor) }
    // defaults that follow the theme (the panel look of the settings app: the
    // pywal background at 86 %, text and borders in the light / dark ink)
    readonly property var themeDefaults: ({
        panelColor: { wal: "background", alpha: 0.86 },
        panelBorder: { wal: "ink", alpha: 0.13 },
        cardBorder: { wal: "ink", alpha: 0.10 },
        color: { wal: "ink" }
    })

    // A color setting can be a hex string or a link to a pywal color:
    //   { "wal": "color4", "alpha": 0.8 }   (alpha optional)
    // A link is a binding, so it follows Colors on every wallpaper change.
    function walColor(link) {
        const c = Colors[link.wal] ?? Colors.foreground
        // borders drawn in the ink: stronger on a light scheme (Colors.lineGain)
        const gain = link.wal === "ink" && link.alpha !== undefined ? Colors.lineGain : 1
        return Qt.rgba(c.r, c.g, c.b, Math.min(1, (link.alpha ?? 1) * gain))
    }

    // A fixed "Text & icon color" that can't be read on the current scheme
    // (white picked in a dark scheme, then the wallpaper turns it light) gives
    // way to the scheme's own ink. The stored setting isn't touched.
    function readable(c) {
        const lum = x => 0.2126 * x.r + 0.7152 * x.g + 0.0722 * x.b
        return Math.abs(lum(c) - lum(Colors.background)) < 0.35 ? Colors.ink : c
    }

    function applySettings() {
        if (Object.keys(defaults).length === 0) {
            const d = {}
            // colors read from a property are live references to it, so copy them;
            // otherwise the "default" changes along with the property
            for (const k of settingKeys) {
                const v = root[k]
                d[k] = typeof v === "object" ? Qt.rgba(v.r, v.g, v.b, v.a) : v
            }
            defaults = d
        }
        const o = Settings.properties
        const linked = {}
        for (const k of settingKeys) {
            const v = o[k] !== undefined ? o[k] : (themeLayer[k] !== undefined ? themeLayer[k] : (themeDefaults[k] ?? defaults[k]))
            if (k === "panelColor" && v !== undefined && v !== null) {
                const fixed = v?.wal === undefined ? Qt.color(v) : null
                root[k] = Qt.binding(() => root.floored(fixed ?? root.walColor(v)))
                linked[k] = true   // a binding: replaced on the next change
            } else if (v?.wal !== undefined) {
                root[k] = Qt.binding(() => root.walColor(v))
                linked[k] = true
            } else if (k === "color" && typeof v === "string") {
                const fixed = Qt.color(v)
                root[k] = Qt.binding(() => root.readable(fixed))
                linked[k] = true   // a binding too: replaced on the next change
            } else if (walLinked[k] || root[k] !== v) {
                root[k] = v   // also drops a previous pywal binding
            }
        }
        walLinked = linked
    }

    Component.onCompleted: applySettings()
    Connections {
        target: Settings
        function onPropertiesChanged() { root.applySettings() }
    }
}

