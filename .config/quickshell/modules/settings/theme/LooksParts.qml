import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// Theme page → Parts (engine-parts.png): the 13 parts, each on or off (off = Blur's), and with
// Mix mode a theme per part. Writes looks.off / mixOn / mix; the engine resolves each part on its own.
ColumnLayout {
    id: tab
    spacing: Tokens.space.s12
    readonly property var st: Looks.state
    readonly property var off: Array.isArray(st.off) ? st.off : Object.keys(st.off ?? {}).filter(k => st.off[k])
    readonly property bool mixOn: st.mixOn === true
    readonly property var mix: st.mix ?? {}
    readonly property var activeTheme: Looks.themes[Looks.active] ?? null
    readonly property int mixed: mixOn ? Object.keys(mix).filter(p => mix[p] && mix[p] !== Looks.active && Looks.themes[mix[p]]).length : 0
    readonly property var info: [
        { id: "palette", icon: "󰏘", name: "Palette", desc: "Background, surfaces, accents, text, status colours" },
        { id: "typography", icon: "󰛖", name: "Typography", desc: "Fonts, sizes, weights" },
        { id: "shape", icon: "󰆾", name: "Shape", desc: "Corners, bar shape, borders, button edges" },
        { id: "effects", icon: "󰖨", name: "Effects", desc: "Blur, shadows, transparency, glow" },
        { id: "motion", icon: "󰑮", name: "Motion", desc: "Durations, easing, workspace switch" },
        { id: "surfaceOpen", icon: "󰘕", name: "Surface open", desc: "How panels, popups and dialogs appear" },
        { id: "popups", icon: "󰂚", name: "Popups", desc: "Notifications and popup windows" },
        { id: "dialogs", icon: "󰒃", name: "Dialogs", desc: "Polkit, password prompts, confirms, modals" },
        { id: "lockscreen", icon: "󰌾", name: "Lockscreen", desc: "Lockscreen and login screen" },
        { id: "decorations", icon: "󰓎", name: "Decorations", desc: "Ornaments on the bar and panels" },
        { id: "transition", icon: "󰔟", name: "Transition", desc: "The theme-switch animation" },
        { id: "wallpapers", icon: "󰸉", name: "Wallpapers", desc: "The theme's own pictures" },
        { id: "extras", icon: "󰐱", name: "Extras", desc: "Small theme-specific features" }
    ]
    function defines(themeId, part) { const p = Looks.themes[themeId]?.parts?.[part]; return p !== undefined && p !== null && Object.keys(p).length > 0 }
    function setOff(part, isOff) {
        const o = off.filter(p => p !== part)
        if (isOff) o.push(part)
        if (o.length === 0) Settings.reset("looks", "off"); else Settings.set("looks", "off", o)
    }
    function setMix(part, themeId) {
        if (themeId === "blur") { setOff(part, true); return }      // Blur's part = the part switched off
        if (off.includes(part)) setOff(part, false)
        const m = Object.assign({}, mix)
        if (!themeId || themeId === Looks.active) delete m[part]; else m[part] = themeId
        if (Object.keys(m).length === 0) Settings.reset("looks", "mix"); else Settings.set("looks", "mix", m)
    }

    Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.StyledText
        text: "Active theme: <b>" + (tab.activeTheme?.name ?? "Blur") + "</b>. A part that is off, or that a theme doesn't define, comes from Blur."
        color: Colors.textSecondary
        font { pixelSize: Tokens.font.small; family: Properties.fontFamily }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.space.s8
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "Mix mode: take single parts from other themes"
            color: Colors.ink
            font { pixelSize: Tokens.font.small; family: Properties.fontFamily }
        }
        ToggleSwitch {
            checked: tab.mixOn
            onToggled: v => v ? Settings.set("looks", "mixOn", true) : Settings.reset("looks", "mixOn")
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.space.s8
        Item { Layout.fillWidth: true }
        ValueChip { copyable: false; accent: tab.mixed + tab.off.length > 0; text: tab.mixed + " mixed · " + tab.off.length + " off" }
        ActionButton {
            icon: "󰑓"; text: "Reset to theme defaults"
            interactive: Looks.hasCustom
            onClicked: Looks.resetCustom()
        }
    }

    ListCard {
        Layout.fillWidth: true
        Repeater {
            model: tab.info
            SettingRow {
                id: prow
                required property var modelData
                required property int index
                readonly property bool isOff: tab.off.includes(modelData.id)
                readonly property string src: Looks.sources[modelData.id] ?? "blur"
                readonly property bool isMixed: tab.mixOn && (tab.mix[modelData.id] ?? Looks.active) !== Looks.active && !isOff
                first: index === 0
                label: (modelData.icon + "  " + modelData.name) + (isMixed ? "  · mixed in" : "")
                desc: modelData.desc
                changed: isOff || isMixed
                Text {
                    text: prow.isOff ? "off → Blur's"
                        : Looks.active === "blur" ? "Blur"
                        : prow.isMixed ? ""
                        : tab.defines(Looks.active, modelData.id) ? "defined by the theme" : "not in this theme → Blur's"
                    color: Colors.textMuted
                    font { pixelSize: Tokens.font.caption; family: Properties.fontFamily }
                }
                Dropdown {
                    visible: tab.mixOn
                    Layout.preferredWidth: 190
                    options: Looks.list.map(t => ({ label: t.name, value: t.id, hint: t.id === Looks.active ? "active" : tab.defines(t.id, modelData.id) ? "" : "not defined" }))
                    value: prow.isOff ? "blur" : (tab.mix[modelData.id] ?? Looks.active)
                    onEdited: v => tab.setMix(modelData.id, v)
                }
                ToggleSwitch {
                    checked: !prow.isOff
                    onToggled: v => tab.setOff(modelData.id, !v)
                }
            }
        }
    }

    ListCard {
        Layout.fillWidth: true
        SettingRow {
            first: true
            label: "Result"
            desc: {
                if (Looks.active === "blur" && !tab.mixOn) return "Blur everywhere: today's look"
                const name = id => Looks.themes[id]?.name ?? id
                const out = []
                if (Looks.active !== "blur") out.push(name(Looks.active) + " for every part it defines")
                for (const p of Object.keys(tab.mix)) if (tab.mixOn && tab.mix[p] !== Looks.active && Looks.themes[tab.mix[p]]) out.push(name(tab.mix[p]) + "'s " + (tab.info.find(i => i.id === p)?.name ?? p).toLowerCase())
                if (tab.off.length) out.push(tab.off.map(p => (tab.info.find(i => i.id === p)?.name ?? p).toLowerCase()).join(", ") + " from Blur")
                return out.join("; ")
            }
        }
        SettingRow {
            label: "Only one part?"
            desc: "Stay on Blur, switch Mix mode on and take e.g. only Popups from a theme: the rest of the shell stays as it is today."
        }
    }
}
