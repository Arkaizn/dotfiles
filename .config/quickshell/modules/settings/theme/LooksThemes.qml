import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// Theme page → Themes (engine-theme-page.png): a card per theme; the picked card's panel with
// Apply / Active, Reset to theme defaults, its variants, the switch animation and its wallpapers.
ColumnLayout {
    id: tab
    spacing: Tokens.space.s16
    property string selected: Looks.active
    readonly property var theme: Looks.themes[selected] ?? null
    readonly property var parts: ThemeEngine.resolve(Looks.themes, Object.assign({}, Looks.state, { active: selected })).sources
    readonly property int ownParts: Object.keys(parts).filter(p => parts[p] === selected).length
    readonly property int overrides: Object.keys(Looks.state.overrides ?? {}).length
    readonly property var variants: theme?.parts?.palette?.variants ?? null
    readonly property bool picker: variants !== null && (theme?.parts?.extras?.variantPicker === true || Object.keys(variants).length > 1)
    readonly property string folder: (theme?.parts?.wallpapers?.folder ?? (Quickshell.env("HOME") + "/Pictures/Wallpapers/themes/" + selected)).replace(/^~/, Quickshell.env("HOME"))

    Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: "One setting for the whole look. Pick a theme, then switch single parts on or off under Parts."
        color: Colors.textSecondary
        font { pixelSize: Tokens.font.small; family: Properties.fontFamily }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: Math.max(2, Math.floor((width + columnSpacing) / (168 + columnSpacing)))
        columnSpacing: Tokens.space.s10
        rowSpacing: Tokens.space.s10
        Repeater {
            model: Looks.list.map(t => t.id)
            ThemeCard {
                required property string modelData
                themeId: modelData
                Layout.fillWidth: true
                selected: tab.selected === modelData
                onClicked: tab.selected = modelData
            }
        }
        // where a new theme comes from
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 134
            radius: Tokens.radius.card
            color: "transparent"
            border.width: 1
            border.color: Colors.line(0.12)
            Text {
                anchors.centerIn: parent
                width: parent.width - 20
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "+\nA new theme = one file in themes/ + its assets"
                color: Colors.textFaint
                font { pixelSize: Tokens.font.caption; family: Properties.fontFamily }
            }
        }
    }

    // the picked theme
    ListCard {
        Layout.fillWidth: true
        Item {
            Layout.fillWidth: true
            implicitHeight: headCol.implicitHeight + 28
            ColumnLayout {
            id: headCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: Tokens.space.s10
            RowLayout {
                id: head
                Layout.fillWidth: true
                spacing: Tokens.space.s16
                ThemeCard { themeId: tab.selected; big: true; interactive: false; Layout.alignment: Qt.AlignTop }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0          // the space left of the mock, no more (texts wrap, chips flow)
                    Layout.alignment: Qt.AlignTop
                    spacing: Tokens.space.s6
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: tab.theme?.name ?? tab.selected
                        color: Colors.ink
                        font { pixelSize: Tokens.font.subtitle; bold: true; family: Tokens.font.displayFamily }
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: tab.selected === "blur" ? "Frosted panels in the wallpaper's colours. The default, and what every other theme falls back to for a part it doesn't define." : (tab.theme?.description ?? "")
                        color: Colors.textSecondary
                        font { pixelSize: Tokens.font.small; family: Properties.fontFamily }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s6
                        ValueChip { copyable: false; text: tab.selected === "blur" ? "13 of 13 parts" : tab.ownParts + " of 13 parts" }
                        ValueChip { copyable: false; text: "colours: " + (tab.selected === "blur" ? "pywal" : Looks.walModeFor(tab.selected) ? "from wallpaper" : "fixed") }
                        ValueChip { copyable: false; text: tab.overrides === 0 ? "no overrides" : tab.overrides + (tab.overrides === 1 ? " override" : " overrides") }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.space.s4
                spacing: Tokens.space.s6
                ActionButton {
                    icon: Looks.active === tab.selected ? "󰄬" : "󰏘"
                    text: Looks.active === tab.selected ? "Active" : "Apply"
                    variant: "primary"
                    interactive: Looks.active !== tab.selected
                    onClicked: Looks.setTheme(tab.selected)
                }
                ActionButton {
                    icon: "󰑓"
                    text: "Reset to theme defaults"
                    tooltip: "Mix, parts switched off and overrides back to the theme's own"
                    interactive: Looks.hasCustom
                    onClicked: Looks.resetCustom()
                }
            }
            }
        }
        SettingRow {
            visible: tab.picker
            wide: true
            label: "Variant"
            desc: "Kept for this theme: switching to another theme and back brings it back"
            Flow {
                Layout.fillWidth: true
                spacing: Tokens.space.s6
                Repeater {
                    model: tab.picker ? Object.keys(tab.variants) : []
                    FilterChip {
                        required property string modelData
                        text: tab.theme?.parts?.palette?.variantNames?.[modelData] ?? modelData
                        checked: Looks.variantOf(tab.selected) === modelData
                        onClicked: Looks.setVariant(tab.selected, modelData)
                    }
                }
            }
        }
        SettingRow {
            label: "Theme-switch animation"
            desc: "Plays once on all monitors when the theme changes. Off with Reduce motion"
            ActionButton {
                icon: "󰐊"; text: "Preview"
                interactive: Looks.transitionOn && !Properties.reduceMotion && Looks.transitionRun === null
                tooltip: "Plays " + (tab.theme?.name ?? "") + "'s animation; nothing changes"
                onClicked: Looks.previewTransition(tab.selected)
            }
            ToggleSwitch {
                checked: Looks.transitionOn
                onToggled: v => v ? Settings.reset("looks", "transition") : Settings.set("looks", "transition", false)
            }
        }
        SettingRow {
            visible: tab.selected !== "blur"
            label: "Wallpapers of this theme"
            desc: tab.folder.replace(Quickshell.env("HOME"), "~") + " · shown when the theme is applied; a picture you pick yourself stays yours"
            ActionButton {
                icon: "󰉋"; text: "Open wallpaper folder"
                onClicked: Jobs.run(["xdg-open", tab.folder])
            }
        }
    }
}
