import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// Theme page → Colours (engine-colours.png): the global "colours from wallpaper" switch, the active
// theme's own choice (Follow / Fixed / From wallpaper) previewed with a contrast check before Apply,
// and "my settings on top of the theme": each Appearance value a theme sets, theme value or mine.
ColumnLayout {
    id: tab
    spacing: Tokens.space.s12
    readonly property string themeId: Looks.active
    readonly property var theme: Looks.themes[themeId] ?? null
    readonly property string per: (Looks.state.pywalPer ?? {})[themeId] ?? "follow"
    property string pending: per                 // the choice shown; nothing changes until Apply
    onPerChanged: pending = per
    readonly property var pal: themeId === "blur" ? null : ThemeEngine.resolve(Looks.themes, Looks.state).parts.palette ?? {}
    readonly property var fixed: pal?.colors ?? {}
    readonly property var tinted: pal && Looks._beforeJson ? ThemeEngine.mixPalette(fixed, Looks._tintFrom ?? Looks._beforeJson, pal).colors : fixed
    readonly property bool wouldTint: pending === "wal" || (pending === "follow" && (Looks.state.pywal ?? pal?.pywalDefault === true))

    // a theme colour (#rrggbb or CSS-order #rrggbbaa) as a Qt colour
    function q(v, f) { return v ? (v.length === 9 ? "#" + v.slice(7, 9) + v.slice(1, 7) : v) : f }
    // #rrggbb(aa) over an opaque #rrggbb → #rrggbb (for the contrast check)
    function over(fg, bg) {
        if (!fg || !bg) return "#000000"
        const p = h => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)]
        const a = fg.length === 9 ? parseInt(fg.slice(7, 9), 16) / 255 : 1, f = p(fg), b = p(bg.slice(0, 7))
        return "#" + f.map((x, i) => Math.round(x * a + b[i] * (1 - a)).toString(16).padStart(2, "0")).join("")
    }
    function checks(c) {
        const bg = (c.background ?? "#000000").slice(0, 7), panel = tab.over(c.panel ?? c.background, bg)
        const row = (name, fg, on, min) => ({ name: name, v: ThemeEngine.contrast(tab.over(fg, on), on), min: min })
        return [row("Text on background", c.ink, bg, 4.5), row("Text on panel", c.ink, panel, 4.5),
                row("Muted text on panel", c.muted ?? c.ink, panel, 4.5), row("Accent on background", c.accent ?? c.ink, bg, 3)]
    }
    readonly property var shownChecks: pal ? checks(wouldTint ? tinted : fixed) : []

    Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: "Themes bring fixed colours. pywal can tint backgrounds and surfaces from the wallpaper; accents and signature colours stay."
        color: Colors.textSecondary
        font { pixelSize: Tokens.font.small; family: Properties.fontFamily }
    }

    ListCard {
        Layout.fillWidth: true
        SettingRow {
            first: true
            label: "Colours from wallpaper (pywal)"
            desc: "For every theme, unless a theme says otherwise below. Blur always follows the wallpaper"
            ToggleSwitch {
                checked: Looks.state.pywal === true
                onToggled: v => v ? Settings.set("looks", "pywal", true) : Settings.reset("looks", "pywal")
            }
        }
        SettingRow {
            visible: tab.themeId !== "blur"
            wide: true
            label: "For " + (tab.theme?.name ?? "")
            desc: "This theme only"
            Segmented {
                small: true
                options: [{ label: "Follow the switch above", value: "follow" }, { label: "Fixed", value: "fixed" }, { label: "From wallpaper", value: "wal" }]
                value: tab.pending
                onEdited: v => tab.pending = v
            }
        }
    }

    // preview: both palettes and the contrast check; Apply writes the choice
    GridLayout {
        visible: tab.themeId !== "blur"
        Layout.fillWidth: true
        columns: 2
        columnSpacing: Tokens.space.s10
        rowSpacing: Tokens.space.s10
        Repeater {
            model: [{ title: "Fixed", c: tab.fixed, now: !Looks.walMode }, { title: "From wallpaper", c: tab.tinted, now: Looks.walMode }]
            Card {
                required property var modelData
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: pcol.implicitHeight + 24
                ColumnLayout {
                    id: pcol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: Tokens.space.s8
                    RowLayout {
                        Text { Layout.fillWidth: true; text: modelData.title; color: Colors.ink; font { pixelSize: Tokens.font.small; bold: true; family: Properties.fontFamily } }
                        ValueChip { visible: modelData.now; copyable: false; text: "now" }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: Tokens.radius.md
                        color: tab.q(modelData.c.background, Colors.background)
                        Row {
                            anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                            spacing: 12
                            Text { text: "Aa text"; color: tab.q(modelData.c.ink, Colors.ink); font { pixelSize: Tokens.font.small; family: Properties.fontFamily } }
                            Text { text: "accent"; color: tab.q(modelData.c.accent, Colors.accent); font { pixelSize: Tokens.font.small; family: Properties.fontFamily } }
                            Text { text: "muted"; color: tab.q(modelData.c.muted, Colors.textMuted); font { pixelSize: Tokens.font.caption; family: Properties.fontFamily } }
                        }
                    }
                    Row {
                        spacing: 6
                        Repeater {
                            model: ["background", "accent", "ink", "card", "raised"]
                            Rectangle {
                                required property string modelData
                                width: 14; height: 14; radius: 7
                                color: tab.q(pcol.parent.modelData.c[modelData], "transparent")
                                border.width: 1; border.color: Colors.line(0.25)
                            }
                        }
                    }
                }
            }
        }
        Card {
            Layout.columnSpan: 2
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            implicitHeight: ccol.implicitHeight + 24
            ColumnLayout {
                id: ccol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: Tokens.space.s4
                Text { text: "Contrast check (WCAG AA)"; color: Colors.ink; font { pixelSize: Tokens.font.small; bold: true; family: Properties.fontFamily } }
                Repeater {
                    model: tab.shownChecks
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Text { text: modelData.v >= modelData.min ? "󰄬" : "󰀦"; color: modelData.v >= modelData.min ? Colors.success : Colors.warning; font { pixelSize: Tokens.font.caption; family: Properties.fontFamily } }
                        Text { Layout.fillWidth: true; text: modelData.name; color: Colors.textSecondary; font { pixelSize: Tokens.font.caption; family: Properties.fontFamily } }
                        Text { text: modelData.v.toFixed(1); color: Colors.ink; font { pixelSize: Tokens.font.caption; family: Properties.fontFamily; features: Tokens.font.tnum } }
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: "A tinted colour that falls below 4.5 : 1 is not used: the fixed one stays."
                    color: Colors.textFaint
                    font { pixelSize: Tokens.font.micro; family: Properties.fontFamily }
                }
            }
        }
    }
    RowLayout {
        visible: tab.themeId !== "blur"
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        ActionButton { text: "Cancel"; interactive: tab.pending !== tab.per; onClicked: tab.pending = tab.per }
        ActionButton {
            icon: "󰄬"
            text: "Apply \"" + ({ follow: "Follow", fixed: "Fixed", wal: "From wallpaper" })[tab.pending] + "\""
            variant: "primary"
            interactive: tab.pending !== tab.per
            onClicked: {
                const m = Object.assign({}, Looks.state.pywalPer ?? {})
                if (tab.pending === "follow") delete m[tab.themeId]; else m[tab.themeId] = tab.pending
                if (Object.keys(m).length === 0) Settings.reset("looks", "pywalPer"); else Settings.set("looks", "pywalPer", m)
            }
        }
    }

    LooksMine { Layout.fillWidth: true }
}
