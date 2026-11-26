import QtQuick
import QtQuick.Controls
import qs.services

// A small right-click menu: a title, then entries.
//   PopupMenu { id: m; parent: someItem }
//   m.show(item, x, y, "Inbox", [{ icon, label, run, danger, sep }])   (x, y in item's coordinates)
//   backdrop: someItem   what's behind shows through blurred (the file manager's window)
// iconColor: the icon in that colour (a colour choice's preview).
// An entry with sep: true is a line. run() is called after the menu closed,
// so it may change what the menu was opened on.
// Keyboard: ↑/↓ move the highlight, Enter / Space runs it, Esc closes.
// Clicking the button that opened it again closes it.
// As wide as its longest entry (at least 210, at most 460 or the parent's
// width); a longer label (a file name, an app) elides.
Popup {
    id: root
    // the app window's zoom (Ctrl +/−): popups are drawn above it, not inside
    scale: AppZoom.at(parent)
    transformOrigin: Popup.TopLeft

    property string title: ""
    property var entries: []
    property var chosen: null
    property int current: -1          // highlighted by the keyboard
    focus: true
    function step(d) {
        let i = current
        for (let n = 0; n < entries.length; n++) {
            i = (i + d + entries.length) % entries.length
            if (!entries[i].sep) { current = i; return }
        }
    }
    function runCurrent() {
        if (current < 0 || !entries[current] || entries[current].sep) return
        chosen = entries[current].run
        close()
    }

    // the same button again closes it (toggle): its press outside already closed the
    // menu a moment ago, so the click that follows must not open it again
    property Item _owner: null
    property real _closedAt: 0
    function show(item, px, py, t, list) {
        if (item === _owner && (visible || Date.now() - _closedAt < 350)) { _owner = null; close(); return }
        _owner = item
        title = t ?? ""
        entries = list
        current = -1
        const p = item.mapToItem(parent, px, py)
        // inside the parent: flipped up / left when it would run out
        x = Math.max(4, Math.min(p.x, parent.width - width - 4))
        y = p.y + implicitHeight > parent.height - 4 ? Math.max(4, p.y - implicitHeight) : p.y
        open()
    }
    // one tick later: Qt hands the focus back to where it was before the menu (after onClosed);
    // a dialog the entry opens must get it after that, not lose it to it
    onClosed: afterClose()
    function afterClose() {
        _closedAt = Date.now()
        if (chosen) { const f = chosen; chosen = null; Qt.callLater(f) }
    }

    padding: 5
    FontMetrics { id: metrics; font.pixelSize: Tokens.font.small; font.family: Properties.fontFamily }
    // icon column + gaps around the label (see the entry's Row)
    readonly property real _chrome: 2 * padding + 9 + 16 + Tokens.space.s10 + 12
    readonly property real _widest: {
        let w = 0
        for (const e of entries) if (!e.sep && e.label) w = Math.max(w, metrics.advanceWidth(e.label))
        return w
    }
    readonly property real _room: parent ? parent.width / Math.max(scale, 0.01) - 8 : 460
    width: Math.max(210, Math.min(Math.ceil(_widest + _chrome), 460, _room))
    closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Anim.fast; easing.type: Anim.standard }
        NumberAnimation { property: "scale"; from: 0.96 * AppZoom.at(root.parent); to: AppZoom.at(root.parent); duration: Anim.fast; easing.type: Anim.standard }
    }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Anim.instant } }
    // an item of the window to show blurred behind the menu (see PopoverBackground)
    property Item backdrop: null
    background: PopoverBackground { backdrop: root.backdrop }
    contentItem: Column {
        spacing: Tokens.space.s1
        focus: true
        Keys.onUpPressed: root.step(-1)
        Keys.onDownPressed: root.step(1)
        Keys.onReturnPressed: root.runCurrent()
        Keys.onEnterPressed: root.runCurrent()
        Keys.onSpacePressed: root.runCurrent()
        Text {
            visible: root.title !== ""
            width: parent.width
            leftPadding: 9
            topPadding: 3
            bottomPadding: 5
            text: root.title
            color: Colors.textMuted
            font.pixelSize: Tokens.font.micro
            font.bold: true
            font.letterSpacing: 0.6
            font.family: Properties.fontFamily
            elide: Text.ElideRight
        }
        Repeater {
            model: root.entries
            Item {
                id: entry
                required property var modelData
                required property int index
                readonly property bool lit: mouse.containsMouse || root.current === index
                Accessible.role: entry.modelData.sep ? Accessible.Separator : Accessible.MenuItem
                Accessible.name: entry.modelData.label ?? ""
                width: parent.width
                height: modelData.sep ? 9 : 30
                Rectangle {
                    visible: entry.modelData.sep === true
                    anchors.centerIn: parent
                    width: parent.width - 12
                    height: 1
                    color: Colors.fade(0.08)
                }
                Rectangle {
                    visible: !entry.modelData.sep
                    anchors.fill: parent
                    radius: Tokens.radius.md
                    // a theme's hovered row: solid in its button colours (Bleach, Cyberpunk, Spider), or ORV v10's
                    // tint with a 2 px bar on the left; Blur and the rest: today's soft fill
                    readonly property bool solidRow: Colors.hasRole("buttonHover") && Colors.hasRole("onButton") && !entry.modelData.danger
                    readonly property bool barRow: (Properties.themeShape ?? {}).buttonEdge === "ticks" && !entry.modelData.danger
                    color: entry.lit ? (entry.modelData.danger ? Colors.alpha(Colors.danger, 0.14) : solidRow ? Colors.buttonHover : barRow ? Colors.alpha(Colors.frame, 0.12) : Colors.fillHover) : "transparent"
                    Rectangle { visible: entry.lit && parent.barRow; width: 2; height: parent.height; color: Colors.frame }
                    Behavior on color { ColorAnimation { duration: Anim.instant } }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 9
                        spacing: Tokens.space.s10
                        Text {
                            width: 16
                            horizontalAlignment: Text.AlignHCenter
                            text: entry.modelData.icon ?? ""
                            color: entry.modelData.danger ? Colors.danger : entry.lit && parent.parent.solidRow ? Colors.buttonText : entry.modelData.iconColor ?? Icons.tint(text, entry.lit ? Colors.accent : Colors.fade(0.55))
                            font.pixelSize: Tokens.font.body
                            font.family: Properties.fontFamily
                        }
                        Text {
                            width: entry.width - 9 - 16 - Tokens.space.s10 - 9
                            elide: Text.ElideMiddle
                            text: entry.modelData.label ?? ""
                            color: entry.modelData.danger ? Colors.danger : entry.lit && parent.parent.solidRow ? Colors.buttonText : Colors.fade(0.88)
                            font.pixelSize: Tokens.font.small
                            font.family: Properties.fontFamily
                        }
                    }
                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.current = -1
                        onClicked: { root.chosen = entry.modelData.run; root.close() }
                    }
                }
            }
        }
    }
}
