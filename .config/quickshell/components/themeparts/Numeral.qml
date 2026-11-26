import QtQuick
import qs.services

// popups.numeral = true (Bleach, bleach/v1 → Special: "the numerals on notifications count the popups
// currently showing (01, 02, …); a critical one shows ! in orange"): a big display-font number in a column
// at the card's left; the host moves its content right by that column (ThemeParts.LOOKS pad).
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool critical: host?.critical === true
    readonly property int number: (host?.index ?? 0) + 1

    Text {
        x: Tokens.space.s12 + 2; y: Tokens.space.s12 - 2
        width: 34
        text: root.critical ? "!" : (root.number < 10 ? "0" : "") + root.number
        color: root.critical ? Colors.accent : Colors.ink
        lineHeight: 0.9
        font { family: Tokens.font.displayFamily; pixelSize: Tokens.font.display + 2; bold: true; capitalization: Tokens.font.displayCaps; italic: Tokens.font.displayItalic }
    }
}
