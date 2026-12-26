import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services
import qs.services.lib
import "outline.js" as Outline

// ── A popup that hangs from the bar ──
// Shared by the control center, dashboard and tray menu.
//
//   BarPopup {
//       side: "right"              // flush with the bar's end (right / bottom end)
//       panelWidth: 400            // the panel on screen (width × height),
//       panelHeight: col.implicitHeight + padding * 2   // whatever edge the bar is on
//       ipcName: "controlCenter"   // → qs ipc call controlCenter toggle
//       ColumnLayout { id: col; anchors { left: parent.left; right: parent.right } ... }
//   }
//
// Any bar edge (PanelGeometry.barEdge, Part 6.6): everything is laid out
// "canonically", as if it hung down from a bar at the top — u along the bar,
// v away from it — and mapped to the real edge (services/lib/EdgeMap.js). The
// outline gets the map as a matrix; the content is only moved, never rotated.
// So a panel on a left bar is still panelWidth wide and panelHeight high;
// along that bar it's panelHeight long.
//
// Shape: one outline drawn as a Shape — inverted ("flare") corners where it
// meets the bar, rounded far corners, and the shared panel border on every
// edge except the one it shares with the bar (the bar leaves a gap in its own
// border there, see BarState / Bar.qml).
//
// Open/close: the panel unrolls away from the bar (its depth animates), the
// content slides a little and fades in. The layer surface itself never
// resizes — only items inside it — so it stays smooth.
PanelWindow {
    id: root

    // ── Config ────────────────────────────────────────────────
    // the panel's outline (closed) for a theme texture (decorations.texture, AoT's stone); "" without one
    readonly property string textureOutline: (Looks.parts.decorations ?? {}).texture ? (shape.closed ? shape.outline : shape.outline + "Z") : ""
    property string side: "right"      // "left" | "right" | "center" | "at" (left / right = the bar's start / end)
    property real atX: 0               // side "at": screen position along the bar the panel is centred on (clamped to the bar)
    property int panelWidth: 400
    property real panelHeight: 300     // fully open height, including padding
    property int maxHeight: Math.ceil(panelHeight) // most it grows to (height; along a vertical bar)
    property int padding: Tokens.space.s10
    property bool autoClose: true      // close shortly after the pointer leaves
    // Escape and a click beside the panel close it (not while it is edited in place: `fullscreen`)
    property bool dismissable: true
    property string ipcName: ""
    // its place along the bar from Settings.panels.<placeId> (PanelGeometry,
    // the panel editor): "start" | "center" | "end" | fraction; "" = `side` decides
    property string placeId: ""
    // live editing (EditMode): the surface covers the screen so a dragged part
    // can follow the pointer anywhere; only the panel takes input (mask)
    property bool fullscreen: false
    // above the panel, not clipped, window coordinates: for drag ghosts
    readonly property alias overlay: overlayItem
    // the panel's frame (unrolled part, incl. flares), for grips on its edges
    // (ResizeHandle); panelRect() = the panel itself in it, real coordinates
    readonly property alias frameItem: frame

    default property alias content: body.data

    // ── State ─────────────────────────────────────────────────
    property bool shown: false         // logical state; `visible` lags during the close animation
    property real reveal: 0            // 0 = closed, 1 = fully open
    property bool hasBeenHovered: false

    // Auto-close only counts down once the pointer is off the popup AND off
    // the bar on this screen (moving popup → bar keeps it open).
    readonly property bool _barHovered: BarState.hoveredBars[screen?.name ?? ""] === true
    on_BarHoveredChanged: _updateAutoClose()
    function _updateAutoClose() {
        if (!autoClose || !shown) return
        if (popupHover.hovered || _barHovered) autoCloseTimer.stop()
        else if (hasBeenHovered) autoCloseTimer.restart()
    }

    signal opening()
    signal popupClosed()

    // ── Edge + canonical sizes ────────────────────────────────
    // floating (the panel editor dragged it off the bar): anywhere on the screen,
    // all corners round, fades in; the maths below then runs as for a top bar
    readonly property bool floating: _place !== null && _place.attach === "float"
    readonly property string edge: floating ? "top" : PanelGeometry.barEdge
    readonly property bool vertical: EdgeMap.vertical(edge)
    readonly property real alongLen: vertical ? panelHeight : panelWidth    // along the bar
    readonly property real depthLen: vertical ? panelWidth : panelHeight    // away from it
    readonly property real screenAlong: EdgeMap.along(edge, screen?.width ?? 2560, screen?.height ?? 1440)
    readonly property real screenAcross: EdgeMap.across(edge, screen?.width ?? 2560, screen?.height ?? 1440)

    // where along the bar: `side`, or the panel editor's place (placeId). Flush
    // with an end of the bar (start / end, or a place that reaches it) = no
    // inverted corner on that side.
    readonly property var _place: placeId !== "" ? PanelGeometry.panel(placeId) : null
    readonly property var _along: _place ? _place.along : side === "left" ? "start" : side === "right" ? "end" : "center"
    readonly property int _free: EdgeMap.place(_along, alongLen + 2 * Properties.flareRadius, screenAlong, Properties.barInset)
    readonly property string placeSide: side === "at" ? "at"
        : _along === "start" || (_place && _free <= Properties.barInset) ? "left"
        : _along === "end" || (_place && _free >= screenAlong - Properties.barInset - alongLen - 2 * Properties.flareRadius) ? "right"
        : "center"
    readonly property int flareL: floating || placeSide === "left" ? 0 : Properties.flareRadius
    readonly property int flareR: floating || placeSide === "right" ? 0 : Properties.flareRadius

    // Current geometry — corners shrink with the panel so it never folds over itself
    // 1 at rest; dips for a moment when the panel lands (squash and stretch, see openAnim)
    property real settle: 1
    readonly property real h: floating ? depthLen : depthLen * reveal * settle   // depth unrolled now
    readonly property real r: Math.min(Properties.panelRadius, h / 2)
    // floating: where (its centre as a fraction of the screen, kept on it)
    readonly property real _sw: screen?.width ?? 2560
    readonly property real _sh: screen?.height ?? 1440
    // (always an object: bindings reading it can run before `floating` settles)
    readonly property var _floatRect: ({
        x: Math.round(Snap.clamp((_place?.x ?? 0.5) * _sw - panelWidth / 2, 0, _sw - panelWidth)),
        y: Math.round(Snap.clamp((_place?.y ?? 0.5) * _sh - panelHeight / 2, 0, _sh - panelHeight)),
        w: panelWidth, h: Math.ceil(panelHeight) })
    // ── theme shape (Looks.parts.shape; all unset with Blur = today's outline) ──
    // join "none": the panel floats `panelGap` px below the bar with its own top edge;
    // "straight" / "cut": it butts against the bar, whose line runs on (no flares:
    // Properties.flareRadius is 0 then). Cut corners: `cuts.panel` on the corners
    // `cutCorners` names (all / far / br / tl).
    readonly property var _shape: Looks.parts.shape ?? {}
    readonly property bool _joined: _shape.join === undefined || _shape.join === "concave"
    readonly property bool _floatsBelow: !floating && _shape.join === "none"
    readonly property int gap: _floatsBelow ? (_shape.panelGap ?? 6) : 0
    readonly property real _cut: _shape.cuts?.panel ?? 0
    // the theme outline replaces today's only where today's can't draw it
    readonly property bool _themed: !floating && (_floatsBelow || _cut > 0) && flareL === 0 && flareR === 0
    readonly property var _corners: {
        const c = Math.min(_cut, h / 2), which = _shape.cutCorners ?? "all"
        const cut = n => (which === "all" || (which === "far" && (n === "bl" || n === "br")) || which === n) ? { cut: c } : (n === "tl" || n === "tr") && !_floatsBelow ? 0 : r
        return { tl: cut("tl"), tr: cut("tr"), br: cut("br"), bl: cut("bl") }
    }
    // cut corners out of the blur region as stairs (Region has no diagonals), surface coordinates
    readonly property var _stairs: _themed && _cut > 0 && root.blurOn
        ? Outline.cutStairs(alongD, Math.ceil(h), _corners, 4).map(s => _m(oxD + flareL + s.x, gap + s.y, s.w, s.h)) : []
    // always blurred behind (TH-D9); a theme without blur gets a nearly opaque fill instead
    readonly property bool blurOn: true
    // the theme's rails go on a closed theme outline only (a panel floating below the bar)
    readonly property bool _railed: _themed && _floatsBelow
    // the theme's shadow under the panel (SurfaceShadow, ThemeParts.shadowSpec; 0 with Blur): the surface
    // gets that much more depth, the mask stays the panel
    readonly property int shadowRoom: ThemeParts.shadowSpec(Looks.parts.effects, Looks.parts.shape, floating ? "dialog" : "panel").room

    readonly property real fl: Math.min(flareL, Math.max(0, h - r))
    readonly property real fr: Math.min(flareR, Math.max(0, h - r))

    visible: false
    color: "transparent"
    exclusiveZone: 0
    // takes the keyboard while open, so Escape reaches it (a popup with fields sets the same)
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    // a click beside the panel closes it; shows before the panel does (`shown` is set first), so it lies under it
    // (it leaves the panel out: its stacking against this surface isn't ours to decide, see ClickAway)
    ClickAway {
        id: away
        screen: root.screen
        // (not while `autoClose` is off: a password is being typed, the layout edited, a game played)
        active: root.shown && root.dismissable && root.autoClose && !root.fullscreen
        // this surface's corner in the layer's coordinates: both start beside the bar; a floating panel's
        // surface covers the bar too
        readonly property real dx: root.floating ? -originX : root.edge === "right" ? width - root.width : 0
        readonly property real dy: root.floating ? -originY : root.edge === "bottom" ? height - root.height : 0
        hole: Qt.rect(dx + frame.x, dy + frame.y, frame.width, frame.height)
        onClicked: root.close()
    }
    exclusionMode: floating ? ExclusionMode.Ignore : ExclusionMode.Normal
    // The surface spans the whole edge (floating: the screen); the panel moves
    // inside it (`ox`), so moving to a new spot is an animation, not a surface resize.
    anchors {
        top: floating || EdgeMap.anchors(edge).top
        bottom: floating || EdgeMap.anchors(edge).bottom
        left: floating || EdgeMap.anchors(edge).left
        right: floating || EdgeMap.anchors(edge).right
    }
    // the surface's depth: the most the panel needs, or nearly the screen while editing
    readonly property int surfDepth: (fullscreen ? Math.max(depthMax, screenAcross - 80) : depthMax) + gap + shadowRoom
    readonly property int depthMax: vertical ? panelWidth : maxHeight
    implicitWidth: vertical ? surfDepth : 0
    implicitHeight: vertical ? 0 : surfDepth
    // along the bar: the panel + its flares
    readonly property real implicitAlong: alongLen + flareL + flareR

    // ── API ───────────────────────────────────────────────────
    // `scr`: the screen whose bar was clicked (optional) — opens there.
    function toggle(scr) {
        if (shown && (!scr || scr === screen)) close()
        else open(scr)
    }

    function open(scr) {
        // No screen given (keybind / IPC): open on the focused output.
        if (!scr && !shown && (Compositor.isNiri || Compositor.isHyprland)) {
            Compositor.focusedOutput(name => {
                const s = Quickshell.screens.find(x => x.name === name)
                root.open(s ?? root.screen ?? Quickshell.screens[0])
            })
            return
        }
        if (scr && scr !== screen) {
            BarState.detach(_id)
            screen = scr
        }
        if (!screen) screen = Quickshell.screens[0]
        closeAnim.stop()
        autoCloseTimer.stop()
        hasBeenHovered = false
        shown = true
        visible = true
        _attach()
        opening()
        // a theme's surface-open animation: the panel is there at full size, the overlay plays
        if (surfaceOpen.custom && !floating) { reveal = 1; surfaceOpen.play(true) }
        else openAnim.start()
    }

    function close() {
        if (!shown) return
        shown = false
        openAnim.stop()
        settle = 1
        bulge = 0
        autoCloseTimer.stop()
        if (surfaceOpen.custom && !floating) surfaceOpen.play(false)
        else closeAnim.start()
    }
    // the end of a close (either animation)
    function _closed() {
        if (root.shown) return
        root.visible = false
        BarState.detach(root._id)
        root.popupClosed()
        root.reveal = 0
        root.settle = 1
        root.bulge = 0
    }

    // the panel (without flares) in frameItem, real coordinates: for grips
    function panelRect() { return EdgeMap.mapRect(edge, h, flareL, 0, alongD, h) }

    // ── Internals ─────────────────────────────────────────────
    readonly property string _id: "barpopup:" + (ipcName || String(root))

    // side "at": start of the panel (incl. flares) along the bar, kept on the bar
    readonly property int _atLeft: {
        const x = Math.round(atX - implicitAlong / 2)
        return Math.max(Properties.barInset, Math.min(screenAlong - Properties.barInset - implicitAlong, x))
    }
    // where the panel sits on its own (start / end / center of the bar, or its place)
    readonly property int _fixedLeft: placeSide === "left" ? Properties.barInset
                                    : placeSide === "right" ? screenAlong - Properties.barInset - implicitAlong
                                    : _place ? _free
                                    : Math.floor((screenAlong - implicitAlong) / 2)

    // start of the panel (incl. flares) along the surface; animates for side "at"
    // and while the panel editor moves it
    property real ox: side === "at" ? _atLeft : _fixedLeft
    Behavior on ox {
        enabled: root.shown && (root.side === "at" || root.placeId !== "")
        NumberAnimation { duration: Anim.medium; easing.type: Anim.standard }
    }

    // squash and stretch (Anim.squash; owner 12-26: squash only WHILE it opens; no bounce at the
    // end, that looked goofy): while the depth gives (`settle`), the free sides
    // give a few pixels too: not the side at a screen edge, and never past the screen. The content is
    // scaled with it (`body`), so the whole panel moves as one piece.
    // (owner, 12-26: not wide while it opens but narrow, "closed and getting bigger"; the same back)
    readonly property real narrow: 1
    property real bulge: 0             // -1 … 1, animated by openAnim
    readonly property real _bulgePx: floating ? 0 : -alongLen * Anim.panelNarrow / 2 * bulge
    // (a panel at a screen edge moves only its free side, by the whole amount)
    readonly property real bL: placeSide === "left" ? 0 : Math.min(_bulgePx * (placeSide === "right" ? 2 : 1), ox)
    readonly property real bR: placeSide === "right" ? 0 : Math.min(_bulgePx * (placeSide === "left" ? 2 : 1), Math.max(0, screenAlong - ox - implicitAlong))
    readonly property real oxD: ox - bL
    readonly property real alongD: alongLen + bL + bR
    readonly property real implicitAlongD: alongD + flareL + flareR
    onOxDChanged: if (shown) _attach()

    function _attach() {
        const s = screen
        if (!s) return
        // floating, or a theme whose panels don't merge into the bar: the bar keeps its whole outline
        if (floating || !_joined) { BarState.detach(_id); return }
        BarState.attach(_id, s.name, oxD, oxD + implicitAlongD, placeSide)
    }

    onImplicitAlongDChanged: if (shown) _attach()
    onFloatingChanged: if (shown) _attach()
    on_JoinedChanged: if (shown) _attach()

    // unrolls, then (squash and stretch, Anim.squash) lands: gives a little and comes back. `settle`
    // shortens the unrolled depth, so the surface, its mask, blur and outline all move together and
    // nothing grows past the surface; `reveal` stays at 1 (things wait for `reveal === 1`).
    // with the squash the unrolling is a little shorter: the light landing after it adds its own time
    // (owner 12-26: the opening felt too slow)
    readonly property int _inMs: Anim.squash > 0 ? Math.round(Anim.panelIn * 0.8) : Anim.panelIn
    SequentialAnimation {
        id: openAnim
        // it comes out narrow and grows to its width while it unrolls
        ScriptAction { script: root.bulge = Anim.squash > 0 && root.reveal < 0.5 ? root.narrow : root.bulge }
        ParallelAnimation {
            NumberAnimation {
                target: root; property: "reveal"; to: 1
                duration: root._inMs; easing.type: Anim.standard
            }
            NumberAnimation {
                target: root; property: "bulge"; to: 0
                duration: root._inMs; easing.type: Anim.standard
            }
        }
    }

    // rolls back; with the squash it gets narrow again on the way (the opening the other way round)
    ParallelAnimation {
        id: closeAnim
        onFinished: root._closed()
        NumberAnimation {
            target: root; property: "reveal"; to: 0
            duration: Anim.panelOut; easing.type: Anim.exit
        }
        NumberAnimation {
            target: root; property: "bulge"; to: Anim.squash > 0 ? root.narrow : 0
            duration: Anim.panelOut; easing.type: Anim.exit
        }
    }

    Timer {
        id: autoCloseTimer
        interval: 500
        onTriggered: root.close()
    }

    IpcHandler {
        target: root.ipcName
        enabled: root.ipcName !== ""
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
    }

    // the same functions for the rest of the shell: Panels.toggle(ipcName, screen)
    readonly property var _panel: ({ toggle: scr => root.toggle(scr), open: scr => root.open(scr), close: () => root.close() })
    Component.onCompleted: if (ipcName !== "") Panels.register(ipcName, _panel)
    Component.onDestruction: { Panels.unregister(ipcName, _panel); if (ipcName !== "") Panels.setOpen(ipcName, null) }
    // where it is while open (Panels.openState): others make room for it
    readonly property var _openInfo: shown && !floating && ipcName !== ""
        ? { screen: screen?.name ?? "", edge: edge, x0: oxD + flareL, x1: oxD + flareL + alongD } : null
    on_OpenInfoChanged: if (ipcName !== "") Panels.setOpen(ipcName, _openInfo)

    // ── Regions ───────────────────────────────────────────────
    mask: Region { item: frame }

    // canonical rectangle → surface rectangle (for the regions below)
    function _m(u, v, w, d) { return EdgeMap.mapRect(edge, surfDepth, u, v, w, d) }
    readonly property var _body: floating ? _floatRect : _m(oxD + flareL, gap, alongD, Math.ceil(h))
    readonly property var _bodyR: floating ? { tl: r, tr: r, br: r, bl: r }
                                : _themed ? EdgeMap.corners(edge, { outerStart: typeof _corners.tl === "number" ? _corners.tl : 0, outerEnd: typeof _corners.tr === "number" ? _corners.tr : 0,
                                                                    innerEnd: typeof _corners.br === "number" ? _corners.br : 0, innerStart: typeof _corners.bl === "number" ? _corners.bl : 0 })
                                : EdgeMap.corners(edge, { outerStart: 0, outerEnd: 0, innerEnd: r, innerStart: r })
    readonly property var _flL: _m(oxD + flareL - fl, 0, fl, fl)
    readonly property var _flLc: _m(oxD + flareL - fl * 2, 0, fl * 2, fl * 2)
    readonly property var _flR: _m(oxD + flareL + alongD, 0, fr, fr)
    readonly property var _flRc: _m(oxD + flareL + alongD, 0, fr * 2, fr * 2)

    // Body (rounded far corners) + each flare = its square minus a circle,
    // so the inverted corners are blurred too. A theme without blur: none.
    BackgroundEffect.blurRegion: blurOn ? _blurRegion : null
    property Region _blurRegion: Region {
        x: root._body.x; y: root._body.y
        width: root._body.w; height: root._body.h
        topLeftRadius: root._bodyR.tl; topRightRadius: root._bodyR.tr
        bottomRightRadius: root._bodyR.br; bottomLeftRadius: root._bodyR.bl

        Region {
            x: root._flL.x; y: root._flL.y
            width: root._flL.w; height: root._flL.h
            Region {
                shape: RegionShape.Ellipse; intersection: Intersection.Subtract
                x: root._flLc.x; y: root._flLc.y
                width: root._flLc.w; height: root._flLc.h
            }
        }
        Region {
            x: root._flR.x; y: root._flR.y
            width: root._flR.w; height: root._flR.h
            Region {
                shape: RegionShape.Ellipse; intersection: Intersection.Subtract
                x: root._flRc.x; y: root._flRc.y
                width: root._flRc.w; height: root._flRc.h
            }
        }
        // a theme's cut corners (empty with Blur: every stair has size 0)
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[0] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[1] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[2] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[3] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[4] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[5] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[6] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[7] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[8] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[9] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[10] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[11] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[12] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[13] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[14] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: root._stairs[15] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        // while a theme's open / close plays: only what is drawn (SurfaceOpen.cover)
        Region { intersection: Intersection.Intersect; readonly property bool on: surfaceOpen.playing
                 x: on ? surfaceOpen.x + surfaceOpen.cover.x : 0; y: on ? surfaceOpen.y + surfaceOpen.cover.y : 0
                 width: on ? surfaceOpen.cover.width : 100000; height: on ? surfaceOpen.cover.height : 100000 }
    }

    // ── Visuals ───────────────────────────────────────────────
    // the theme's shadow (stage 4): under the panel, in `frame`'s box but not clipped by it; on a panel
    // attached to the bar it stops at the bar side
    Item {
        visible: root.shadowRoom > 0
        x: frame.x; y: frame.y; width: frame.width; height: frame.height
        opacity: frame.opacity
        scale: frame.scale
        Item {
            width: root.implicitAlongD
            height: root.h
            transform: Matrix4x4 { matrix: EdgeMap.qmatrix(EdgeMap.matrix(root.edge, root.h)) }
            Item {
                clip: !root.floating
                x: -root.shadowRoom; y: root.floating ? -root.shadowRoom : 0
                width: parent.width + root.shadowRoom * 2
                height: parent.height + root.shadowRoom * (root.floating ? 2 : 1)
                SurfaceShadow {
                    x: root.shadowRoom; y: root.floating ? root.shadowRoom : 0
                    width: root.implicitAlongD; height: root.h
                    surface: root.floating ? "dialog" : "panel"
                    path: shape.closed ? shape.outline : shape.outline + "Z"
                    settled: root.reveal >= 1 && !surfaceOpen.playing
                }
            }
        }
    }

    // the unrolled part (panel + flares), real coordinates; clips the content
    Item {
        id: frame
        readonly property var g: root.floating ? root._floatRect : root._m(root.oxD, root.gap, root.implicitAlongD, Math.ceil(root.h))
        x: g.x
        y: g.y
        width: g.w
        height: g.h
        clip: true
        // Escape closes the popup, unless something inside took it (a password field, an open sheet)
        focus: true
        // (while a layout is being edited Escape ends the editing, like Done)
        Keys.onEscapePressed: event => {
            if (EditMode.target !== "") EditMode.stop()
            else if (root.dismissable && !root.fullscreen) root.close()
            else event.accepted = false
        }
        // floating: fades and grows in instead of unrolling
        opacity: root.floating ? root.reveal : 1
        scale: root.floating ? (0.96 + 0.04 * root.reveal) * root.settle : 1

        HoverHandler {
            id: popupHover
            enabled: root.autoClose
            onHoveredChanged: {
                if (hovered) root.hasBeenHovered = true
                root._updateAutoClose()
            }
        }

        // the outline, drawn canonically and mapped to the edge
        Item {
            width: root.implicitAlongD
            height: root.h
            transform: Matrix4x4 { matrix: EdgeMap.qmatrix(EdgeMap.matrix(root.edge, root.h)) }

            Shape {
                id: shape
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                readonly property string outline: root.floating
                    ? Outline.rounded(root.panelWidth, root.h, root.r, Properties.panelBorderWidth / 2)
                    : root._themed
                    ? Outline.shaped(root.alongD, root.h, root._corners, Properties.panelBorderWidth / 2, !root._floatsBelow, 0)
                    : Outline.panel(root.flareL, root.flareL + root.alongD, root.h,
                                    root.fl, root.fr, root.r, Properties.panelBorderWidth / 2)
                // closed already: rounded() and a floating theme outline end in Z
                readonly property bool closed: root.floating || (root._themed && root._floatsBelow)

                ShapePath {
                    fillColor: Properties.panelColor
                    strokeColor: "transparent"
                    PathSvg { path: shape.closed ? shape.outline : shape.outline + "Z" }
                }
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: popupRails.on && root._railed ? "transparent" : Properties.panelBorder
                    strokeWidth: Properties.panelBorderWidth
                    PathSvg { path: shape.outline }
                }
            }
        }

        // the theme's texture on bar panels (ThemeParts.js: decorations texture, AoT's stone): over the fill,
        // under the content, clipped by the look to `textureOutline`
        PartSlots { anchors.fill: parent; part: "decorations"; fields: ["texture"]; host: root }

        // a theme's double rail + ornaments (ORV v10), above the content
        Item {
            z: 2
            width: root.implicitAlongD
            height: root.h
            transform: Matrix4x4 { matrix: EdgeMap.qmatrix(EdgeMap.matrix(root.edge, root.h)) }
            RailFrame {
                id: popupRails
                visible: on && root._railed
                x: root.flareL
                width: root.alongD
                height: root.h
                corners: root._corners
                readonly property var deco: Looks.parts.decorations ?? {}
                readonly property var parts: deco.panel ?? []
                diamond: deco.corners === "diamonds" ? 9 : 0
                chevron: parts.includes("chevron-top") ? "top" : ""
                node: parts.includes("node-bottom") ? "bottom" : ""
                brackets: parts.includes("corner-brackets") ? ["tl", "tr", "br", "bl"] : []
            }
        }

        // Content: slides away from the bar a bit and fades in as the panel unrolls
        Item {
            id: body
            readonly property var g: EdgeMap.mapRect(root.edge, root.h, root.flareL + root.padding,
                                                     root.padding - (1 - root.reveal) * 24,
                                                     root.alongLen - root.padding * 2, root.depthLen - root.padding * 2)
            x: g.x
            y: g.y
            width: g.w
            height: g.h
            opacity: Math.min(1, root.reveal * 1.5)
            // squash and stretch: the content gives with the panel as one piece (same factors as the
            // drawn panel, from the panel's own corner at the bar)
            transform: Scale {
                readonly property real along: root.alongLen > 0 ? root.alongD / root.alongLen : 1
                readonly property real depth: root.floating ? 1 : root.settle
                xScale: root.vertical ? depth : along
                yScale: root.vertical ? along : depth
                origin.x: root.edge === "right" ? body.width + root.padding : -root.padding
                origin.y: root.edge === "bottom" ? body.height + root.padding : -root.padding
            }
        }
    }

    // the theme's surface-open animation (Looks.parts.surfaceOpen; not used with Blur)
    SurfaceOpen {
        id: surfaceOpen
        target: frame
        role: "popup"
        x: frame.x; y: frame.y; width: frame.width; height: frame.height
        z: 5
        onFinished: opening => { if (!opening) root._closed() }
    }

    Item {
        id: overlayItem
        anchors.fill: parent
        z: 10
    }
}
