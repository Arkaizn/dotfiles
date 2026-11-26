import QtQuick
import qs.services

// A card on a panel: the surface every group of controls sits on (control
// center sections, dashboard tiles, settings groups). Children are placed
// freely; size it from them, e.g.
//   Card { implicitHeight: col.implicitHeight + 24; ColumnLayout { id: col; … } }
// For a column of rows use ListCard; with a title above it, Section.
// `raised`: the darker dashboard / keybinds card (Colors.surfaceCardRaised).
// `cut`: a card inside a shell panel takes the theme's cut corners (TH-D12,
// CutCard); app windows leave it off.
Rectangle {
    id: card
    property bool raised: false
    property bool cut: false
    radius: Tokens.radius.card
    color: cutBg.on ? "transparent" : raised ? Colors.surfaceCardRaised : Colors.card
    border.width: cutBg.on ? 0 : Properties.panelBorderWidth
    border.color: Properties.cardBorder

    CutCard {
        id: cutBg
        wanted: card.cut
        fill: card.raised ? Colors.surfaceCardRaised : Colors.card
        stroke: Properties.cardBorder
        strokeWidth: Properties.panelBorderWidth
    }
}
