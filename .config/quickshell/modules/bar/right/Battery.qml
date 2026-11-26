import Quickshell
import QtQuick
import Quickshell.Services.UPower
import qs.services
import qs.components

BarButton {
    id: root

    property bool hasBattery: UPower.displayDevice !== null

    // Hide if no battery devices
    visible: UPower.displayDevice?.isLaptopBattery !== false

    readonly property var battery: UPower.displayDevice //define battery
    readonly property real percentage: UPower.displayDevice?.percentage ?? 0 // define battery percentage
    readonly property int batteryLevel: Math.round(percentage * 100) // set battery level
    readonly property bool isCharging: battery?.state === UPowerDeviceState.Charging || battery?.state === UPowerDeviceState.FullyCharged

    readonly property color batteryColor: {
        if (isCharging)       return Colors.success
        if (batteryLevel <= 10) return Colors.danger
        if (batteryLevel <= 20) return Colors.orange
        return root.hovered ? Colors.accent : Colors.foreground
    }

    readonly property string batteryIcon: {
        if (isCharging)        return Icons.get("batCharging") + " "
        if (batteryLevel < 10) return Icons.get("bat10") + " "
        if (batteryLevel < 20) return Icons.get("bat20") + " "
        if (batteryLevel < 40) return Icons.get("bat40") + " "
        if (batteryLevel < 60) return Icons.get("bat60") + " "
        if (batteryLevel < 80) return Icons.get("bat80") + " "
        return Icons.get("batFull") + " "
    }

    // a theme's HP bar (SAO: extras.hpBar, HpBar.qml) replaces the icon and number
    readonly property bool hpOn: (Looks.parts.extras ?? {}).hpBar === true
    minContentWidth: hpOn && hasBattery ? 156 : 0
    textColor: root.batteryColor
    text: hasBattery && !hpOn ? batteryIcon + batteryLevel + "%" : ""
    onClicked: Panels.toggle("controlCenter", (QsWindow.window as QsWindow)?.screen)

    // the theme's battery look (ThemeParts.js: extras hpBar, SAO)
    PartSlots { anchors.fill: parent; part: "extras"; fields: ["hpBar"]; host: root }
}
