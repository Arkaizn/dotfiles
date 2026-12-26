import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// Settings → Shell → Theme (theme system Phase 3; design/engine/v1: engine-theme-page / -parts / -colours):
// one page, four tabs. Themes, Parts and Colours drive the theme engine (services/Looks.qml, settings
// group `looks`); "Wallpaper colours (pywal)" is the pywal page as it was (ThemePage.qml).
ColumnLayout {
    id: page
    spacing: Tokens.space.s16
    property string tab: "themes"
    property Item headerHost: null       // the settings window's header: the tab bar stays there while the page scrolls

    Segmented {
        parent: page.headerHost ?? page
        variant: "tabs"
        Layout.alignment: Qt.AlignRight
        options: [{ label: "Themes", value: "themes" }, { label: "Parts", value: "parts" },
                  { label: "Colours", value: "colours" }, { label: "Wallpaper colours (pywal)", value: "pywal" }]
        value: page.tab
        onEdited: v => page.tab = v
    }
    Loader {
        Layout.fillWidth: true
        source: ({ themes: "LooksThemes.qml", parts: "LooksParts.qml", colours: "LooksColours.qml", pywal: "ThemePage.qml" })[page.tab]
        // the tab takes the page's width (its texts wrap, its rows end at the page's edge)
        onLoaded: item.width = Qt.binding(() => width)
    }
}
