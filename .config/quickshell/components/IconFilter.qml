import QtQuick
import QtQuick.Effects
import qs.services

// The theme's tone for app and tray icons (Phase 5 stage 4; effects.greyscaleIcons / iconSaturation →
// Looks.iconSaturation): grey (Ghoul, Bleach) or muted (AoT), a touch more contrast, as the kits' CSS
// filters. Use as `layer.enabled: Looks.iconFilter; layer.effect: IconFilter {}` on the icon itself, so
// Blur creates no layer. Static: one pass when the icon changes. (MultiEffect: saturation is always on,
// there is no saturationEnabled.)
MultiEffect {
    saturation: Looks.iconSaturation - 1
    contrast: Looks.iconSaturation < 0.5 ? 0.1 : 0.03
}
