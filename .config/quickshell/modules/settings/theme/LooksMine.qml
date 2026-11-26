import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// "My settings on top of the theme" (engine-colours.png): every Appearance value the active theme
// sets, with the theme's value and mine. My own value (settings.json → properties) wins; "Use theme
// value" removes mine, "My override" keeps today's value as mine. Hidden when the theme sets none.
ColumnLayout {
    id: root
    spacing: Tokens.space.s8
    readonly property var themeVals: Looks.propertyLayer ?? {}
    readonly property var mine: Settings.properties ?? {}
    readonly property var labels: ({
        panelColor: "Panel colour", fontFamily: "Font", pixelSize: "Font size", fontBold: "Bold text",
        radius: "Buttons & fields corners", panelRadius: "Big panels corners", barRadius: "Bar corners",
        popupRadius: "Notification corners", buttonradius: "Bar stat modules corners", flareRadius: "Panel joins",
        barInset: "Bar inset", panelBorderWidth: "Border width", bDuration: "Button animation",
        onPressedButtonScale: "Press size", onEnteredButtonScale: "Hover size"
    })
    readonly property var keys: Object.keys(themeVals).filter(k => labels[k] !== undefined)
    readonly property int mineCount: keys.filter(k => mine[k] !== undefined).length
    visible: keys.length > 0

    function show(v) {
        if (v === undefined || v === null) return "—"
        if (typeof v === "object" && v.wal !== undefined) return "wallpaper " + v.wal + (v.alpha !== undefined ? " at " + Math.round(v.alpha * 100) + " %" : "")
        if (typeof v === "boolean") return v ? "on" : "off"
        if (typeof v === "number") return Number.isInteger(v) ? String(v) : v.toFixed(2)
        return String(v)
    }

    Text {
        text: "My settings on top of the theme"
        color: Colors.textSecondary
        font { pixelSize: Tokens.font.small; bold: true; family: Properties.fontFamily }
    }
    ListCard {
        Layout.fillWidth: true
        SettingRow {
            first: true
            label: "Your own Appearance settings still win where you set them"
            desc: "Each row shows which value is in use"
            ActionButton {
                icon: "󰑓"; text: "Use theme values for all"
                interactive: root.mineCount > 0
                onClicked: { for (const k of root.keys) if (root.mine[k] !== undefined) Settings.reset("properties", k) }
            }
        }
        Repeater {
            model: root.keys
            SettingRow {
                id: mrow
                required property string modelData
                readonly property bool own: root.mine[modelData] !== undefined
                label: root.labels[modelData]
                desc: "theme: " + root.show(root.themeVals[modelData]) + (own ? " · mine: " + root.show(root.mine[modelData]) : "")
                changed: own
                Segmented {
                    small: true
                    options: [{ label: "Use theme value", value: "theme" }, { label: "My override", value: "mine" }]
                    value: mrow.own ? "mine" : "theme"
                    onEdited: v => v === "theme" ? Settings.reset("properties", modelData)
                                                 : Settings.set("properties", modelData, Properties[modelData] !== undefined && typeof Properties[modelData] !== "object" ? Properties[modelData] : root.themeVals[modelData])
                }
            }
        }
    }
}
