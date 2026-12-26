import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects
import qs.services
import qs.services.lib
import qs.components
import "."
import "../../components/outline.js" as Outline

// The bar, on the screen edge set in Settings → Panel editor (PanelGeometry:
// top / bottom / left / right, thickness). Laid out "canonically" like a top
// bar — u along it, v from the screen edge inwards — and mapped to its real
// edge with EdgeMap (the outline as a matrix; content is only moved).
PanelWindow {
    id: bar

    // for multiple Moniors
    required property var modelData
    screen: modelData

    readonly property string edge: PanelGeometry.barEdge
    readonly property bool vertical: EdgeMap.vertical(edge)
    anchors {
        top: EdgeMap.anchors(edge).top
        bottom: EdgeMap.anchors(edge).bottom
        left: EdgeMap.anchors(edge).left
        right: EdgeMap.anchors(edge).right
    }
    // space between the screen edge and the bar
    margins {
        top: edge === "top" ? PanelGeometry.barGap : 0
        bottom: edge === "bottom" ? PanelGeometry.barGap : 0
        left: edge === "left" ? PanelGeometry.barGap : 0
        right: edge === "right" ? PanelGeometry.barGap : 0
    }

    // while edited live the surface covers the screen (a dragged module can go
    // anywhere, the toolbar hangs beside it); only the bar + toolbar take input then
    readonly property bool editing: EditMode.target === "bar" && EditMode.screen === (screen?.name ?? "")
    // Settings → Panel editor; while its grip is dragged the bar shows liveThickness,
    // the exclusive zone (windows move) only follows on release
    readonly property int thickness: liveThickness > 0 ? liveThickness : PanelGeometry.barThickness
    property int liveThickness: 0
    // the surface across the edge (its depth): the bar, or nearly the screen while editing
    readonly property int depth: editing ? Math.max(thickness, EdgeMap.across(edge, screen?.width ?? 2560, screen?.height ?? 1440) - 20) : thickness + overhang
    // a theme's bar decoration that hangs below the bar (Cyberpunk's ticks / status line, Spider's spider;
    // ThemeParts.LOOKS overhang): the surface grows by it, the exclusive zone doesn't, and the strip takes
    // no input except `decoInput` (an item a decoration hands over). Top bar only; 0 with Blur.
    readonly property int overhang: edge === "top" ? Math.max(shadowRoom, ThemeParts.look(Looks.parts.decorations, "decorations", ["bar", "lily", "crystals", "spider", "texture"]).overhang ?? 0) : 0
    // the theme's shadow under the bar (stage 4, SurfaceShadow; top bar only, 0 with Blur): part of the overhang
    readonly property int shadowRoom: edge === "top" ? ThemeParts.shadowSpec(Looks.parts.effects, Looks.parts.shape, "bar").room : 0
    readonly property string shadowOutline: shadowRoom <= 0 ? ""
        : themedOutline ? Outline.shaped(rectangle.width, thickness, corners, 0, false, lean)
        : Outline.shaped(rectangle.width, rectangle.height, { tl: rectangle.topLeftRadius, tr: rectangle.topRightRadius,
                                                              br: rectangle.bottomRightRadius, bl: rectangle.bottomLeftRadius }, 0, false, 0)
    property Item decoInput: null
    // the bar body's outline for a theme texture (decorations.texture, AoT's stone), in the body's coordinates
    readonly property string textureOutline: (Looks.parts.decorations ?? {}).texture
        ? Outline.shaped(rectangle.width, rectangle.height, { tl: rectangle.topLeftRadius, tr: rectangle.topRightRadius,
                                                              br: rectangle.bottomRightRadius, bl: rectangle.bottomLeftRadius }, 0, false, 0) : ""
    implicitHeight: vertical ? 0 : depth
    implicitWidth: vertical ? depth : 0
    exclusiveZone: PanelGeometry.barThickness
    mask: editing ? editRegion : overhang > 0 ? decoRegion : null
    property Region decoRegion: Region {
        item: barContent
        Region { item: bar.decoInput }
    }
    property Region editRegion: Region {
        item: barContent
        Region { item: editToolbar }
        Region { item: thicknessGrip }
    }
    color: "transparent"
    aboveWindows: true

    // the surface along the edge
    readonly property real alongLen: vertical ? height : width

    // Popups attached to this bar (see BarPopup / BarState); side "left" / "right"
    // = flush with its start / end
    readonly property var attached: BarState.forScreen(bar.screen?.name ?? "")
    readonly property bool squareStart: attached.some(a => a.side === "left")
    readonly property bool squareEnd: attached.some(a => a.side === "right")

    // ── theme shape (Looks.parts.shape; unset with Blur and the rounded themes) ──
    // square / cut / hud corners or a parallelogram (lean) replace the rounded
    // rectangle: the outline is then drawn as one path, fill and border.
    readonly property var shapePart: Looks.parts.shape ?? {}
    readonly property bool themedOutline: ["square", "cut", "hud", "parallelogram"].includes(shapePart.outline)
    readonly property real lean: shapePart.outline === "parallelogram" ? (shapePart.lean ?? 7) * 2 : 0
    readonly property var corners: {
        const c = shapePart.outline === "cut" || shapePart.outline === "hud" ? (shapePart.cuts?.bar ?? 0) : 0
        const v = c > 0 ? { cut: Math.min(c, thickness / 2) } : 0
        return { tl: v, tr: v, br: v, bl: v }
    }
    // always blurred behind (TH-D9): a theme without blur (effects.blur false: Bleach,
    // Spider) only gets a nearly opaque fill on top (Properties.panelAlphaFloor)
    readonly property bool blurOn: true
    // cut corners / a parallelogram's outside corners out of the blur region as
    // stairs, in the surface's coordinates (a leaning vertical bar keeps the rectangle)
    readonly property var stairs: !themedOutline || (lean > 0 && bar.vertical) ? []
        : (lean > 0 ? Outline.leanStairs(rectangle.width, rectangle.height, lean, 6)
                    : Outline.cutStairs(rectangle.width, rectangle.height, corners, 3))
            .map(s => ({ x: rectangle.x + barContent.x + s.x, y: rectangle.y + barContent.y + s.y, w: s.w, h: s.h }))

    BackgroundEffect.blurRegion: blurOn ? barBlur : null
    property Region barBlur: Region {
        item: rectangle
        topLeftRadius: rectangle.topLeftRadius
        topRightRadius: rectangle.topRightRadius
        bottomRightRadius: rectangle.bottomRightRadius
        bottomLeftRadius: rectangle.bottomLeftRadius
        // a theme's cut corners (none with Blur: every stair has size 0)
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[0] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[1] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[2] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[3] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[4] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[5] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[6] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[7] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[8] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[9] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[10] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
        Region { intersection: Intersection.Subtract; readonly property var s: bar.stairs[11] ?? null
                 x: s ? s.x : 0; y: s ? s.y : 0; width: s ? s.w : 0; height: s ? s.h : 0 }
    }

    // Everything on the bar lives in here, so this one HoverHandler sees the
    // pointer over the background *and* over every button on top of it
    // (bar popups stay open while the pointer is anywhere on the bar).
    Item {
        id: barContent
        readonly property var r: EdgeMap.mapRect(bar.edge, bar.depth, 0, 0, bar.alongLen, bar.thickness)
        x: r.x
        y: r.y
        width: r.w
        height: r.h

        HoverHandler {
            id: barHover
            onHoveredChanged: BarState.setBarHovered(bar.screen?.name ?? "", hovered)
        }

        // the theme's shadow under the bar (SAO / Ghoul … soft, Spider hard)
        SurfaceShadow {
            visible: !bar.editing
            x: rectangle.x; y: rectangle.y; width: rectangle.width; height: rectangle.height
            surface: "bar"
            path: bar.shadowOutline
        }

        Rectangle {
            id: rectangle
            anchors.fill: parent
            anchors.leftMargin: bar.vertical ? 0 : Properties.barInset
            anchors.rightMargin: bar.vertical ? 0 : Properties.barInset
            anchors.topMargin: bar.vertical ? Properties.barInset : 0
            anchors.bottomMargin: bar.vertical ? Properties.barInset : 0
            // a theme outline paints its own fill (the path below)
            color: bar.themedOutline ? "transparent" : Properties.panelColor
            // the side facing the screen is squared off where a popup hangs flush from that end
            property real innerStart: bar.themedOutline || bar.squareStart ? 0 : Properties.barRadius
            property real innerEnd: bar.themedOutline || bar.squareEnd ? 0 : Properties.barRadius
            Behavior on innerStart { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
            Behavior on innerEnd { NumberAnimation { duration: Anim.fast; easing.type: Anim.standard } }
            readonly property real outerR: bar.themedOutline ? 0 : Properties.barRadius
            readonly property var c: EdgeMap.corners(bar.edge, { outerStart: outerR, outerEnd: outerR,
                                                                  innerEnd: innerEnd, innerStart: innerStart })
            topLeftRadius: c.tl
            topRightRadius: c.tr
            bottomRightRadius: c.br
            bottomLeftRadius: c.bl

            // long-press an empty spot of the bar: edit it live (BarEditLayer)
            TapHandler {
                onLongPressed: EditMode.start("bar", bar.screen?.name ?? "")
            }

            // Border, with a gap wherever a popup is attached so the two
            // outlines join into one. Drawn canonically, mapped to the edge.
            Item {
                id: borderBox
                readonly property real len: bar.vertical ? rectangle.height : rectangle.width
                width: len
                height: bar.thickness
                transform: Matrix4x4 { matrix: EdgeMap.qmatrix(EdgeMap.matrix(bar.edge, bar.thickness)) }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    // a theme outline: its fill (Blur: no fill here, the Rectangle paints it)
                    ShapePath {
                        fillColor: bar.themedOutline ? Properties.panelColor : "transparent"
                        strokeColor: "transparent"
                        PathSvg { path: bar.themedOutline ? Outline.shaped(borderBox.len, bar.thickness, bar.corners, 0, false, bar.lean) : "" }
                    }
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: barRails.on ? "transparent" : Properties.panelBorder
                        strokeWidth: Tokens.border.bar
                        PathSvg {
                            path: bar.themedOutline
                                ? Outline.shaped(borderBox.len, bar.thickness, bar.corners, Tokens.border.bar / 2, false, bar.lean)
                                : Outline.bar(
                                borderBox.len, bar.thickness,
                                Properties.barRadius, Properties.barRadius,
                                rectangle.innerEnd, rectangle.innerStart,
                                bar.attached.map(a => [a.x0 - Properties.barInset, a.x1 - Properties.barInset]),
                                Tokens.border.bar / 2)
                        }
                    }
                }
            }

            // a theme's double rail + ornaments (ORV v10), in the outline's coordinates
            Item {
                width: borderBox.len
                height: bar.thickness
                transform: Matrix4x4 { matrix: EdgeMap.qmatrix(EdgeMap.matrix(bar.edge, bar.thickness)) }
                RailFrame {
                    id: barRails
                    anchors.fill: parent
                    corners: bar.corners
                    readonly property var deco: Looks.parts.decorations ?? {}
                    diamond: deco.corners === "diamonds" ? 7 : 0
                    barChevronX: (deco.bar ?? []).includes("chevron") ? parent.width / 2 : -1
                }
            }

            // the theme's bar decorations (ThemeParts.js), behind the sections
            PartSlots { anchors.fill: parent; part: "decorations"; fields: ["bar", "lily", "crystals", "spider", "texture"]; host: bar }
        }

        // Call Bar Buttons
        Left { id: leftSection; screenName: bar.screen?.name ?? ""; editing: bar.editing; dragId: editLayer.dragId }
        Middle { id: middle; screenName: bar.screen?.name ?? ""; editing: bar.editing; dragId: editLayer.dragId }
        Right { id: rightSection; screenName: bar.screen?.name ?? ""; editing: bar.editing; dragId: editLayer.dragId }

        // the desktop pets, walking along the bar (services/Pets.qml, modules/pets/PetRun.qml).
        // A Loader by file name: a mistake in there can't take the bar down with it
        // It gets the pointer's place from the HoverHandler above; it has none of its own
        // (an item over the buttons that takes hover would leave them without)
        Loader {
            id: petLane
            anchors.fill: rectangle
            active: Pets.active && Pets.onBar && !bar.editing && Pets.showsOnScreen(bar.screen)
            source: "../pets/PetRun.qml"
            onLoaded: {
                item.sections = [leftSection, middle.centerLeftSection, middle.centerSection, middle.centerRightSection, rightSection]
                item.barX = Qt.binding(() => barHover.point.position.x - petLane.x)
                item.barHovered = Qt.binding(() => barHover.hovered)
                item.screenName = Qt.binding(() => bar.screen?.name ?? "")
            }
        }

        BarEditLayer {
            id: editLayer
            anchors.fill: parent
            screenName: bar.screen?.name ?? ""
            sections: [leftSection, middle.centerLeftSection, middle.centerSection, middle.centerRightSection, rightSection]
            overlay: overlay
            toolbar: editToolbar
        }
    }

    // toolbar + thickness grip: on the bar's inner side, in the middle
    BarEditToolbar {
        id: editToolbar
        editor: editLayer
        readonly property var p: EdgeMap.mapRect(bar.edge, bar.depth, (bar.alongLen - (bar.vertical ? height : width)) / 2,
                                                 bar.thickness + 16, bar.vertical ? height : width, bar.vertical ? width : height)
        x: p.x
        y: p.y
    }

    ResizeHandle {
        id: thicknessGrip
        visible: bar.editing && editLayer.dragId === ""
        horizontal: bar.vertical
        sign: bar.edge === "bottom" || bar.edge === "right" ? -1 : 1
        readonly property var p: EdgeMap.mapRect(bar.edge, bar.depth, (bar.alongLen - (bar.vertical ? height : width)) / 2,
                                                 bar.thickness - 4, bar.vertical ? height : width, bar.vertical ? width : height)
        x: p.x
        y: p.y
        property real start: 0
        onStarted: start = bar.thickness
        onMoved: d => bar.liveThickness = Snap.resize(start, d, PanelGeometry.limits["bar.thickness"][0], PanelGeometry.limits["bar.thickness"][1], 2)
        onDone: { if (bar.liveThickness > 0) PanelGeometry.set("bar", "thickness", bar.liveThickness); bar.liveThickness = 0 }
    }

    // drag ghost of the live editor: above everything, not clipped to the bar
    Item {
        id: overlay
        anchors.fill: parent
        z: 100
    }
}
