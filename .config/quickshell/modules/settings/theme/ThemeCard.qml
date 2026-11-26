import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib

// One theme on the Theme page (engine-theme-page.png): a small still mock of its bar and a
// popup in its own colours, the name, one line, three swatches. Static: no live shell copy.
//   ThemeCard { themeId: "orv"; selected: …; onClicked: … }
Pressable {
    id: root
    required property string themeId
    property bool selected: false
    property bool big: false                      // the active theme's panel: a larger mock, no text
    readonly property bool isActive: Looks.active === themeId
    readonly property var theme: Looks.themes[themeId] ?? null
    // its palette as it would resolve (its kept variant included); Blur: today's pywal colours
    readonly property var pal: themeId === "blur" ? null
        : ThemeEngine.resolve(Looks.themes, { active: themeId, variants: Looks.state.variants ?? {} }).parts.palette?.colors ?? {}
    function c(role, fallback) { const v = pal ? pal[role] : undefined; return v ? Qt.color(v.length === 9 ? "#" + v.slice(7, 9) + v.slice(1, 7) : v) : fallback }
    readonly property color bg: c("background", Colors.background)
    readonly property color panel: c("panel", Colors.alpha(Colors.background, 0.86))
    readonly property color ink: c("ink", Colors.ink)
    readonly property color accent: c("accent", Colors.accent)
    readonly property color third: c("frame", c("info", c("accent2", Colors.color4)))
    readonly property string line: {
        const d = theme?.description ?? ""
        const cut = d.split(/[.;:]/)[0]
        return themeId === "blur" ? "pywal · default" : cut.length > 34 ? cut.slice(0, 33) + "…" : cut
    }

    implicitWidth: big ? 200 : 168
    implicitHeight: big ? 100 : 134
    accessibleName: (theme?.name ?? themeId) + (isActive ? ", active" : "")
    focusRadius: Tokens.radius.card

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.card
        color: root.big ? "transparent" : root.hovered ? Colors.fillHover : Colors.card
        border.width: root.big ? 0 : root.selected ? Tokens.border.selected : Properties.panelBorderWidth
        border.color: root.selected ? Colors.accent : Properties.cardBorder
        Behavior on color { ColorAnimation { duration: Anim.fast } }

        // the mock: wallpaper colour, the bar on top, a popup on the right
        Rectangle {
            id: mock
            x: root.big ? 0 : 6; y: root.big ? 0 : 6
            width: parent.width - (root.big ? 0 : 12)
            height: root.big ? parent.height : 58
            radius: Tokens.radius.md
            clip: true
            color: root.bg
            border.width: 1
            border.color: Colors.alpha(root.ink, 0.12)
            Rectangle {
                x: 4; y: 4; width: parent.width - 8; height: root.big ? 14 : 10
                radius: 2
                color: root.panel
                Row {
                    x: 4; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Repeater { model: 3; Rectangle { width: root.big ? 8 : 6; height: width; radius: 1; color: Colors.alpha(root.ink, 0.4) } }
                }
                Rectangle { anchors.centerIn: parent; width: parent.width * 0.18; height: root.big ? 5 : 4; radius: 2; color: root.accent }
                Rectangle { anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width * 0.12; height: root.big ? 5 : 4; radius: 1; color: Colors.alpha(root.ink, 0.35) }
            }
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                width: parent.width * 0.42; height: parent.height * 0.42
                radius: 2
                color: root.panel
                border.width: 1
                border.color: Colors.alpha(root.accent, 0.5)
                Column {
                    anchors.centerIn: parent; spacing: 3
                    Rectangle { width: mock.width * 0.28; height: 2; color: root.ink }
                    Rectangle { width: mock.width * 0.2; height: 2; color: Colors.alpha(root.ink, 0.5) }
                }
            }
            Text {
                visible: root.isActive && !root.big
                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 2
                text: "󰄬"
                color: Colors.accentText
                font.pixelSize: Tokens.font.caption
                font.family: Properties.fontFamily
                Rectangle { z: -1; anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: Colors.accent }
            }
        }

        ColumnLayout {
            visible: !root.big
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.space.s8 }
            spacing: Tokens.space.s2
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s6
                Text {
                    Layout.fillWidth: true
                    text: root.theme?.name ?? root.themeId
                    elide: Text.ElideRight
                    color: Colors.ink
                    font { pixelSize: Tokens.font.small; bold: true; family: Properties.fontFamily }
                }
                Repeater {
                    model: [root.bg, root.accent, root.third]
                    Rectangle {
                        required property color modelData
                        width: 10; height: 10; radius: 5
                        color: modelData
                        border.width: 1
                        border.color: Colors.line(0.25)
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                text: root.line
                elide: Text.ElideRight
                color: Colors.textMuted
                font { pixelSize: Tokens.font.micro; family: Properties.fontFamily }
            }
        }
    }
}
