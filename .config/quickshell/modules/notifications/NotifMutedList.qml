import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// ── Muted apps, under the center's header ──
// A slim "N muted" line (only while something is muted) that folds out the list.
// Every muting rule (Notifs.mutedRules: silent and hide, wildcards as written),
// each with an unmute button. The way back for apps the center has no group for
// ("hide" apps, cleared ones) and for wildcard rules. Open = Notifs.mutedOpen
// (closes with the control center). Rows live in their own ListModel, synced
// by app name, so a row that goes plays its exit instead of rebuilding the list.
Item {
    id: root

    readonly property int count: Notifs.mutedRules.length
    readonly property bool open: Notifs.mutedOpen && count > 0
    property int shownCount: 0          // keeps the line's text while it folds away
    onCountChanged: if (count > 0) shownCount = count

    Layout.fillWidth: true
    Layout.preferredHeight: count > 0 ? toggle.height + (open ? rows.implicitHeight + Tokens.space.s4 : 0) : 0
    Layout.topMargin: count > 0 ? -Tokens.space.s4 : -Tokens.space.s8   // no gap of its own while folded away
    opacity: count > 0 ? 1 : 0
    visible: Layout.preferredHeight > 0 || opacity > 0
    clip: true
    Behavior on Layout.preferredHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on Layout.topMargin { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on opacity { NumberAnimation { duration: Anim.normal } }

    // "󰂛 3 muted ⌄": opens / closes the list
    NotifActionButton {
        id: toggle
        y: 0
        height: Tokens.size.controlSmall
        label: "󰂛  " + root.shownCount + " muted  " + (root.open ? "" : "")
        fontSize: Tokens.font.caption
        tabular: true
        active: root.open
        enabled: root.count > 0
        tooltip: root.open ? "Hide the muted apps" : "Muted apps: see and unmute them"
        onClicked: Notifs.mutedOpen = !Notifs.mutedOpen
    }

    ListModel { id: rowModel }      // { key, app, action, closing }

    function key(app) { return String(app).trim().toLowerCase() }
    function sync() {
        const want = Notifs.mutedRules
        const keys = want.map(r => key(r.app))
        // gone → exit motion, then out of the model
        for (let i = 0; i < rowModel.count; i++) {
            const r = rowModel.get(i)
            if (!keys.includes(r.key) && !r.closing) {
                rowModel.setProperty(i, "closing", true)
                const k = r.key
                Jobs.later(Anim.normal, () => {
                    for (let j = 0; j < rowModel.count; j++)
                        if (rowModel.get(j).key === k && rowModel.get(j).closing) { rowModel.remove(j); return }
                })
            }
        }
        // new or changed → in rule order
        want.forEach((r, n) => {
            const k = key(r.app)
            let at = -1
            for (let j = 0; j < rowModel.count; j++) if (rowModel.get(j).key === k) { at = j; break }
            if (at < 0) rowModel.insert(Math.min(n, rowModel.count), { key: k, app: r.app, action: r.action, closing: false })
            else rowModel.set(at, { key: k, app: r.app, action: r.action, closing: false })
        })
    }
    Component.onCompleted: { shownCount = count; sync() }
    Connections {
        target: Notifs
        function onMutedRulesChanged() { root.sync() }
    }

    ColumnLayout {
        id: rows
        y: toggle.height + Tokens.space.s4
        width: parent.width
        spacing: 0
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Anim.normal } }

        Repeater {
            model: rowModel

            Item {
                id: row
                required property string app
                required property string action
                required property bool closing
                readonly property string glyph: Notifs.glyphFor(app)

                Layout.fillWidth: true
                Layout.preferredHeight: closing ? 0 : Tokens.size.row
                opacity: closing ? 0 : 1
                clip: true
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                Behavior on opacity { NumberAnimation { duration: Anim.fast } }

                RowLayout {
                    // lined up with the group cards' contents below
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Tokens.space.s10; rightMargin: Tokens.space.s10 }
                    spacing: Tokens.space.s10

                    // the shell's own glyph for it, else the first letter (like NotifGroup's header)
                    Rectangle {
                        Layout.preferredWidth: Tokens.size.controlSmall
                        Layout.preferredHeight: Tokens.size.controlSmall
                        radius: Tokens.radius.md
                        color: Colors.fade(0.13)
                        Text {
                            anchors.centerIn: parent
                            text: row.glyph || (row.app.includes("*") ? "*" : row.app.charAt(0).toUpperCase())
                            color: row.glyph ? Colors.accent : Colors.fade(0.8)
                            font { bold: !row.glyph; pixelSize: Tokens.font.body; family: Properties.fontFamily }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.space.s1
                        Text {
                            Layout.fillWidth: true
                            text: row.app
                            color: Colors.fade(0.9)
                            elide: Text.ElideRight
                            font { family: Properties.fontFamily; bold: true; pixelSize: Tokens.font.small }
                        }
                        Text {
                            text: (row.action === "hide" ? "never shown" : "no popups") + (row.app.includes("*") ? " · every matching app" : "")
                            color: Colors.fade(0.44)
                            font { family: Properties.fontFamily; pixelSize: Tokens.font.caption }
                        }
                    }

                    NotifActionButton {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        label: "󰂚"
                        fontSize: 12
                        enabled: !row.closing
                        tooltip: row.app.includes("*") ? "Remove the rule " + row.app + ": those apps pop up again"
                                                       : "Unmute " + row.app + ": popups again"
                        onClicked: Notifs.unmuteApp(row.app)
                    }
                }
            }
        }
    }
}
