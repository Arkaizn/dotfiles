pragma Singleton
import QtQuick
import qs.services

// Motion tokens: durations and easing curves for every animation in the
// shell. DESIGN.md → Motion says which one to take when.
//
//   Behavior on color { ColorAnimation { duration: Anim.fast } }
//   NumberAnimation { duration: Anim.medium; easing.type: Anim.standard }
//   SequentialAnimation { loops: Animation.Infinite; running: Anim.ambient && … }
//
// Settings → Motion: "Animation length" stretches every duration (scale) and
// "Reduce motion" makes them instant. Looping / ambient animations (pulses,
// marquees, breathing) must also check `ambient`: with every duration at 0 a
// loop would spin, and reduced motion means they shouldn't move at all.
QtObject {
    // ── Master speed ─────────────────────────────────────────────────────────
    // 1.0 = normal, 0.5 = twice as fast, 0 = instant (reduce motion)
    // a theme's own base durations and speed (services/Looks.qml writes them; empty with Blur)
    property var themeDurations: ({})
    property real themeScale: 1
    readonly property real scale: Properties.reduceMotion ? 0 : Math.max(0.25, Properties.animSpeed) * themeScale
    readonly property bool ambient: !Properties.reduceMotion

    function ms(base) { return Math.round(base * scale) }

    // ── Durations (ms) ───────────────────────────────────────────────────────
    readonly property int instant: ms(themeDurations.instant ?? 80)      // press feedback, tiny fades
    readonly property int fast: ms(themeDurations.fast ?? 120)        // hover colour / scale
    readonly property int normal: ms(themeDurations.normal ?? 180)      // show / hide, toggles, small moves
    readonly property int medium: ms(themeDurations.medium ?? 240)      // popups and pages in, height changes
    readonly property int slow: ms(themeDurations.slow ?? 340)        // drawers, page slides, expands
    readonly property int slower: ms(themeDurations.slower ?? 500)      // lockscreen stage, wizard steps
    readonly property int theme: ms(themeDurations.theme ?? 600)       // pywal crossfade, album art
    // panels hanging from the bar (dashboard, control center, launcher, …):
    // all open and close with the same pair
    readonly property int panelIn: ms(themeDurations.panelIn ?? 290)
    readonly property int panelOut: ms(themeDurations.panelOut ?? 190)
    readonly property int workspace: ms(themeDurations.workspace ?? 180)   // a theme's workspace switch (WorkspaceMarker)
    // buttons follow the user's "Animation length (ms)" (Settings → Motion → Buttons)
    readonly property int button: ms(Properties.bDuration)

    // ── Squash and stretch ───────────────────────────────────────────────────
    // 0 … 1 (Settings → Motion → Squash and stretch): pressed controls go flat and spring back
    // (components/PressSquash.qml), the switch knob and the tab highlight stretch on their way, panels
    // and dialogs land with a small settle. 0 = off (also with Reduce motion): the plain press shrink.
    // panels open from this much narrower (0…0.5 of their width; Properties.panelSquash)
    readonly property real panelNarrow: squash > 0 ? Math.max(0, Math.min(0.5, Properties.panelSquash / 100)) : 0
    readonly property real squash: Properties.reduceMotion ? 0 : Math.max(0, Math.min(1, Properties.squashAmount / 100))
    // the `scale` of a pressed control: PressSquash does the press while squash is on
    readonly property real pressScale: squash > 0 ? 1 : Properties.onPressedButtonScale
    readonly property int squashPress: ms(110)      // going flat
    readonly property int squashRelease: ms(380)    // stretch, settle, rest
    readonly property int squashMove: ms(280)       // a knob / highlight on its way

    // hover time before a tooltip shows (not scaled: it's a wait, not a motion)
    readonly property int tooltipDelay: 450

    // ── Easing curves ────────────────────────────────────────────────────────
    readonly property int standard: Easing.OutCubic     // the default: things arriving / settling
    readonly property int exit: Easing.InCubic          // things leaving
    readonly property int emphasized: Easing.OutQuint   // big moves: pages, drawers, panels
    readonly property int pop: Easing.OutBack           // pop-ins with a little overshoot
    readonly property int loop: Easing.InOutSine        // pulses, marquees, breathing
}
