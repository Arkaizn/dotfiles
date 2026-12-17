import QtQuick
import qs.services

// A caption cell of ServerRow: secondary colour, tabular numbers, cut at the end.
//   ServerRowLabel { text: "Debian 12" }
Text {
    color: Colors.textSecondary
    font.pixelSize: Tokens.font.caption
    font.family: Properties.fontFamily
    font.features: Tokens.font.tnum
    elide: Text.ElideRight
    textFormat: Text.PlainText   // shows server / scan strings (osName, state, task title)
    verticalAlignment: Text.AlignVCenter
    Behavior on color { ColorAnimation { duration: Anim.fast } }
}
