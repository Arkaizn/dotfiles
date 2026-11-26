import QtQuick
import qs.services
import qs.services.lib

// Where a surface lets the active theme draw part of its look (theme engine, S7;
// services/lib/ThemeParts.js has the table and which surface hosts which fields).
//
//   PartSlots { anchors.fill: parent; part: "popups"; fields: ["frame", "numeral"]; host: card }
//
// Each registered look is loaded from components/themeparts/<file> and gets `host`
// (the surface item) and `value` (the theme's value for that field); with Blur, an
// unregistered value or a part that is off, nothing is created. A look that fails to
// load is logged once per load and shows nothing.
Item {
    id: root

    property string part
    property var fields: []
    property var host: parent           // the surface: an item or its window
    property var except: []             // values this surface doesn't take (the confirm Modal: "paper")

    readonly property var entries: ThemeParts.entries(Looks.parts[part], part, fields).filter(e => !root.except.includes(e.value))

    Repeater {
        model: root.entries
        Loader {
            required property var modelData
            anchors.fill: parent
            source: Qt.resolvedUrl("themeparts/" + modelData.file)
            onStatusChanged: if (status === Loader.Error) console.warn("theme part " + modelData.key + ": themeparts/" + modelData.file + " failed to load")
            onLoaded: { item.host = root.host; item.value = modelData.value }
        }
    }
}
