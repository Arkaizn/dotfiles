import Quickshell
import Quickshell.Services.UPower
import QtQuick
import qs.services
import qs.services.lib
import "parts"

// What one monitor shows while locked. Built from the parts the login screen
// (greeter/) shares: LockStage (wallpaper, fade, keys), LockClock,
// AnyKeyHint, AuthCard, LockChip, PowerRow.
//
//  idle:  blurred wallpaper, big clock, "press any key", media + notifications
//  auth:  clock moves up and shrinks, password card fades in
//  Any key / click goes idle → auth (the key you pressed is already typed),
//  Esc goes back, 30s without typing goes back on its own.
LockStage {
    id: root

    property var screen: null

    main: lock.showsUi(screen?.name ?? "")
    // QS_WALLPAPER_FILE: the nested test rig's scratch copy (services/Wallpapers.qml reads the same); unset live
    wallpaper: Quickshell.env("QS_WALLPAPER_FILE") || Quickshell.env("HOME") + "/.local/share/backgrounds/pywallpaper.png"
    blur: show.blur
    passwordField: card.field

    // display name from the settings app (Profile), else the user name
    readonly property string user: Settings.profile.name || (Quickshell.env("USER") ?? "")
    // what to show (Settings → Lockscreen; services/lib/LockItems.js)
    readonly property var show: LockItems.resolve(Settings.lockscreen)
    // a theme's words (Properties.themeLock.words, LockItems.words; {} with Blur = today's text)
    readonly property var look: Properties.themeLock ?? {}
    readonly property bool themedWords: look.words !== undefined

    // a theme's picture behind the clock (Properties.themeLock.decor: lily, slash, wall, …); none with Blur
    LockDecor {}

    // a theme's rings round the clock (ORV v10: lockscreen.style "orv-rings"); none with Blur
    LockRings { auth: root.auth }

    LockClock {
        stage: root
        seconds: root.show.seconds
        date: root.show.date
    }

    // sits just above the media card (or near the bottom without one)
    AnyKeyHint {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: media.visible ? media.top : parent.bottom
        anchors.bottomMargin: media.visible ? 28 : 70
        show: root.show.hint
        auth: root.auth
        // FIDO2: a touch unlocks right from here (LockScreen's `touch`); with a theme's words the
        // key gets a second line (owner, 2026-11-22: theme words + key cue)
        readonly property bool fido: root.lock.keyMode === "fido2"
        text: LockItems.words(root.look, "anyKey", {}, fido ? "Press any key or touch your YubiKey" : "Press any key to unlock")
        subText: fido && root.themedWords ? "or touch your YubiKey" : ""
        themed: root.themedWords
    }

    AuthCard {
        id: card
        stage: root
        lock: root.lock
        showAvatar: root.show.avatar
        avatar: Quickshell.env("HOME") + "/.face?r=" + (Settings.profile.faceRev ?? 0)
        greeting: LockItems.words(root.look, "hello", { name: root.user }, "Hello, " + root.user)
    }

    // ── Top-left: when it was locked ──
    Text {
        visible: root.show.lockedSince
        anchors { left: parent.left; top: parent.top; margins: Tokens.space.s32 }
        readonly property string since: Qt.formatTime(new Date(root.lock.lockedAt), "HH:mm")
        text: "󰌾  " + LockItems.words(root.look, "lockedSince", { time: since }, "Locked since " + since)
        textFormat: Text.PlainText
        color: Colors.onWallpaper(0.55)
        font.pixelSize: Tokens.font.body
        font.family: Properties.fontFamily
    }

    // ── Top-right: connected Bluetooth devices, then batteries ──
    Row {
        anchors { right: parent.right; top: parent.top; margins: 28 }
        spacing: Tokens.space.s8

        // headset, controller, … with its battery when it reports one
        Repeater {
            model: root.show.bluetooth ? BluetoothPower.connected : []
            delegate: LockChip {
                required property var modelData
                readonly property int level: BluetoothPower.battery(modelData)
                text: BluetoothPower.iconFor(modelData) + "  " + modelData.name + (level >= 0 ? "  " + level + "%" : "")
                warn: level >= 0 && level <= 15
            }
        }

        Repeater {
            model: {
                if (!root.show.batteries) return []
                const d = UPower.displayDevice
                const own = d?.isLaptopBattery ? [{ icon: "󰁹", level: Math.round(d.percentage * 100) }] : []
                return own.concat(CustomBatteries.available.map(b => ({ icon: b.icon, level: b.level })))
            }
            delegate: LockChip {
                required property var modelData
                text: modelData.icon + "  " + modelData.level + "%"
                warn: modelData.level <= 15
            }
        }
    }

    // ── Bottom-centre: media ──
    LockMedia {
        id: media
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Tokens.space.s32 }
        visible: root.show.media && player !== null
        controls: root.show.mediaControls
    }

    // ── Right side: notifications ──
    LockNotifications {
        anchors { right: parent.right; rightMargin: Tokens.space.s32; verticalCenter: parent.verticalCenter }
        width: 360
        visible: root.show.notifications !== "off" && Notifs.count > 0
        privateMode: root.show.notifications === "private"
    }

    // ── Bottom-right: power ──
    PowerRow {
        visible: root.show.power
        anchors { right: parent.right; bottom: parent.bottom; margins: Tokens.space.s32 }
        onRun: id => id === "suspend" ? Session.suspend() : id === "reboot" ? Session.reboot() : Session.poweroff()
    }
}
