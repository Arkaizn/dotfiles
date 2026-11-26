# Theme part looks

One QML file per built-in look a theme can pick for a part's field (theme engine,
`services/lib/ThemeParts.js` → `IMPL` registers `"<part>.<field>=<value>": "<File>.qml"`).
Loaded by `components/PartSlots.qml` inside the surface that hosts the field; each file's
root item needs `property var host` (the surface: an item or its window) and `property var value`. Drawn in Phase 5 of the
theme system (brain/projects/THEMES.md); empty until then.
