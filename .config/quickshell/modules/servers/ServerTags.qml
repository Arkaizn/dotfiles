import QtQuick
import qs.components
import qs.services

// A server's tags as a row of rectangles under the card's tiles. Only as many as fit in
// one line: the rest becomes "+N" (its tooltip names them). The row grows in when the
// server gets its first tag and shrinks away with the last one. `gap`: the room above it.
//
//   ServerTags { Layout.fillWidth: true; tags: server.tags; tone: ServerStore.toneColor("purple") }
Item {
    id: root

    property var tags: []
    property color tone: Colors.accent
    property int gap: Tokens.space.s10

    readonly property bool on: tags.length > 0
    readonly property int spacing: Tokens.space.s4

    // how many fit: the same font and padding as ServerBadge
    FontMetrics {
        id: fm
        font.pixelSize: Tokens.font.caption
        font.bold: true
        font.family: Properties.fontFamily
    }
    function badgeWidth(text) { return Math.ceil(fm.advanceWidth(text)) + 2 * Tokens.space.s8 + Tokens.space.s1 }
    readonly property int fit: {
        const n = tags.length
        let used = 0, k = 0
        for (; k < n; k++) {
            const w = badgeWidth("#" + tags[k]) + (k > 0 ? spacing : 0)
            const rest = n - k - 1
            const more = rest > 0 ? spacing + badgeWidth("+" + rest) : 0
            if (used + w + more > width) break
            used += w
        }
        return k
    }
    readonly property var shownTags: tags.slice(0, fit)
    readonly property var restTags: tags.slice(fit)

    implicitHeight: on ? gap + row.implicitHeight : 0
    visible: implicitHeight > 0.5
    opacity: on ? 1 : 0
    clip: implicitHeight < gap + row.implicitHeight - 0.5
    Behavior on implicitHeight { NumberAnimation { duration: Anim.medium; easing.type: Anim.standard } }
    Behavior on opacity { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }

    Row {
        id: row
        y: root.gap
        spacing: root.spacing
        Repeater {
            model: root.shownTags
            ServerBadge {
                required property string modelData
                text: "#" + modelData
                tone: root.tone
            }
        }
        ServerBadge {
            text: root.restTags.length > 0 ? "+" + root.restTags.length : ""
            tone: root.tone
            tip: root.restTags.map(t => "#" + t).join("  ")
        }
    }
}
