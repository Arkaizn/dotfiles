# Themes

One folder per theme: `themes/<id>/theme.json` plus any assets it needs. The shell finds
every folder here by itself; adding a theme means adding a folder, nothing else.

- `<id>`: lower case, `a-z 0-9 -`, starts with a letter; the folder name is the theme's id.
- `theme.json`: `{ "id", "name", "description", "parts": { … } }`. The parts and the fields
  each may set are listed in `services/lib/ThemeEngine.js` (`PARTS`, `SCHEMA`, `ROLES`).
  Unknown fields are dropped with a warning in the log, a bad file falls back to Blur.
- `blur/` is the empty theme: every part it leaves out means "the shell as it is", and it is
  the fallback for every field another theme leaves out.
- Each part resolves on its own: Blur ← the active theme ← a theme mixed in for that part ←
  your own override (Settings → Theme).
- `effects.blur: false` (Bleach, Spider) means "a flat look": the fill stays nearly opaque
  (`palette.panelAlpha`, 0.94 if unset, even over your own panel colour); the shell still
  blurs under the bar and panels (TH-D9, `brain/projects/THEMES.md`).
- `palette.colors` reach the shell at once (`Colors.themeBase` / `themeRoles`) and the other
  apps through a generated wal file (`services/Looks.qml`); Blur never runs wal.
- `shape.cuts` cut corners on the diagonal (px): `panel` (bar panels), `card` (the cards, tiles and
  row highlights inside them, `components/CutCard.qml`, TH-D12; capped at a quarter of the card's short
  side), on the corners `shape.cutCorners` names (`all`, `far` = the two away from the bar, `br`, `tl`).
  No `cuts.card`: inner cards keep `cardRadius` (rounded or square).
- Wallpapers are not stored here: each theme's folder is `~/Pictures/Wallpapers/themes/<id>/`.

Check a theme: `node tests/lib.test.mjs` validates every folder here (no warnings allowed,
text contrast checked for every variant). The designs these files come from:
`brain/projects/themes/design/<id>/` (specs and approved mockups).
