import QtQuick
import qs.services

// A count of ServerRow: bold when something waits, "0" quiet, "–" when nothing is known.
// `one` / `many`: the word it carries in the narrow row (empty: the number alone).
//   ServerRowNum { row: root; n: root.info.packages ?? 0; one: "package"; many: "packages" }
Text {
    required property ServerRow row
    property int n: 0
    property color tone: Colors.ink
    property string one: ""
    property string many: ""
    readonly property bool on: n > 0 && !row.dead
    text: (row.dead ? "–" : String(n)) + (one === "" ? "" : " " + (n === 1 ? one : many))
    color: on ? tone : Colors.textDisabled
    opacity: row.faded ? 0.6 : 1
    font.pixelSize: one === "" ? Tokens.font.body : Tokens.font.caption
    font.bold: on
    font.family: Properties.fontFamily
    font.features: Tokens.font.tnum
    verticalAlignment: Text.AlignVCenter
    Behavior on color { ColorAnimation { duration: Anim.fast } }
}
