import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.services.lib
import "network"
import "wm"
import "bar"
import "connections"
import "dotfiles"
import "notifications"
import "theme"
import "audio"
import "media"
import "bluetooth"
import "power"
import "defaultapps"
import "clipboard"
import "diagnostics"
import "keys"
import "yubikey"
import "updates"
import "profiles"
import "maintenance"
import "icons"
import "../mail"
import "../calendar"
import "SettingsSearch.js" as SI

// Settings app: a normal (floating) window to change the Properties.qml
// values and some compositor settings. Changes apply live and are saved to
// settings.json (services/Settings.qml); niri ones go to niri's override
// file (services/NiriSettings.qml), Hyprland ones to Hyprland's
// (services/HyprSettings.qml). Only the running compositor's pages show.
//
// Open it with:  qs ipc call settings toggle   (Mod+S, set in the override file)
//                qs ipc call settings openPage <id>   (ids below, e.g. niriLayout)
Scope {
    id: root

    // kept across shell reloads (config edits etc.): an open window comes back
    property alias open: persist.open
    property alias pageId: persist.pageId
    PersistentProperties {
        id: persist
        reloadableId: "settingsWindow"
        property bool open: false
        property string pageId: "home"
    }

    // open, or bring the already open window to the front (the compositor
    // focuses it, switching workspace / monitor if needed)
    // opened without a page (keepPage: openPage / editKeybind chose one): the home page,
    // i.e. only the search and the folded sidebar
    function show(keepPage) {
        if (root.open) Compositor.focusWindow(NiriSettings.windowTitle)
        else if (!keepPage) root.pageId = "home"
        root.open = true
    }

    // e.g. openPage("niriInput")
    function openPage(id) {
        if (id === "packages") { id = "cleanup"; root.pendingAnchor = "packages" }      // merged into Cleanup & packages
        if (id === "vpn" || id === "wifi") { root.pendingAnchor = id; id = "network" }    // its tab (control center lists)
        const layoutTab = { barlayout: "bar", dashlayout: "dashboard", cclayout: "cc" }[id]      // merged into Layouts
        if (layoutTab) { id = "layouts"; root.pendingAnchor = layoutTab }
        const known = root.visiblePages.some(p => p.id === id)
        if (known) root.pageId = id
        root.show(known)
    }
    // the cheatsheet's edit button: Keybinds page with that bind's editor
    // (keys normalized like Keybinds.normKeys, e.g. "mod+shift+s")
    function editKeybind(keys) {
        root.pendingKeybind = keys
        root.pageId = "keybinds"
        root.show(true)
    }

    // what the IPC target and the rest of the shell (Panels.call("settings", …)) can do
    property var filesDialog: null           // FilesTransfer, while the window exists (Apps → Files → Export / import)
    readonly property var api: ({
        toggle: () => root.open = !root.open,
        open: () => root.show(),
        close: () => root.open = false,
        openPage: id => root.openPage(id),
        editKeybind: keys => root.editKeybind(keys)
    })
    Component.onCompleted: Panels.register("settings", api)
    Component.onDestruction: Panels.unregister("settings", api)

    IpcHandler {
        target: "settings"
        function toggle(): void { root.api.toggle() }
        function open(): void { root.api.open() }
        function close(): void { root.api.close() }
        // e.g. qs ipc call settings openPage niriInput
        function openPage(id: string): void { root.api.openPage(id) }
        function editKeybind(keys: string): void { root.api.editKeybind(keys) }
    }

    // Custom pages (spec `custom: "<id>"`) shown by one Loader: id → file, relative to
    // this one. A new page = its file + an entry in `pages` + one line here. Pages
    // that need extra wiring (accounts, network, keybinds, …) have their own Loader below.
    readonly property var customPages: ({
        "monitors": "MonitorsPage.qml",
        "accounts": "AccountsPage.qml",
        "autostart": "wm/AutostartPage.qml",
        "lockscreen": "LockscreenPage.qml",
        "greeter": "GreeterPage.qml",
        "panelEditor": "PanelEditorPage.qml",
        "desktopWidgets": "DesktopWidgetsPage.qml",
        "pets": "pets/PetsPage.qml",
        "import": "wm/ImportPage.qml",
        "syntax": "wm/SyntaxPage.qml",
        "bluetooth": "bluetooth/BluetoothPage.qml",
        "diskusage": "maintenance/DiskUsagePage.qml",
        "services": "maintenance/ServicesPage.qml",
        "errorlog": "maintenance/ErrorLogPage.qml",
        "boottime": "maintenance/BootTimePage.qml",
        "diskhealth": "maintenance/DiskHealthPage.qml",
        "mirrors": "maintenance/MirrorsPage.qml",
        "profiles": "profiles/ProfilesPage.qml",
        "updates": "updates/UpdatesPage.qml",
        "icons": "icons/IconsPage.qml",
        "keys": "keys/KeysPage.qml",
        "yubikey": "yubikey/YubikeyPage.qml",
        "diagnostics": "diagnostics/DiagnosticsPage.qml",
        "clipboard": "clipboard/ClipboardPage.qml",
        "defaultapps": "defaultapps/DefaultAppsPage.qml",
        "power": "power/PowerPage.qml",
        "audio": "audio/AudioPage.qml",
        "media": "media/MediaPage.qml",
        "theme": "theme/LooksPage.qml",
        "notifications": "notifications/NotificationsPage.qml",
        "dotfiles": "dotfiles/DotfilesPage.qml",
        "connections": "connections/ConnectionsPage.qml",
        "servers": "servers/ServersPage.qml",
        "health": "HealthPage.qml",
        "profile": "ProfilePage.qml",
        "home": "HomePage.qml"
    })

    // ── Pages ────────────────────────────────────────────────────────────────
    // "properties" items are complete here; "niri" / "hyprland" items only name
    // a key of NiriSettings.schema / HyprSettings.schema and add layout hints
    // (sub / dependsOn). Pages with `wm` only show on that compositor.
    property string pendingKeybind: ""
    property string pendingAnchor: ""      // where on a custom page to open (search: "hosts", "profile:<uuid>", …)
    property string flashKey: ""           // "store.key" of a setting to scroll to and flash
    readonly property string wm: Compositor.isHyprland ? "hyprland" : "niri"
    readonly property string wmGroup: Compositor.isHyprland ? "Hyprland" : "Niri"
    // the maintenance tools fold out under Maintenance in the sidebar like the apps' pages
    // (subnav: the tool itself is highlighted there, no back button)
    readonly property var visiblePages: pages.filter(p => !p.wm || p.wm === wm)
        .map(p => p.parent === "maintenance" ? Object.assign({ subnav: true }, p) : p).concat(appSubPages)
    // the mail / calendar apps' own settings pages (MailSettingsPages, CalendarSettingsPages):
    // sub-pages of Mail / Calendar, listed under them in the sidebar while one of them is open.
    // action entries (Add account) are buttons that open the app
    readonly property var appSubPages: [["mail", MailStore.settingsPages], ["calendar", CalendarStore.settingsPages]]
        .reduce((all, [app, list]) => all.concat(list.map(sp => ({
            id: app + "/" + sp.id, group: "Apps", parent: app, subnav: true, custom: sp.action ? "" : "appSettings",
            app: app, sub: sp.id, action: !!sp.action, icon: sp.color ? "󰄯" : sp.icon ?? "", tint: sp.color ?? "",
            title: sp.label, desc: sp.heading ?? "", keywords: app + (sp.id.startsWith("acc:") ? " account" : "")
        }))), [])
    function subPagesOf(id) { return visiblePages.filter(p => p.parent === id && p.subnav) }
    // the sidebar's pages top to bottom, sub-pages under theirs (which way a page comes in)
    readonly property var navOrder: {
        const out = []
        for (const g of ["Shell", "System", "Apps", wmGroup, "Developer"])
            for (const p of visiblePages.filter(p => p.group === g && !p.parent && p.nav !== false)) {
                out.push(p.id)
                for (const s of subPagesOf(p.id)) out.push(s.id)
            }
        return out
    }

    readonly property var pages: [
        // where Settings opens: in no group, so every sidebar group stays folded (not in the search)
        { id: "home", group: "", nav: false, icon: "󰒓", title: "Settings", custom: "home",
          desc: "Everything about the shell, the system and its apps" },
        { id: "profile", group: "Shell", icon: "󰀄", title: "Profile", custom: "profile",
          desc: "Your picture and name on the dashboard and lockscreen" },
        { id: "lockscreen", group: "Shell", icon: "󰌾", title: "Lockscreen", custom: "lockscreen",
          desc: "What the lockscreen shows, and on which monitor" },
        { id: "greeter", group: "Shell", icon: "󰍂", title: "Login screen", custom: "greeter",
          desc: "The greeter before you log in: follows the lockscreen, user and session" },
        { id: "desktopWidgets", group: "Shell", icon: "󰕮", title: "Desktop widgets", custom: "desktopWidgets",
          desc: "Clock, calendar, media player, stats … on the wallpaper" },
        { id: "pets", group: "Shell", icon: "󰄛", title: "Desktop pets", custom: "pets",
          keywords: "pet pets cat dog bunny rabbit hamster dino dinosaur animal pixel desktop bar walk sleep coat colour color game offline runner jump score",
          desc: "Small pixel animals on the bar, and the game for when you're offline" },

        { id: "appearance", group: "Shell", icon: "󰏘", title: "Appearance", store: "properties",
          desc: "Font, text and icons used all over the shell",
          sections: [
            { title: "Text", items: [
                { key: "fontFamily", type: "font", label: "Font", desc: "A Nerd Font (the icons come from it); used for every text in the shell" },
                { key: "pixelSize", type: "int", min: 8, max: 24, label: "Text size", desc: "Every text in the shell scales with it" },
                { key: "fontBold", type: "bool", label: "Bold button text" },
                { key: "color", keywords: "text color font colour icon tint", type: "color", label: "Text & icon color", desc: "Buttons, fields and bar icons; an unreadable pick falls back to the scheme's" } ] },
            { title: "Icons", items: [
                { key: "iconSize", type: "int", min: 10, max: 32, label: "Icon size", desc: "Bar buttons, tray and profile" } ] } ] },

        { id: "icons", group: "Shell", icon: "󰀻", title: "Icons", custom: "icons",
          keywords: "icons icon glyph nerd font change arch logo symbol font family",
          desc: "The shell's Nerd Font, and every icon (click one to change it)" },

        { id: "bar", group: "Shell", icon: "󰍜", title: "Bar", store: "properties",
          desc: "Shape and spacing of the top bar",
          sections: [
            { title: "Shape", items: [
                { key: "barRadius", keywords: "round rounded", type: "int", min: 0, max: 30, label: "Corner radius" },
                { key: "barInset", keywords: "margin gap offset", type: "int", min: 0, max: 40, label: "Distance to screen edge", desc: "Also where popups attach" } ] },
            { title: "Content", items: [
                { key: "barMarginLeft", type: "int", min: 0, max: 60, label: "Left padding" },
                { key: "barMarginRight", type: "int", min: 0, max: 60, label: "Right padding" },
                { key: "spacing", type: "int", min: 0, max: 24, label: "Space between modules" },
                { key: "interval", type: "int", min: 100, max: 5000, step: 100, label: "Stats refresh (ms)",
                  desc: "How often CPU, GPU and memory update" } ] } ] },
        { id: "profiles", group: "Shell", nav: false, icon: "󰆓", title: "Profiles", custom: "profiles",
          keywords: "profile profiles preset snapshot switch work gaming save settings mode export import share icon",
          desc: "Save settings under a name and switch between them" },
        { id: "theme", group: "Shell", icon: "󰏘", title: "Theme", custom: "theme",
          keywords: "theme themes look orv omniscient ghoul bleach attack titan ninjago cyberpunk sao sword art online re zero spider variant parts mix colours colors from wallpaper transition animation preview reset pywal wal color scheme palette light dark mode saturation backend saved base16",
          desc: "the theme: cards, variants, parts, colours from the wallpaper, switch animation; pywal colours" },
        { id: "notifications", group: "Shell", icon: "󰂚", title: "Notifications", custom: "notifications",
          keywords: "do not disturb dnd quiet silent schedule night popup position timeout rules mute app test",
          desc: "Do not disturb, popups and per-app rules" },
        { id: "layouts", group: "Shell", icon: "󰕮", title: "Layouts", custom: "layouts",
          keywords: "layout bar dashboard control center notification center modules widgets cards tiles buttons order arrange drag position hide own custom card left right center clock tray workspaces cpu gpu memory temperature profile music media calendar stats per monitor edit live wiggle",
          desc: "What sits where: bar modules, dashboard cards, control center cards" },

        { id: "panels", group: "Shell", icon: "󰖯", title: "Panels", store: "properties",
          desc: "Bar background, popups, dashboard, launcher and cards",
          sections: [
            { title: "Colors", items: [
                { key: "panelColor", keywords: "transparency opacity transparent background color alpha", type: "color", label: "Panel background", desc: "Bar and every popup" },
                { key: "panelBorder", keywords: "outline color transparency", type: "color", label: "Panel border" },
                { key: "cardBorder", keywords: "outline color transparency", type: "color", label: "Card border", desc: "Inner cards in the dashboard and control center" },
                { key: "panelBorderWidth", keywords: "outline thickness", type: "real", min: 0, max: 4, step: 0.5, label: "Border width" } ] },
            { title: "Corners", items: [
                { key: "panelRadius", type: "int", min: 0, max: 48, label: "Big panels",
                  desc: "Dashboard, notification center, launcher, lockscreen" },
                { key: "popupRadius", type: "int", min: 0, max: 32, label: "Notification popups" },
                { key: "flareRadius", type: "int", min: 0, max: 48, label: "Bar flares",
                  desc: "Inverted corners where a popup meets the bar" } ] } ] },

        { id: "panelEditor", group: "Shell", icon: "󰹑", title: "Panel editor", custom: "panelEditor",
          keywords: "size resize width height dashboard control center notification center launcher bigger smaller panel editor",
          desc: "Size of the dashboard, control center, notification center and each launcher view" },

        { id: "buttons", group: "Shell", icon: "󰆽", title: "Buttons", store: "properties",
          desc: "Size and shape of buttons",
          sections: [
            { title: "Size", items: [
                { key: "buttonHeight", type: "int", min: 20, max: 48, label: "Height", desc: "Bar buttons, icon buttons, fields" },
                { key: "buttonWidth", type: "int", min: 12, max: 48, label: "Bar button padding", desc: "Extra width around bar button content" } ] },
            { title: "Corners", items: [
                { key: "radius", type: "int", min: 0, max: 20, label: "Buttons & fields" },
                { key: "buttonradius", type: "int", min: 0, max: 20, label: "Bar stat modules", desc: "CPU, memory, temperature … in the bar" } ] } ] },

        { id: "motion", group: "Shell", icon: "󰑮", title: "Motion", store: "properties",
          desc: "Animation speed, reduce motion, hover and press feedback",
          sections: [
            { title: "Everywhere", items: [
                { key: "reduceMotion", keywords: "accessibility animation off instant still calm motion sickness", type: "bool",
                  label: "Reduce motion", desc: "Every animation becomes instant; pulsing and scrolling effects stop" },
                { key: "animSpeed", keywords: "speed animation slower faster duration length", type: "real", min: 0.25, max: 2, step: 0.05,
                  label: "Duration factor", desc: "1 = normal, 0.5 = twice as fast, 2 = twice as slow" },
                { key: "squashAmount", keywords: "squash stretch bounce springy cartoon flat press settle animation style", type: "int", min: 0, max: 100, step: 5,
                  label: "Squash and stretch (%)", desc: "How flat pressed buttons get and how far moving things stretch and settle; 0 = off, buttons just shrink" },
                { key: "panelSquash", keywords: "squash stretch panel dashboard control center launcher open close narrow small grow start animation", type: "int", min: 0, max: 50, step: 5,
                  label: "Panels start narrower (%)", desc: "Dashboard, control centre and launcher open from this much narrower and close back to it; 0 = off" } ] },
            { title: "Buttons", items: [
                { key: "bDuration", keywords: "speed animation time duration", type: "int", min: 0, max: 600, step: 10, label: "Animation length (ms)" },
                { key: "onEnteredButtonScale", keywords: "hover grow bigger animation", type: "real", min: 1, max: 1.3, step: 0.01, label: "Hover zoom" },
                { key: "onPressedButtonScale", keywords: "click shrink smaller animation", type: "real", min: 0.7, max: 1, step: 0.01, label: "Press shrink",
                  desc: "Used while Squash and stretch is 0" },
                { key: "onEnteredTextScale", type: "real", min: 1, max: 1.5, step: 0.01, label: "Workspace & tray hover zoom" } ] } ] },

        { id: "battery", group: "System", icon: "󰁹", title: "Battery", store: "battery",
          desc: "Warnings when the battery runs low",
          sections: [
            { title: "Low battery", items: [
                { key: "lowAlert", type: "bool", def: true, label: "Low battery warning",
                  desc: "A notification to plug in, repeated while the battery is low" },
                { key: "lowLevel", type: "int", def: 20, min: 5, max: 50, dependsOn: "lowAlert",
                  label: "Below (%)" },
                { key: "lowInterval", type: "int", def: 5, min: 1, max: 30, dependsOn: "lowAlert",
                  label: "Repeat every (minutes)" },
                { key: "testLow", type: "button", icon: "󰂃", text: "Send test", dependsOn: "lowAlert",
                  label: "Try it", run: () => BatteryAlerts.test(false) } ] },
            { title: "Critical battery", items: [
                { key: "criticalAlert", type: "bool", def: true, label: "Critical battery warning",
                  desc: "Urgent notification, more often" },
                { key: "criticalLevel", type: "int", def: 10, min: 2, max: 30, dependsOn: "criticalAlert",
                  label: "Below (%)" },
                { key: "criticalInterval", type: "int", def: 1, min: 1, max: 10, dependsOn: "criticalAlert",
                  label: "Repeat every (minutes)" },
                { key: "testCritical", type: "button", icon: "󰂃", text: "Send test", dependsOn: "criticalAlert",
                  label: "Try it", run: () => BatteryAlerts.test(true) } ] } ] },

        { id: "maintenance", group: "System", icon: "󰖷", title: "Maintenance", custom: "maintenance",
          keywords: "maintenance overview tools status system care attention",
          desc: "Every maintenance tool at a glance" },

        { id: "health", group: "Maintenance", parent: "maintenance", icon: "󰓙", title: "Health", custom: "health",
          keywords: "doctor diagnose problems missing packages dependencies check",
          desc: "Is everything the shell needs installed and working?" },

        { id: "defaultapps", group: "Apps", icon: "󰀻", title: "Default apps", custom: "defaultapps",
          keywords: "default application browser file manager editor image viewer video player music pdf email mail archive open with mime xdg",
          desc: "Which app opens links, folders, images, …" },
        { id: "clipboard", group: "Apps", icon: "󰅍", title: "Clipboard", custom: "clipboard",
          keywords: "clipboard history cliphist copy paste pause clear wipe password keepassxc secret",
          desc: "Clipboard history and passwords" },
        { id: "accounts", group: "Apps", icon: "󰀓", title: "Accounts", custom: "accounts",
          keywords: "account accounts mail email calendar caldav icloud microsoft 365 exchange google login add new export import move transfer another device backup passphrase",
          desc: "Mail and calendar accounts: add, export, import" },
        { id: "connections", group: "Apps", icon: "󰢹", title: "Remote connections", custom: "connections",   // "Connections" until 2026-12-26 (mixed up with network connections)
          keywords: "connections ssh rdp vnc remote desktop xfreerdp vncviewer server saved hosts export import backup file",
          desc: "Saved SSH, RDP and VNC connections for the launcher" },
        { id: "servers", group: "Apps", icon: "󰒋", title: "Servers", custom: "servers",
          keywords: "servers homelab manage-svs ssh sftp updates scan proxmox docker health checks notifications reboot terminal export import",
          desc: "The Servers app: automatic scans, notifications, updates (this device only)" },
        { id: "audio", group: "System", icon: "󰕾", title: "Audio", custom: "audio",
          keywords: "sound volume speaker headphones microphone mic input output pipewire default device profile hdmi surround mute pavucontrol",
          desc: "Devices, volume limits and sound card profiles" },
        { id: "media", group: "System", icon: "󰝚", title: "Media sources", custom: "media",
          keywords: "media music player mpris feishin jellyfin phone remote session mediasync bridge discover local device sources now playing finamp server login",
          desc: "Players on this device and remote Jellyfin sessions (mediasync)" },
        { id: "bluetooth", group: "System", icon: "󰂯", title: "Bluetooth", custom: "bluetooth",
          keywords: "bluetooth adapter paired devices trust block rename forget discoverable visible headphones controller blueman",
          desc: "Adapter and paired devices" },
        { id: "power", group: "System", icon: "󰓅", title: "Power", custom: "power",
          keywords: "power profile performance balanced saver battery energy powerprofilesctl",
          desc: "Power profiles" },
        { id: "yubikey", group: "System", icon: "󰌋", title: "YubiKey", custom: "yubikey",
          keywords: "yubikey security key fido2 u2f otp pam login sudo lockscreen touch 2fa hardware key pam_u2f pam_yubico",
          desc: "Log in, unlock and sudo with a YubiKey (FIDO2 or OTP), next to the password" },
        { id: "updates", group: "Maintenance", parent: "maintenance", icon: "󰚰", title: "Updates", custom: "updates",
          keywords: "updates upgrade pacman yay aur checkupdates pacnew reboot kernel arch news",
          desc: "Pending updates, reboot needed, Arch news, .pacnew files" },
        { id: "cleanup", group: "Maintenance", parent: "maintenance", icon: "󰃢", title: "Cleanup & packages", custom: "cleanup",
          keywords: "cache clean free space orphan packages pacman cache journal crash dumps coredump trash empty installed biggest size aur explicit dependency pacman log history recently unused remove orphans",
          desc: "Free space (caches, logs, trash) and package upkeep (unused, biggest, recent)" },
        { id: "diskusage", group: "Maintenance", parent: "maintenance", icon: "󰋊", title: "Disk usage", custom: "diskusage",
          keywords: "disk usage space ncdu treesize gdu du biggest files folders full",
          desc: "What takes space, folder by folder" },
        { id: "services", group: "Maintenance", parent: "maintenance", icon: "󰒏", title: "Failed services", custom: "services",
          keywords: "systemd failed services units restart reset failed systemctl",
          desc: "Services that failed, with their log" },
        { id: "errorlog", group: "Maintenance", parent: "maintenance", icon: "󰀦", title: "Error log", custom: "errorlog",
          keywords: "journal journalctl errors warnings log boot quickshell log",
          desc: "Errors of this or the last boot" },
        { id: "boottime", group: "Maintenance", parent: "maintenance", icon: "󰑮", title: "Boot time", custom: "boottime",
          keywords: "boot time startup slow systemd-analyze blame critical chain",
          desc: "What slows down booting" },
        { id: "diskhealth", group: "Maintenance", parent: "maintenance", icon: "󰋊", title: "Disk health", custom: "diskhealth",
          keywords: "smart smartctl ssd nvme health wear temperature errors disk",
          desc: "SMART status of your drives" },
        { id: "mirrors", group: "Maintenance", parent: "maintenance", icon: "󰒍", title: "Mirrors", custom: "mirrors",
          keywords: "mirrors mirrorlist reflector pacman download speed",
          desc: "Pacman mirror list: age, refresh with reflector" },
        { id: "dotfiles", group: "Maintenance", parent: "maintenance", icon: "󰊢", title: "Dotfiles", custom: "dotfiles",
          keywords: "git repo sync push pull update backup github rsync check differences",
          desc: "Your dotfiles repo: status, differences with ~/.config, sync scripts" },
        { id: "diagnostics", group: "Maintenance", parent: "maintenance", icon: "󰛳", title: "Network tools", custom: "diagnostics",
          keywords: "ping traceroute port open nc netcat speed test speedtest internet bandwidth latency diagnose network connectivity captive portal online offline dns router gateway",
          desc: "Connectivity, ping, traceroute, port check, speed test" },
        { id: "network", group: "System", icon: "󰛳", title: "Network", custom: "network",
          keywords: "nm-connection-editor networkmanager connection editor",
          desc: "Your network, Wi-Fi, VPN, saved connections, DNS (NetworkManager)" },

        { id: "keybinds", group: wmGroup, icon: "󰌌", title: "Keybinds", custom: "keybinds",
          desc: "Search, change, disable and add keybinds" },
        { id: "autostart", group: wmGroup, icon: "󰐊", title: "Autostart", custom: "autostart",
          desc: "Programs started at login" },
        { id: "keys", group: "Developer", icon: "󰌆", title: "SSH & GPG", custom: "keys",
          keywords: "ssh key gpg pgp keys fingerprint agent known_hosts passphrase signing git public key",
          desc: "Your keys, agent and known hosts (private keys are never shown)" },
        { id: "syntax", group: "Developer", icon: "󰅩", title: "Syntax", custom: "syntax",
          desc: "How the shell writes the compositor config" },
        { id: "import", group: "Developer", icon: "󰋺", title: "Import custom", custom: "import",
          desc: "Move autostart and keybinds from ~/.config/custom into the settings" },

        { id: "monitors", group: wmGroup, icon: "󰍹", title: "Monitors", custom: "monitors",
          desc: "Arrange screens, resolution, refresh rate and scale" },

        { id: "launcher", group: "Apps", icon: "󰍉", title: "Launcher", store: "launcher",
          keywords: "launcher search calculator qalc math units web search duckduckgo google prefix run command ssh",
          desc: "Calculator and the g / > / ssh prefixes of the app search",
          sections: [
            { title: "In the app search", items: [
                { key: "calculator", type: "bool", def: true, label: "Calculator",
                  desc: "2+2, 5 km to mi, 10 EUR in CHF; =… for anything else (qalc). Enter copies the result" },
                { key: "prefixes", type: "bool", def: true, label: "Prefixes",
                  desc: "g <words> web search · > <program> run in a terminal (no shell) · ssh <name or user@host>" },
                { key: "searchUrl", type: "string", def: "https://duckduckgo.com/?q=%s", label: "Web search address",
                  desc: "%s = what you type, e.g. https://www.google.com/search?q=%s" } ] } ] },
        { id: "zoom", group: "Apps", icon: "󰍉", title: "App zoom", store: "zoom",
          keywords: "zoom scale scaling size bigger smaller larger text size ui ctrl plus minus wheel magnify",
          desc: "Size of everything in each app · in the app: Ctrl + / − / 0, or Ctrl + wheel",
          sections: [
            { title: "Zoom per app, %", items: [
                { key: "mail", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Mail" },
                { key: "calendar", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Calendar",
                  desc: "The hours of the day / week view zoom on their own: Ctrl Alt +/−, or Ctrl + wheel over them" },
                { key: "settings", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Settings" },
                { key: "files", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Files",
                  desc: "Over the files themselves Ctrl + wheel / Ctrl +/− change the icon size instead" },
                { key: "perfmon", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Performance monitor" },
                { key: "wizard", type: "choice", def: "100", options: AppZoom.options, unit: "%", label: "Welcome (first run)" } ] } ] },
        // the file manager: its own process; the same spec its Preferences show (FmSettings)
        { id: "files", group: "Apps", icon: "󰉋", title: "Files", store: "files",
          keywords: "file manager nautilus thunar folders browse search thumbnails preview hidden files trash copy bookmarks export import backup move another device",
          desc: "The file manager: clicks, views, search, thumbnails · in the app: ⋮ → Preferences",
          sections: FmSettings.sections().concat([
            { title: "App", items: [
                { key: "openFiles", type: "button", icon: "󰉋", text: "Open Files", label: "Files",
                  desc: "Also Mod+E · or files.sh <folder> from a terminal", run: () => FileManager.open(Quickshell.env("HOME")) },
                { key: "makeDefault", type: "button", icon: "󰄬", text: "Make it the default", label: "Default file manager",
                  desc: "Folders opened by other apps land here (Default apps → File manager; mimeapps.list is backed up first)",
                  // (the candidates are read first: set() only takes an installed entry)
                  run: () => DefaultApps.refresh(() => DefaultApps.set("files", "quickshell-files.desktop", ok => {
                      if (!ok) Jobs.run(["notify-send", "-a", "Files", "Default file manager", DefaultApps.error || "Couldn't set it (is the desktop entry linked?)"])
                  })) } ] },
            // like the settings' own export: pick what goes in; an import adds, nothing goes
            { title: "Export / import", items: [
                { key: "exportFiles", type: "button", icon: "󰈝", text: "Export…", label: "Export bookmarks and preferences",
                  desc: "Preferences, bookmarks and their groups, saved servers, starred, views — pick what goes into the file",
                  run: () => root.filesDialog?.startExport() },
                { key: "importFiles", type: "button", icon: "󰋺", text: "Import…", label: "Import bookmarks and preferences",
                  desc: "From a file made with Export: added to what's here (bookmarks, servers, starred); preferences and views replace yours",
                  run: () => root.filesDialog?.startImport() } ] } ]) },
        { id: "perfmon", group: "Apps", icon: "󰓅", title: "Performance monitor", store: "perfmon",
          keywords: "performance monitor cpu gpu temperature fan cooler kraken nzxt cam system monitor process processes task manager top sort memory chart history",
          desc: "CPU, GPU, memory, liquid cooler, sensors, processes (launcher: Performance Monitor)",
          sections: [
            { title: "Monitor", items: [
                { key: "interval", type: "int", def: 1000, min: 500, max: 5000, step: 250, label: "Update every (ms)",
                  desc: "it only reads anything while its window is open" },
                { key: "chartRange", type: "choice", def: "1 min", options: ["1 min", "5 min", "15 min"], label: "History shown",
                  desc: "Time span of the load, temperature and network charts" },
                { key: "open", type: "button", icon: "󰓅", text: "Open", label: "Performance monitor",
                  desc: "also: qs ipc call perfmon toggle", run: () => Panels.toggle("perfmon") } ] },
            { title: "Processes", items: [
                { key: "procInterval", type: "int", def: 2000, min: 1000, max: 10000, step: 500, label: "Scan every (ms)",
                  desc: "How often the process table reads /proc" },
                { key: "procSort", type: "choice", def: "cpu", options: ["cpu", "memory", "name", "pid"], label: "Sort by",
                  desc: "When the window opens; click a column header to change it there" },
                { key: "procOrder", type: "choice", def: "descending", options: ["descending", "ascending"], label: "Sort direction" },
                { key: "procLimit", type: "int", def: 15, min: 5, max: 100, step: 5, label: "Top CPU / memory rows",
                  desc: "How many processes the Top CPU and Top memory filters show" },
                { key: "procMemPct", type: "bool", def: false, label: "Memory as % of RAM too" },
                { key: "procUser", type: "bool", def: false, label: "User column" },
                { key: "procCommand", type: "bool", def: true, label: "Command line column" },
                { key: "procKernel", type: "bool", def: false, label: "Kernel threads", desc: "kworker and the like (no memory of their own)" } ] } ] },
        { id: "capture", group: "Apps", icon: "󰄀", title: "Screenshots", store: "capture",
          keywords: "screenshot screen capture recording record video grim slurp satty wf-recorder print ocr text recognition tesseract",
          desc: "Screenshots and screen recording (menu: Print, or qs ipc call capture menu)",
          sections: [
            { title: "Screenshots", items: [
                { key: "dir", type: "string", def: "~/Pictures/Screenshots", label: "Folder", desc: "Created if it doesn't exist" },
                { key: "after", type: "choice", def: "save", options: ["save", "copy", "edit"], label: "After taking one",
                  desc: "save: file + clipboard · copy: clipboard only · edit: open in satty" },
                { key: "delay", type: "choice", def: "0", options: ["0", "3", "5", "10"], label: "Delay (seconds)" },
                { key: "pointer", type: "bool", def: false, label: "Include the mouse pointer" },
                { key: "notify", type: "bool", def: true, label: "Notification", desc: "With Open / Edit / Open folder" },
                { key: "ocrLangs", type: "string", def: "eng+deu", label: "Text recognition languages",
                  desc: "tesseract languages joined with + (installed: tesseract --list-langs)" } ] },
            { title: "Recording", items: [
                { key: "videoDir", type: "string", def: "~/Videos/Recordings", label: "Folder" },
                { key: "format", type: "choice", def: "mp4", options: ["mp4", "mkv", "webm"], label: "Format" },
                { key: "audio", type: "choice", def: "both", options: ["both", "desktop", "mic", "none"], label: "Sound",
                  desc: "desktop: what you hear (monitor of the default output) · mic: default input · both: mixed into one track" } ] },
            { title: "Menu", items: [
                { key: "openMenu", type: "button", icon: "󰄀", text: "Open the capture menu", label: "Capture menu",
                  desc: "Keys in the menu: 1 region · 2 screen · 3 window · 4 text (OCR) · 5 record a window · 6 record a screen", run: () => Panels.open("capture") } ] } ] },
        { id: "calendar", group: "Apps", icon: "󰃭", title: "Calendar", store: "calendar",
          desc: "Reminders and syncing of the calendar app",
          sections: [
            { title: "Reminders", items: [
                { key: "reminders", type: "bool", def: true, label: "Reminders",
                  desc: "Notification before an event starts" },
                { key: "defaultReminder", type: "choice", def: "10", options: ["off", "5", "10", "15", "30", "60"],
                  dependsOn: "reminders", label: "Default reminder (minutes before)",
                  desc: "For events that don't have their own reminder" },
                { key: "allDayReminder", type: "bool", def: false, dependsOn: "reminders",
                  label: "All-day events", desc: "Remind at 09:00 on the day" },
                { key: "startReminder", type: "bool", def: false, dependsOn: "reminders",
                  label: "When it starts", desc: "Another notification at the start time" },
                { key: "reminderSound", type: "choice", def: "message", options: ["off", "message", "bell", "alarm", "complete"],
                  dependsOn: "reminders", label: "Sound", desc: "Played with the notification (not with do not disturb)" } ] },
            { title: "View", items: [
                { key: "defaultView", type: "choice", def: "month", options: ["day", "week", "month", "agenda"],
                  label: "Open in", desc: "View when the calendar starts" },
                { key: "dayStart", type: "choice", def: "7", options: ["6", "7", "8", "9", "10"],
                  label: "Day starts at", desc: "Where the day and week views scroll to" },
                { key: "zoom", type: "choice", def: "100", options: ["60", "80", "100", "125", "150", "200", "250", "300"],
                  label: "Zoom (%)", desc: "Hour height in the day and week views — also Ctrl + wheel there" },
                { key: "weekNumbers", type: "bool", def: true, label: "Week numbers" } ] },
            { title: "Sync", items: [
                { key: "syncMinutes", type: "choice", def: "15", options: ["5", "15", "30", "60"],
                  label: "Sync every (minutes)", desc: "In the background too, for the dashboard and reminders" },
                { key: "moveDelay", type: "choice", def: "10", options: ["0", "5", "10", "30", "60"],
                  label: "Save moved events after (seconds)",
                  desc: "Waits after the last drag in the day / week view, then saves all moves together and syncs once" } ] } ] },

        { id: "mail", group: "Apps", icon: "󰇮", title: "Mail", store: "mail",
          desc: "Checking, notifications and reading in the mail app",
          keywords: "email imap smtp icloud gmail inbox notifications thunderbird",
          sections: [
            { title: "New mail", items: [
                { key: "checkMinutes", type: "choice", def: "5", options: ["2", "5", "10", "15", "30"],
                  label: "Check every (minutes)", desc: "Also with the mail app closed" },
                { key: "notify", type: "bool", def: true, label: "Notifications",
                  desc: "One per new message, grouped when many come at once" },
                { key: "sound", type: "choice", def: "message", options: ["off", "message", "bell", "complete"],
                  dependsOn: "notify", label: "Sound", desc: "Not with do not disturb on" } ] },
            { title: "Reading", items: [
                { key: "markRead", type: "choice", def: "2", options: ["0", "2", "5", "never"],
                  label: "Mark as read (seconds after opening)" },
                { key: "threads", type: "bool", def: true, label: "Conversations",
                  desc: "Group replies with the message they answer" },
                { key: "format", type: "choice", def: "html", options: ["html", "text"], label: "Show messages as",
                  desc: "When a message has both" },
                { key: "remoteContent", type: "bool", def: false, label: "Load remote content",
                  desc: "Images from the web in every message — they can tell the sender you opened it. Embedded images always show; senders can be allowed one by one in a message" },
                { key: "style", type: "choice", def: "dark", options: ["original", "dark"], label: "Message style",
                  desc: "dark: forced dark mode, like Dark Reader — light backgrounds turn dark, dark text light, the colors' hues stay · original: the sender's colors on a light page" },
                { key: "solid", type: "bool", def: false, label: "Solid background", desc: "No transparency behind the mail window" },
                { key: "inlineAttachments", type: "bool", def: true, label: "Show image attachments inline",
                  desc: "Under the message; PDFs, images and text open in the built-in viewer" },
                { key: "saveDir", type: "string", def: "~/Downloads", label: "Save attachments to" },
                { key: "listWidth", type: "int", def: 380, min: 260, max: 720, label: "Message list width (px)",
                  desc: "Or drag the line between the list and the message in the app; a double-click there resets it" },
                { key: "sidebarWidth", type: "int", def: 230, min: 180, max: 400, label: "Folder list width (px)",
                  desc: "The sidebar with the accounts and folders; or drag the line right of it in the app" } ] },
            { title: "Favorites", items: [
                { key: "favInbox", type: "bool", def: true, label: "All inboxes", desc: "At the top of the mail app's sidebar" },
                { key: "favUnread", type: "bool", def: true, label: "Unread", desc: "Unread messages of all inboxes" },
                { key: "favStarred", type: "bool", def: true, label: "Starred", desc: "Starred messages anywhere" },
                { key: "favSent", type: "bool", def: false, label: "All sent", desc: "Every account's sent folder together" },
                { key: "favDrafts", type: "bool", def: false, label: "All drafts" },
                { key: "favArchive", type: "bool", def: false, label: "All archived" },
                { key: "favTrash", type: "bool", def: false, label: "All deleted", desc: "Every account's trash" },
                { key: "favJunk", type: "bool", def: false, label: "All junk",
                  desc: "Single folders: the pin next to a folder in the app's sidebar" } ] },
            { title: "Writing & actions", items: [
                { key: "undo", type: "choice", def: "5", options: ["0", "5", "10", "20"], label: "Undo button after archive / delete for (seconds)",
                  desc: "The server gets the change after that; Ctrl+Z in the app also works later: it moves the mail back" },
                { key: "attachmentReminder", type: "bool", def: true, label: "Attachment reminder",
                  desc: "Asks before sending when you wrote \"attached\" / \"anbei\" but nothing is attached" } ] },
            { title: "App", items: [
                { key: "openMail", type: "button", icon: "󰇮", text: "Open the mail app", label: "Mail",
                  desc: "Accounts, signatures and the rest are in the app's own settings", run: () => Panels.open("mail") },
                { key: "mailtoLinks", type: "button", icon: "󰌷", text: "Open them in Mail", label: "Email links (mailto:)",
                  desc: "Makes this mail app the default for email links (Default apps → Email; mimeapps.list is backed up first)",
                  run: () => MailStore.useForMailto((ok, err) => { if (!ok) Jobs.run(["notify-send", "-a", "Mail", "Email links", err]) }) },
                { key: "moveAccounts", type: "button", icon: "󰑓", text: "Export / import…", label: "Move accounts to another device",
                  desc: "All accounts in one file; passwords only encrypted with a passphrase", run: () => Panels.call("mail", "settings") } ] } ] },

        { id: "niriLayout", wm: "niri", group: "Niri", icon: "󰕰", title: "Layout", store: "niri",
          desc: "How windows are placed",
          sections: [
            { title: "Windows", items: [
                { key: "gaps" }, { key: "centerColumn" }, { key: "columnWidth" }, { key: "cornerRadius" } ] },
            { title: "Apps", items: [ { key: "preferNoCsd" } ] } ] },

        { id: "niriLooks", wm: "niri", group: "Niri", icon: "󰖲", title: "Decorations", store: "niri",
          desc: "Focus ring, border and shadows",
          sections: [
            { title: "Focus ring", items: [
                { key: "ringOn" },
                { key: "ringWidth", dependsOn: "ringOn" },
                { key: "ringActive", dependsOn: "ringOn" },
                { key: "ringInactive", dependsOn: "ringOn" } ] },
            { title: "Border", items: [
                { key: "borderOn" },
                { key: "borderWidth", dependsOn: "borderOn" },
                { key: "borderInactive", dependsOn: "borderOn" },
                { key: "borderUrgent", dependsOn: "borderOn" } ] },
            { title: "Shadow", items: [
                { key: "shadowOn" },
                { key: "shadowSoftness", dependsOn: "shadowOn" },
                { key: "shadowSpread", dependsOn: "shadowOn" },
                { key: "shadowColor", dependsOn: "shadowOn" } ] } ] },

        { id: "niriEffects", wm: "niri", group: "Niri", icon: "󰂵", title: "Effects", store: "niri",
          desc: "Animations and blur",
          sections: [
            { title: "Animations", items: [ { key: "animationsOn" }, { key: "slowdown", dependsOn: "animationsOn" } ] },
            { title: "Blur", items: [ { key: "appBlur" }, { key: "blurPasses" }, { key: "blurOffset" } ] } ] },

        { id: "niriInput", wm: "niri", group: "Niri", icon: "󰌌", title: "Input", store: "niri",
          desc: "Keyboard, touchpad, mouse and cursor",
          sections: [
            { title: "Keyboard", items: [ { key: "kbLayout" }, { key: "numlock" } ] },
            { title: "Pointer", items: [ { key: "touchpadAccel" }, { key: "mouseAccel" }, { key: "cursorSize" } ] } ] },

        { id: "hyprLayout", wm: "hyprland", group: "Hyprland", icon: "󰕰", title: "Layout", store: "hyprland",
          desc: "How windows are placed",
          sections: [
            { title: "Tiling", items: [ { key: "layout" }, { key: "gapsIn" }, { key: "gapsOut" } ] },
            { title: "Corners", items: [ { key: "rounding" }, { key: "roundingPower" } ] } ] },

        { id: "hyprLooks", wm: "hyprland", group: "Hyprland", icon: "󰖲", title: "Decorations", store: "hyprland",
          desc: "Borders, opacity and shadows",
          sections: [
            { title: "Border", items: [ { key: "borderSize" }, { key: "activeBorder" }, { key: "inactiveBorder" } ] },
            { title: "Opacity", items: [
                { key: "activeOpacity" }, { key: "inactiveOpacity" },
                { key: "dimInactive" }, { key: "dimStrength", dependsOn: "dimInactive" } ] },
            { title: "Shadow", items: [
                { key: "shadowOn" },
                { key: "shadowRange", dependsOn: "shadowOn" },
                { key: "shadowPower", dependsOn: "shadowOn" },
                { key: "shadowColor", dependsOn: "shadowOn" } ] } ] },

        { id: "hyprEffects", wm: "hyprland", group: "Hyprland", icon: "󰂵", title: "Effects", store: "hyprland",
          desc: "Animations and blur",
          sections: [
            { title: "Animations", items: [ { key: "animationsOn" } ] },
            { title: "Blur", items: [
                { key: "blurOn" },
                { key: "blurSize", dependsOn: "blurOn" },
                { key: "blurPasses", dependsOn: "blurOn" },
                { key: "blurVibrancy", dependsOn: "blurOn" },
                { key: "blurXray", dependsOn: "blurOn" } ] } ] },

        { id: "hyprInput", wm: "hyprland", group: "Hyprland", icon: "󰌌", title: "Input", store: "hyprland",
          desc: "Keyboard, mouse and touchpad",
          sections: [
            { title: "Keyboard", items: [ { key: "kbLayout" }, { key: "numlock" } ] },
            { title: "Pointer", items: [ { key: "sensitivity" }, { key: "accelProfile" }, { key: "followMouse" } ] },
            { title: "Touchpad", items: [ { key: "naturalScroll" }, { key: "scrollFactor" } ] } ] }
    ]

    // ── Search ───────────────────────────────────────────────────────────────
    // Places on the custom pages (no settings list of their own), so search
    // finds them too. target: where on the page (tab / editor), action: run it.
    readonly property var places: [
        { page: "network", target: "wifi", label: "Saved Wi-Fi networks", desc: "Auto-connect, priority, forget, password", keywords: "wlan wireless ssid autoconnect priority forget password known", icon: "󰖩" },
        { page: "network", target: "wifi", label: "Join a network", desc: "Connect to a Wi-Fi by name, also one that doesn't broadcast it (hidden)", keywords: "wlan wireless ssid hidden invisible other network join add", icon: "󰖪" },
        { page: "network", target: "wifi:join-login", label: "Wi-Fi with a login (Enterprise)", desc: "Join a school or work Wi-Fi with username and password (WPA-Enterprise, 802.1X)", keywords: "enterprise wifi wpa enterprise wpa2 802.1x 8021x eap peap ttls eduroam login username school university work radius certificate", icon: "󰍂" },
        { page: "network", target: "vpn", label: "VPN", desc: "Tailscale, NetBird, VPN and WireGuard profiles", keywords: "vpn tailscale netbird wireguard openvpn tunnel", icon: "󰖂" },
        { page: "network", target: "vpn", label: "Split DNS", desc: "Send some domains to a VPN's DNS server: open the profile", keywords: "split dns vpn dns routing domain per-domain dns wireguard resolver tunnel", icon: "󰇖" },
        { page: "network", target: "overview", label: "Wi-Fi off while wired", desc: "Switch Wi-Fi off while a cable or the dock is connected", keywords: "wifi wlan ethernet cable dock lan auto", icon: "󰈀" },
        { page: "desktopWidgets", label: "Desktop widgets", desc: "Clock, calendar, media player, stats on the wallpaper", keywords: "widget desktop wallpaper background rainmeter conky clock calendar music player stats", icon: "󰕮" },
        { page: "desktopWidgets", label: "Edit desktop widgets live", desc: "Drag, rotate, resize on the desktop", keywords: "widget move rotate resize place position live editor", icon: "󰏫" },
        { page: "desktopWidgets", label: "Desktop widgets on all monitors", desc: "Which monitors show the widgets", keywords: "widget monitor display screen all every", icon: "󰍹" },
        { page: "pets", label: "Pets on the bar: cat, dog, bunny, hamster, dino", desc: "Which pixel pets live on the bar (off until switched on)", keywords: "pet pets cat dog bunny rabbit hamster dino dinosaur animal kitten puppy pixel desktop bar mascot neko enable", icon: "󰄛" },
        { page: "pets", label: "Pets: coat colours", desc: "Orange, grey, black, white … per animal", keywords: "pet pets coat colour color fur variant orange grey gray black white brown shiba husky siamese", icon: "󰏘" },
        { page: "pets", label: "Pets: on the bar or at the bottom of the screen", desc: "Where the pets live, on which monitors, how big", keywords: "pet pets bar place position monitor display screen size scale layer top bottom windows", icon: "󰍹" },
        { page: "pets", label: "Pets fall asleep after", desc: "Minutes without input until the pets sleep", keywords: "pet pets idle sleep away zzz minutes", icon: "󰒲" },
        { page: "pets", label: "Pets travel between screens", desc: "A pet hops to another monitor through a green portal", keywords: "pet pets portal travel jump hop screen monitor other green teleport", icon: "󰍹" },
        { page: "pets", label: "Pets look up at notifications", desc: "React to a new mail or notification", keywords: "pet pets notification mail react alert", icon: "󰂚" },
        { page: "pets", label: "Offline game", desc: "A runner game in the control center while nothing is connected", keywords: "game offline no internet network wifi runner jump play score dino", icon: "󰊴" },
        { page: "lockscreen", label: "Notifications on the lockscreen", desc: "With text, private (app and count) or off", keywords: "lock screen notification private privacy hide content messages", icon: "󰂚" },
        { page: "lockscreen", label: "Show on the lockscreen", desc: "Media player, seconds, date, devices, batteries, power buttons, blur", keywords: "lock screen media player music controls clock seconds date bluetooth battery power shutdown reboot suspend blur avatar picture locked since hint", icon: "󰈈" },
        { page: "greeter", label: "Login screen", desc: "Greeter before login (greetd): installed, theme copy up to date", keywords: "greeter greetd login logon display manager sddm gdm boot sign in", icon: "󰍂" },
        { page: "greeter", label: "Login screen follows the lockscreen", desc: "Same clock, hint, picture, power buttons, blur and monitor", keywords: "greeter login same lockscreen look clock seconds date blur power buttons monitor", icon: "󰍂" },
        { page: "greeter", label: "Session at login", desc: "Default session and the session picker (niri, Hyprland)", keywords: "greeter login session niri hyprland wayland desktop default picker", icon: "󰍹" },
        { page: "greeter", label: "Default user at login", desc: "Who's picked on the login screen, user picker", keywords: "greeter login user account default picker", icon: "󰀄" },
        { page: "greeter", label: "Logging in: login screen or autologin", desc: "Password on the login screen, or greetd autologin at boot + lockscreen", keywords: "greeter greetd login autologin auto-login lockscreen boot password switch mode vnc", icon: "󰍂" },
        { page: "greeter", label: "Install / update the login screen", desc: "Run greeter/install.sh (pkexec) or copy the command", keywords: "greeter greetd login install update sudo pkexec command copy older version", icon: "󰚰" },
        { page: "greeter", label: "Update the login screen's theme", desc: "Copy colors, wallpaper and fonts to /var/lib/quickshell-greeter", keywords: "greeter login theme wallpaper colors sync copy update", icon: "󰑐" },
        { page: "lockscreen", label: "Lockscreen monitor", desc: "Show the lockscreen on one monitor, the others blurred", keywords: "lock screen monitor display dock external laptop primary", icon: "󰌾" },
        { page: "profile", label: "Profile picture", desc: "Shown on the dashboard and lockscreen", keywords: "avatar photo image face", icon: "󰀄" },
        { page: "profile", label: "Display name", keywords: "username greeting hello name", icon: "󰀄" },
        { page: "network", target: "overview", label: "Network overview", desc: "The network you are on, and where each network setting lives", keywords: "current connected network status where find start", icon: "󰋜" },
        { page: "network", target: "interfaces", label: "Devices", desc: "Network interfaces: state, addresses, MAC", keywords: "interfaces interface ethernet wifi adapter nic ip address mac eno wlan cable", icon: "󰈀" },
        { page: "network", target: "interfaces", label: "DHCP or static IP", desc: "Switch an interface between DHCP and a fixed address", keywords: "static ip manual fixed address gateway", icon: "󰩟" },
        { page: "network", target: "interfaces", label: "DHCP lease", desc: "Server, lease time, renew", keywords: "renew expiry lease server", icon: "󰑓" },
        { page: "network", target: "interfaces", label: "Search domain", desc: "Where it comes from (by hand or DHCP)", keywords: "domain suffix dns search", icon: "󰇖" },
        { page: "network", target: "interfaces", label: "Hide virtual interfaces", desc: "Docker, bridges, VMware, …", keywords: "docker veth bridge vmware virtualbox hidden", icon: "󰈉" },
        { page: "network", target: "overview", label: "Safe apply", desc: "Revert network changes after 20s unless kept", keywords: "revert rollback undo countdown", icon: "󰕌" },
        { page: "network", target: "overview", label: "Wi-Fi on / off", keywords: "wireless radio airplane", icon: "󰖩" },
        { page: "network", target: "profiles", label: "Network profiles", desc: "Saved connections", keywords: "connections nmcli networkmanager", icon: "󰒓" },
        { page: "network", target: "profiles:new", label: "New network profile", keywords: "create add ethernet wifi bridge bond vlan wireguard", icon: "󰐕" },
        { page: "network", target: "profiles", label: "Import a VPN", desc: "OpenVPN or WireGuard file", keywords: "ovpn wireguard openvpn conf", icon: "󰒃" },
        { page: "network", target: "profiles", label: "Wi-Fi password", desc: "Open a Wi-Fi profile → Wi-Fi tab", keywords: "psk security wpa wpa2 wpa3 key", icon: "󰌾" },
        { page: "network", target: "profiles", label: "MTU / MAC address", desc: "Open a profile → its link tab", keywords: "jumbo frames clone spoof random mac", icon: "󰈀" },
        { page: "network", target: "profiles", label: "Static routes", desc: "Open a profile → IPv4 / IPv6 tab", keywords: "route gateway metric", icon: "󰑪" },
        { page: "network", target: "profiles", label: "DHCP server (sharing)", desc: "Profile → IPv4 → Shared", keywords: "share hotspot dnsmasq nat", icon: "󰒍" },
        { page: "network", target: "dns", label: "Encrypted DNS", desc: "Hide DNS lookups from a network: per network, through a local proxy (DNS over HTTPS) or DNS over TLS", keywords: "encrypted dns secure private dns over https doh dns over tls dot dnscrypt dnscrypt-proxy proxy cloudflare quad9 dns blocked on this network block censor school resolver", icon: "󰌾" },
        { page: "network", target: "dns", label: "DNS blocked on this network?", desc: "Check what a network lets through: unencrypted DNS, DNS over HTTPS, DNS over TLS", keywords: "check this network dns blocked block filter rewritten diagnose test doh dot port 853 vpn does not connect name not found", icon: "󰓙" },
        { page: "network", target: "dns", label: "Global DNS", desc: "Override DNS for every network", keywords: "cloudflare quad9 google adguard 1.1.1.1 8.8.8.8 nameserver", icon: "󰇖" },
        { page: "network", target: "dns", label: "DNS lookup test", keywords: "nslookup dig resolve query test", icon: "󰍉" },
        { page: "network", target: "dns", label: "Flush DNS cache", keywords: "clear cache resolvectl", icon: "󰃢" },
        { page: "network", target: "dns", label: "Hostname", desc: "This computer's name on the network", keywords: "computer name host", icon: "󰒋" },
        { page: "network", target: "advanced", label: "Advanced network settings", desc: "The NetworkManager connection editor, every property of a connection", keywords: "nm-connection-editor networkmanager all settings expert raw property", icon: "󰒓" },
        { page: "network", target: "hosts", label: "Hosts file", desc: "Remap a name to an IP on this computer", keywords: "etc hosts redirect remap block domain", icon: "󰒋" },
        { page: "monitors", label: "Resolution & refresh rate", keywords: "hz mode screen display", icon: "󰍹" },
        { page: "monitors", label: "Scale & rotation", keywords: "hidpi zoom portrait transform", icon: "󰍹" },
        { page: "monitors", label: "Arrange monitors", keywords: "position layout drag left right primary", icon: "󰍹" },
        { page: "monitors", label: "Variable refresh rate", keywords: "vrr freesync gsync adaptive sync", icon: "󰍹" },
        { page: "layouts", target: "bar", label: "Bar layout", desc: "Which modules sit where on the bar, per monitor", keywords: "modules widgets order arrange", icon: "󰕮" },
        { page: "layouts", target: "dashboard", label: "Dashboard layout", desc: "Which cards the dashboard shows, in which column", keywords: "cards columns order hide", icon: "󰕰" },
        { page: "layouts", target: "cc", label: "Control center layout", desc: "Order of its cards, which button sits in which card, own cards", keywords: "notification center cards tiles buttons order", icon: "󰂚" },
        { page: "layouts", target: "bar", label: "Add a module to the bar", desc: "CPU, GPU, memory, temperatures, …", keywords: "widget show cpu gpu ram memory temperature stats", icon: "󰐕" },
        { page: "layouts", target: "bar", label: "Move bar modules", desc: "Drag between left, centre and right", keywords: "order arrange reorder position", icon: "󰕮" },
        { page: "layouts", target: "bar", label: "Per-monitor bar layout", keywords: "monitor screen output different", icon: "󰍹" },
        { page: "layouts", target: "bar", label: "Edit the bar live", desc: "Long-press an empty spot of the bar", keywords: "wiggle jiggle drag move icons", icon: "󰏫" },
        { page: "layouts", target: "dashboard", label: "Edit the dashboard live", desc: "Long-press an empty spot of the dashboard", keywords: "wiggle jiggle drag move cards", icon: "󰏫" },
        { page: "layouts", target: "cc", label: "New control center card", desc: "An own card with tiles of your choice", keywords: "create add custom card tile button", icon: "󰐕" },
        { page: "servers", label: "Automatic server scans", desc: "At start and every few hours, this device only", keywords: "servers scan interval hours laptop homelab", icon: "󰑓" },
        { page: "servers", label: "Server update notifications", desc: "Security updates, reboot needed, update finished", keywords: "servers critical security notify reboot", icon: "󰂚" },
        { page: "servers", label: "Server update defaults", desc: "What gets updated per server, the Update button", keywords: "servers update default choose select per server security packages containers skip", icon: "󰒆" },
        { page: "servers", label: "Proxmox snapshots before updates", desc: "On or off (and per update)", keywords: "servers pve proxmox snapshot rollback vm lxc", icon: "󰆓" },
        { page: "servers", label: "Export / import servers", desc: "Move the server list to another device", keywords: "servers backup transfer device laptop json", icon: "󰈝" },
        { page: "servers", label: "One changing task per server", desc: "A reboot clicked during an update waits until the update has finished", keywords: "servers task wait reboot update same server lock busy stuck when nobody decides", icon: "󰒓" },
        { page: "servers", label: "Servers at once", desc: "No limit: every server of a wave starts at once", keywords: "servers parallel limit cap max concurrent together wave group at once", icon: "󰒓" },
        { page: "connections", label: "New SSH / RDP / VNC connection", keywords: "add remote desktop server", icon: "󰐕" },
        { page: "connections", label: "Import connections", desc: "From your scripts and ~/.ssh/config", keywords: "rdp scripts ssh config import", icon: "󰋺" },
        { page: "connections", label: "RDP password in keyring", keywords: "secret-tool password store remote desktop", icon: "󰌋" },
        { page: "connections", label: "Smartcards for RDP", desc: "Pass a card into the session or log in with it and its PIN",
          keywords: "smartcard smart card yubikey piv pin pcscd ccid opensc certificate remote desktop", icon: "󰌋" },
        { page: "dotfiles", label: "Copy config into the dotfiles repo", desc: "push.sh", keywords: "push backup save rsync", icon: "󰕒" },
        { page: "dotfiles", label: "Pull dotfiles", desc: "pull.sh + update.sh", keywords: "pull update git sync", icon: "󰇚" },
        { page: "dotfiles", label: "What differs from the repo", desc: "check.sh", keywords: "diff check changes compare", icon: "󰦒" },
        { page: "notifications", label: "Do not disturb", desc: "Also a schedule, e.g. 22:00 → 07:00", keywords: "dnd quiet mute silence night", icon: "󰂛" },
        { page: "notifications", label: "Server updates at boot", desc: "A summary of what your servers have waiting, once after login", keywords: "servers homelab updates startup login boot notify summary", icon: "󰒋" },
        { page: "notifications", label: "Notification position", keywords: "popup corner top bottom left right", icon: "󰂚" },
        { page: "notifications", label: "Mute an app's notifications", keywords: "rule silent hide block app", icon: "󰂭" },
        { page: "notifications", label: "Send a test notification", keywords: "test try notify-send", icon: "󰂚" },
        { page: "theme", label: "Light mode", desc: "pywal light scheme from the wallpaper", keywords: "light dark mode bright", icon: "󰖨" },
        { page: "panelEditor", label: "Bar position (top, bottom, left, right)", desc: "Which screen edge the bar is on; popups come out of it", keywords: "bar position edge bottom top left right side vertical move dock", icon: "󰍜" },
        { page: "panelEditor", label: "Bar thickness", desc: "Its buttons grow with it", keywords: "bar height thickness size bigger smaller", icon: "󰍜" },
        { page: "panelEditor", label: "Launcher from the bar or the screen edge", keywords: "launcher position from bar edge top bottom attach", icon: "󰀻" },
        { page: "panelEditor", label: "Dashboard size", desc: "Width and height of the dashboard", keywords: "dashboard resize width height bigger smaller", icon: "󰕮" },
        { page: "panelEditor", label: "Control center width", desc: "And the notification center's height", keywords: "control center notification center resize width height", icon: "󰒓" },
        { page: "panelEditor", label: "Launcher size per view", desc: "Apps, clipboard, connections, wallpapers, keybinds", keywords: "launcher resize width height apps clipboard wallpapers keybinds connections", icon: "󰀻" },
        { page: "theme", label: "Light / dark from the wallpaper", desc: "Bright wallpaper → light mode, dark wallpaper → dark mode", keywords: "auto automatic light dark mode wallpaper brightness follow switch", icon: "󰸉" },
        { page: "theme", label: "Save the current colors", keywords: "save theme scheme palette", icon: "󰆓" },
        { page: "icons", label: "Colored icons", desc: "Trash red, archive blue, star yellow, junk orange — each on / off", keywords: "icon color colour colored tint red blue yellow orange delete trash archive star junk spam", icon: "󰏘" },
        { page: "theme", label: "pywal built-in themes", keywords: "base16 gruvbox nord dracula solarized monokai", icon: "󰏘" },
        { page: "audio", label: "Default audio output", keywords: "speaker headphones sink default device", icon: "󰓃" },
        { page: "audio", label: "Microphone", keywords: "mic input source", icon: "󰍬" },
        { page: "audio", label: "Rename or hide an audio device", keywords: "alias name hide hdmi", icon: "󰏫" },
        { page: "audio", label: "Sound card profile", keywords: "hdmi surround 5.1 stereo off profile", icon: "󰓃" },
        { page: "audio", label: "Volume above 100%", keywords: "boost max volume step scroll", icon: "󰕾" },
        { page: "media", label: "Discover media players on this device", desc: "Feishin and other MPRIS players for the bar and dashboard", keywords: "local mpris feishin player discovery music", icon: "󰌢" },
        { page: "media", label: "Jellyfin server and login", desc: "Remote sessions, e.g. what your phone plays", keywords: "jellyfin server url login logout account token remote phone finamp", icon: "󰄜" },
        { page: "media", label: "Local only / remote only / both", desc: "Which sessions the media panel shows", keywords: "mode local remote combined filter sources", icon: "󰕮" },
        { page: "media", label: "Select a media session", desc: "Which player the bar and dashboard control", keywords: "select switch source session device phone player", icon: "󰐊" },
        { page: "media", label: "Preferred media player", keywords: "prefer default player feishin", icon: "󰝚" },
        { page: "media", label: "mediasync diagnostics", desc: "Bridge status, keyring, providers, log", keywords: "mediasync bridge daemon service status diagnostics debug log socket keyring", icon: "󰛳" },
        { page: "bluetooth", label: "Bluetooth visible to other devices", keywords: "discoverable pairable visible", icon: "󰂯" },
        { page: "bluetooth", label: "Forget a Bluetooth device", keywords: "unpair remove forget trust block rename", icon: "󰂲" },
        { page: "defaultapps", label: "Default web browser", keywords: "browser firefox zen chrome links", icon: "󰖟" },
        { page: "defaultapps", label: "Default file manager", keywords: "nautilus thunar folders files quickshell", icon: "󰉋" },
        { page: "defaultapps", label: "Open PDFs / images / videos with", keywords: "pdf image video music player viewer", icon: "󰀻" },
        { page: "clipboard", label: "Pause clipboard history", keywords: "stop clipboard record private", icon: "󰏤" },
        { page: "clipboard", label: "Clear clipboard history", keywords: "wipe delete clipboard", icon: "󰃢" },
        { page: "clipboard", label: "Passwords in the clipboard", keywords: "keepassxc password secret sensitive", icon: "󰌾" },
        { page: "diagnostics", label: "Connectivity", desc: "Online / limited / captive portal, router and internet latency, DNS", keywords: "online offline internet captive portal hotel login limited dns gateway router latency", icon: "󰖟" },
        { page: "diagnostics", label: "Ping a host", keywords: "ping latency reachable", icon: "󰛳" },
        { page: "diagnostics", label: "Traceroute", keywords: "route hops path", icon: "󰑪" },
        { page: "diagnostics", label: "Check if a port is open", keywords: "port nc netcat firewall", icon: "󰒍" },
        { page: "diagnostics", label: "Internet speed test", keywords: "speedtest bandwidth download upload", icon: "󰓅" },
        { page: "keys", label: "Copy my SSH public key", keywords: "ssh pub key github authorized_keys", icon: "󰆏" },
        { page: "keys", label: "Remove a changed host key", keywords: "known_hosts host identification changed ssh-keygen -R", icon: "󰣀" },
        { page: "keys", label: "New SSH key", keywords: "ssh-keygen generate ed25519", icon: "󰐕" },
        { page: "keys", label: "GPG keys", keywords: "gpg pgp sign expire", icon: "󰌆" },
        { page: "errorlog", label: "Mark errors as seen", desc: "The Maintenance tile then only counts new ones", keywords: "error log acknowledge dismiss clear warning seen journal", icon: "󰄬" },
        { page: "yubikey", label: "Set up YubiKey login", desc: "FIDO2 (touch) or OTP, in a terminal", keywords: "yubikey setup fido2 u2f otp pam login sudo unlock touch", icon: "󰌋" },
        { page: "yubikey", label: "Add another YubiKey", desc: "A spare key for the same login", keywords: "yubikey second spare backup key add link", icon: "󰌋" },
        { page: "yubikey", label: "Turn off YubiKey login", desc: "Back to password only", keywords: "yubikey disable remove password only restore backup pam", icon: "󰌋" },
        { page: "updates", label: "Check for updates", keywords: "pacman yay aur upgrade", icon: "󰚰" },
        { page: "updates", label: ".pacnew files", desc: "Remove all, use the new one, or merge", keywords: "pacdiff pacnew pacsave etc config merge remove delete overwrite", icon: "󰈙" },
        { page: "profiles", label: "Save settings as a profile", keywords: "profile preset snapshot", icon: "󰆓" },
        { page: "profiles", label: "Switch settings profile", desc: "Or the icons at the bottom of the sidebar", keywords: "profile switch apply work gaming", icon: "󰆓" },
        { page: "profiles", label: "Export profiles", desc: "One or all, into one file", keywords: "profile export backup share save file", icon: "󰈝" },
        { page: "profiles", label: "Import profiles", desc: "One or more files", keywords: "profile import restore load file", icon: "󰋺" },
        { page: "profiles", label: "Profile icon", desc: "Shown in the switcher at the bottom of the sidebar", keywords: "profile icon glyph symbol", icon: "󰆓" },
        { page: "cleanup", target: "space", label: "Free up disk space", keywords: "clean cache full disk space", icon: "󰃢" },
        { page: "cleanup", target: "space", label: "Remove orphan packages", keywords: "orphans pacman -Qdt unused dependencies", icon: "󰏗" },
        { page: "cleanup", target: "space", label: "Empty the trash", keywords: "trash bin empty", icon: "󰩹" },
        { page: "cleanup", target: "packages", label: "Unused programs", desc: "Installed apps you haven't run in a while", keywords: "unused packages remove uninstall old", icon: "󰒡" },
        { page: "cleanup", target: "packages", label: "Biggest packages", keywords: "large packages size installed", icon: "󰏗" },
        { page: "cleanup", target: "packages", label: "Recently installed / updated packages", keywords: "pacman log history new removed", icon: "󰋚" },
        { page: "services", label: "Restart all failed services", desc: "One password prompt for the system ones", keywords: "systemd systemctl failed units restart all", icon: "󰜉" },
        { page: "services", label: "Notify when a service fails", desc: "At login and when one fails later, with a Restart all button", keywords: "systemd failed units notification alert boot startup", icon: "󰂚" },
        { page: "maintenance", label: "What needs attention", desc: "Status of every maintenance tool", keywords: "overview status check problems", icon: "󰖷" },
        { page: "diskusage", label: "Biggest files", keywords: "large files big", icon: "󰈔" },
        { page: "mirrors", label: "Refresh pacman mirrors", keywords: "reflector mirrorlist slow downloads", icon: "󰒍" },
        { page: "keybinds", target: "new", label: "New keybind", keywords: "add create shortcut hotkey", icon: "󰐕" },
        { page: "keybinds", label: "Record keys", desc: "Press a combo to find or create a keybind", keywords: "record capture press", icon: "󰌌" },
        { page: "keybinds", label: "Disable a keybind", keywords: "remove unbind turn off", icon: "󰂭" },
        { page: "autostart", label: "Start a program at login", keywords: "autostart startup boot exec launch", icon: "󰐊" },
        { page: "syntax", label: "Config syntax templates", keywords: "words templates kdl lua option paths rename", icon: "󰅩" },
        { page: "import", label: "Import custom config", keywords: "custom.kdl custom.lua per-device", icon: "󰋺" },
        { action: "export", label: "Export settings", desc: "Save settings (and, if picked, the monitors and accounts) to a file", keywords: "backup save json transfer accounts monitors", icon: "󰈝" },
        { action: "import", label: "Import settings", desc: "Load settings from a file", keywords: "restore load json transfer", icon: "󰋺" }
    ]

    // everything search can find (rebuilt when the pages / binds / profiles change, not per key)
    readonly property var searchIndex: {
        const out = []
        for (const p of visiblePages) {
            if (p.id === "home") continue
            const where = p.parent ? pages.find(x => x.id === p.parent)?.title ?? p.group : p.group
            out.push({ kind: "page", pageId: p.id, label: p.title, desc: p.desc ?? "", keywords: (p.keywords ?? "") + " page",
                       page: where, crumb: where, icon: p.icon, boost: 3 })
            for (const s of p.sections ?? []) for (const i of s.items) {
                const sp = fullSpec(p.store, i)
                if (sp.type === "button") continue
                out.push({ kind: "setting", pageId: p.id, store: p.store, key: i.key, spec: sp, label: sp.label,
                           desc: sp.desc ?? "", keywords: sp.keywords ?? "", section: s.title, page: p.title,
                           crumb: p.title + "  ›  " + s.title, icon: p.icon,
                           parentOn: i.dependsOn === undefined || !!valueOf(p.store, i.dependsOn) })
            }
        }
        for (const pl of places) {
            const p = pl.page ? visiblePages.find(x => x.id === pl.page) : null
            if (pl.page && !p) continue
            out.push(Object.assign({ kind: pl.action ? "action" : "place", pageId: pl.page ?? "", page: p?.title ?? "Settings",
                                     crumb: p ? p.title : "Settings", boost: 1 }, pl))
        }
        for (const r of Keybinds.binds)
            out.push({ kind: "keybind", pageId: "keybinds", label: r.desc, desc: r.category,
                       keywords: "keybind " + r.combos.map(c => c.map(k => Keybinds.keyLabel(k)).join(" ") + " " + c.join(" ")).join(" "),
                       page: "Keybinds", crumb: "Keybinds", icon: "󰌌", keys: r.combos[0], bind: r.items[0], boost: -1 })
        for (const c of Network.connections) if (c.type !== "loopback")
            out.push({ kind: "profile", pageId: "network", target: "profile:" + c.uuid, label: c.name,
                       desc: Network.typeLabel(c.type) + (c.active ? "  ·  active on " + c.device : ""),
                       keywords: "network profile connection " + c.type + " " + c.device, page: "Network",
                       crumb: "Network  ›  Profiles", icon: Network.typeIcon(c.type) })
        for (const a of Settings.autostart.items ?? [])
            out.push({ kind: "place", pageId: "autostart", label: a.name, desc: a.cmd, keywords: "autostart startup login",
                       page: "Autostart", crumb: "Autostart", icon: "󰐊" })
        return out
    }
    readonly property var searchVocabulary: SI.vocabularyOf(searchIndex)

    // niri / hyprland stores: their settings service
    function isWm(store) { return store === "niri" || store === "hyprland" }
    function wmFor(store) { return store === "hyprland" ? HyprSettings : NiriSettings }

    function fullSpec(store, item) {
        return isWm(store) ? Object.assign({}, wmFor(store).spec(item.key), item) : item
    }

    // current value of a setting in any store (for dependsOn)
    function valueOf(store, key) {
        if (isWm(store)) return wmFor(store).value(key)
        if (store !== "properties") {
            const v = Settings[store]?.[key]
            if (v !== undefined) return v
            const p = pages.find(p => p.store === store)
            for (const s of p.sections) for (const i of s.items) if (i.key === key) return i.def
            return undefined
        }
        return Properties[key]
    }

    function pageKeys(page) {
        const keys = []
        for (const s of page.sections ?? [])
            for (const i of s.items) keys.push(i.key)
        return keys
    }

    // settings profiles (and their IPC) are checked like an import, also while
    // the window was never opened: an invisible checker that exists from the start
    SettingsTransfer {
        id: profileChecker
        visible: false
        pages: root.pages
        Component.onCompleted: {
            SettingsProfiles.validator = s => profileChecker.validate(s, {})
            Health.exportCheck = () => profileChecker.checkCurrent()
        }
    }

    LazyLoader {
        active: root.open

        FloatingWindow {
            id: win
            title: NiriSettings.windowTitle
            implicitWidth: 980
            implicitHeight: 680
            minimumSize: Qt.size(760, 460)
            color: "transparent"
            visible: true
            // closed by niri (Mod+C) → unload
            onVisibleChanged: if (!visible) root.open = false

            property string query: ""
            readonly property string pageId: root.pageId
            readonly property var page: root.visiblePages.find(p => p.id === pageId) ?? root.visiblePages[0]
            readonly property var hub: page.parent ? root.visiblePages.find(p => p.id === page.parent) ?? null : null

            // sidebar groups (Shell, System, …) fold like folders: closed when the
            // window opens, except the open page's group, which opens by itself
            property var openGroups: ({})
            function groupOf(p) {
                if (!p) return ""
                const top = p.parent ? root.visiblePages.find(x => x.id === p.parent) : null
                return top?.group ?? p.group ?? ""
            }
            function setGroupOpen(g, on) {
                if (!g || (openGroups[g] === true) === on) return
                const m = Object.assign({}, openGroups); m[g] = on; openGroups = m
            }
            onPageChanged: setGroupOpen(groupOf(page), true)

            // the page's sections (search shows SearchResults instead)
            readonly property var sections: query.trim() !== "" ? []
                : (page.sections ?? []).map(s => ({ title: s.title, store: page.store, items: s.items }))

            // ranked search results (SettingsSearch.js)
            property int selected: 0
            readonly property var results: {
                const q = query.trim()
                if (q === "") return []
                const toks = SI.tokens(q)
                return root.searchIndex.map((e, i) => ({ entry: e, score: SI.score(e, q, toks), i: i }))
                    .filter(r => r.score > 0)
                    .sort((a, b) => b.score - a.score || a.i - b.i)
                    .slice(0, 60)
            }
            readonly property string suggestion: query.trim() !== "" && results.length === 0 ? SI.suggest(query, root.searchVocabulary) : ""
            onQueryChanged: { selected = 0; flick.contentY = 0 }

            // go to a result
            function openEntry(e) {
                if (!e) return
                if (e.kind === "action") {
                    if (e.action === "export") exportDialog.start()
                    else transfer.importSettings()
                    searchField.text = ""
                    return
                }
                if (e.kind === "keybind" && e.bind) root.pendingKeybind = Keybinds.normKeys(e.bind.keys)
                if (e.target) root.pendingAnchor = e.target
                if (e.kind === "setting") root.flashKey = e.store + "." + e.key
                if (e.pageId) root.pageId = e.pageId
                searchField.text = ""
                if (e.kind !== "setting") flick.contentY = 0
            }

            // Ctrl+F or / : search
            Shortcut {
                sequences: [StandardKey.Find, "/"]
                onActivated: { searchField.forceActiveFocus(); searchField.selectAll() }
            }

            Component.onCompleted: { Compositor.settings.refresh(); Network.refresh() }

            // Ctrl +/−/0, Ctrl + wheel: the whole window bigger or smaller (AppZoom)
            ZoomArea {
                id: zoomArea
                app: "settings"
                anchors.fill: parent
                Rectangle {
                    id: bg
                    anchors.fill: parent
                    radius: Compositor.appRadius / zoomArea.zoom          // same corners as the compositor's windows
                    color: Colors.alpha(Colors.background, 0.86)
                    // no own border: the compositor draws the window's border (one inside got clipped at the corners)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.space.s14
                        spacing: Tokens.space.s14

                        // ── Sidebar ───────────────────────────────────────────────
                        Rectangle {
                            Layout.preferredWidth: 230
                            Layout.fillHeight: true
                            radius: Math.max(6, Compositor.appRadius - 2)
                            color: Colors.card
                            border.width: Properties.panelBorderWidth
                            border.color: Properties.cardBorder

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Tokens.space.s12
                                spacing: Tokens.space.s6

                                // title, also the drag handle for the window
                                AppTitle {
                                    icon: "󰒓"
                                    title: "Settings"
                                    IconButton {
                                        icon: "󰈝"
                                        tooltip: "Export settings to a file (pick what goes in: settings, monitors, accounts)"
                                        interactive: transfer.mode !== "busy"
                                        onClicked: exportDialog.start()
                                    }
                                    IconButton {
                                        icon: "󰋺"
                                        tooltip: "Import settings from a file"
                                        interactive: transfer.mode !== "busy"
                                        onClicked: transfer.importSettings()
                                    }
                                }

                                SearchField {
                                    id: searchField
                                    Layout.fillWidth: true
                                    Layout.bottomMargin: Tokens.space.s6
                                    implicitHeight: Properties.buttonHeight + 2
                                    placeholderText: "Search  (Ctrl+F)"
                                    onTextChanged: win.query = text.trim() === "" ? "" : text      // only spaces = no search (the page stays)
                                    Keys.onEscapePressed: { text = ""; focus = false }
                                    Keys.onDownPressed: win.selected = Math.min(win.results.length - 1, win.selected + 1)
                                    Keys.onUpPressed: win.selected = Math.max(0, win.selected - 1)
                                    Keys.onReturnPressed: win.openEntry(win.results[win.selected]?.entry)
                                    Keys.onEnterPressed: win.openEntry(win.results[win.selected]?.entry)
                                }

                                // the tabs scroll when the window is too short for all of them
                                Flickable {
                                    id: navFlick
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    // reach into the sidebar padding so the hover scale isn't clipped
                                    Layout.leftMargin: -4
                                    Layout.rightMargin: -4
                                    contentHeight: nav.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    SmoothWheel { flick: navFlick; step: 100 }

                                    // the open page's highlight: one, sliding from item to item (a small
                                    // squash on the way), like the mail / calendar settings. The NavItems
                                    // point it at themselves when they're selected.
                                    Rectangle {
                                        id: navGlow
                                        property Item target: null
                                        // (not while its group is folded away)
                                        readonly property bool on: target !== null && target.selected && target.visible && (target.groupOpen ?? true)
                                        // where the target sits: its x / y and every parent's up to the list, so
                                        // it follows each layout change (sub-pages folding, the list rebuilt);
                                        // transforms left out (a sub-page's fold-in shift)
                                        readonly property point at: {
                                            let x = 0, y = 0
                                            for (let it = target; it && it !== navFlick.contentItem; it = it.parent) { x += it.x; y += it.y }
                                            return Qt.point(x, y)
                                        }
                                        x: at.x
                                        y: at.y
                                        width: target?.width ?? 0
                                        height: target?.height ?? 0
                                        radius: Tokens.radius.lg
                                        border.width: sface1.on ? 0 : (1.5)
                                        border.color: Colors.line(0.24)
                                        gradient: ButtonGradient { hovered: true; clear: sface1.on }
                                        // the theme's button frame (ORV ticks, Cyberpunk chamfer, Bleach lean); nothing with Blur
                                        ButtonFace { id: sface1; hovered: true }
                                        opacity: on ? 1 : 0
                                        scale: travel.running ? 0.97 : 1
                                        onTargetChanged: if (opacity > 0) travel.restart()
                                        Timer { id: travel; interval: Anim.normal }   // the squash while the highlight travels
                                        readonly property bool slides: opacity > 0
                                        Behavior on x { enabled: navGlow.slides; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                        Behavior on y { enabled: navGlow.slides; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                        Behavior on width { enabled: navGlow.slides; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                        Behavior on height { enabled: navGlow.slides; NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                        // gone at once when its group folds (fades in as before)
                                        Behavior on opacity { NumberAnimation { duration: navGlow.on ? Anim.normal : 0 } }
                                        Behavior on scale { NumberAnimation { duration: Anim.normal; easing.type: Anim.standard } }
                                    }

                                    ColumnLayout {
                                        id: nav
                                        x: 4
                                        width: navFlick.width - 8
                                        spacing: Tokens.space.s6

                                        Repeater {
                                            // Maintenance tools sit under the Maintenance overview (System), profiles at the bottom
                                            model: ["Shell", "System", "Apps", root.wmGroup, "Developer"]   // Developer: config syntax / import, last
                                            ColumnLayout {
                                                id: group
                                                required property string modelData
                                                Layout.fillWidth: true
                                                spacing: 3

                                                readonly property bool open: win.openGroups[modelData] === true
                                                readonly property var groupPages: root.visiblePages.filter(p => p.group === group.modelData && !p.parent && p.nav !== false)

                                                // the group's title: click folds its pages in / out
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.topMargin: Tokens.space.s2
                                                    implicitHeight: 28
                                                    radius: Tokens.radius.md
                                                    color: groupMouse.containsMouse ? Colors.fillHover : "transparent"
                                                    Behavior on color { ColorAnimation { duration: Anim.fast } }
                                                    Text {
                                                        anchors { left: parent.left; leftMargin: Tokens.space.s8; verticalCenter: parent.verticalCenter }
                                                        text: group.modelData.toUpperCase()
                                                        color: Colors.fade(group.open || groupMouse.containsMouse ? 0.6 : 0.4)
                                                        font.pixelSize: Tokens.font.micro
                                                        font.bold: true
                                                        font.letterSpacing: 1.2
                                                        font.family: Properties.fontFamily
                                                        Behavior on color { ColorAnimation { duration: Anim.fast } }
                                                    }
                                                    // how many pages are in it, while it's folded
                                                    Text {
                                                        anchors { right: groupChevron.left; rightMargin: Tokens.space.s6; verticalCenter: parent.verticalCenter }
                                                        visible: !group.open
                                                        text: group.groupPages.length
                                                        color: Colors.fade(0.3)
                                                        font.pixelSize: Tokens.font.micro
                                                        font.family: Properties.fontFamily
                                                    }
                                                    Chevron {
                                                        id: groupChevron
                                                        anchors { right: parent.right; rightMargin: Tokens.space.s8; verticalCenter: parent.verticalCenter }
                                                        open: group.open
                                                        font.pixelSize: Tokens.font.small
                                                        color: Colors.fade(groupMouse.containsMouse ? 0.6 : 0.4)
                                                    }
                                                    MouseArea {
                                                        id: groupMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.setGroupOpen(group.modelData, !group.open)
                                                    }
                                                    Accessible.role: Accessible.Button
                                                    Accessible.name: group.modelData + (group.open ? ", open" : ", folded")
                                                }

                                                // its pages: fold out like the sub-pages below
                                                Item {
                                                    Layout.fillWidth: true
                                                    implicitHeight: group.open ? groupCol.implicitHeight : 0
                                                    visible: implicitHeight > 0
                                                    clip: true
                                                    Behavior on implicitHeight { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                                ColumnLayout {
                                                    id: groupCol
                                                    width: parent.width
                                                    spacing: 3

                                                Repeater {
                                                    model: group.groupPages
                                                    ColumnLayout {
                                                        id: navEntry
                                                        required property var modelData
                                                        required property int index
                                                        // in one after another when the group folds out (like the sub-pages)
                                                        opacity: group.open ? 1 : 0
                                                        transform: Translate { x: group.open ? 0 : -10
                                                            Behavior on x { NumberAnimation { duration: Anim.ms(260 + navEntry.index * 30); easing.type: Anim.standard } } }
                                                        Behavior on opacity { NumberAnimation { duration: group.open ? Anim.ms(200 + navEntry.index * 30) : Anim.fast; easing.type: Anim.standard } }
                                                        readonly property var subs: root.subPagesOf(modelData.id)
                                                        // its sub-pages fold out while it or one of them is open
                                                        readonly property bool expanded: subs.length > 0 && win.query === ""
                                                            && (win.pageId === modelData.id || win.page.parent === modelData.id)
                                                        Layout.fillWidth: true
                                                        spacing: 3
                                                        NavItem {
                                                            id: hubItem
                                                            property bool groupOpen: group.open      // the highlight leaves as soon as it folds
                                                            Layout.fillWidth: true
                                                            slideHighlight: true
                                                            onSelectedChanged: if (selected) navGlow.target = hubItem
                                                            Component.onCompleted: if (selected) navGlow.target = hubItem
                                                            icon: navEntry.modelData.icon
                                                            label: navEntry.modelData.title
                                                            arrow: navEntry.subs.length > 0 ? (navEntry.expanded ? 1 : 0) : -1
                                                            selected: win.query === "" && (win.pageId === navEntry.modelData.id
                                                                || win.page.parent === navEntry.modelData.id && !win.page.subnav)
                                                            changes: navEntry.modelData.custom === "monitors" ? Object.keys(Settings.monitors).length : root.pageKeys(navEntry.modelData)
                                                                .filter(k => Settings[navEntry.modelData.store]?.[k] !== undefined).length
                                                            onClicked: { root.pageId = navEntry.modelData.id; flick.contentY = 0 }
                                                        }
                                                        // the sub-pages: fold out (height + one after another)
                                                        Item {
                                                            Layout.fillWidth: true
                                                            implicitHeight: navEntry.expanded ? subCol.implicitHeight : 0
                                                            visible: implicitHeight > 0
                                                            clip: true
                                                            Behavior on implicitHeight { NumberAnimation { duration: Anim.slow; easing.type: Anim.emphasized } }
                                                            // a thin line along them, left of their highlight
                                                            Rectangle { x: 6; y: 2; width: 1.5; height: parent.height - 4; radius: 1; color: Colors.fade(0.1) }
                                                            ColumnLayout {
                                                                id: subCol
                                                                x: 14
                                                                width: parent.width - 14
                                                                spacing: Tokens.space.s2
                                                                Repeater {
                                                                    model: navEntry.subs
                                                                    NavItem {
                                                                        id: subItem
                                                                        property bool groupOpen: group.open
                                                                        required property var modelData
                                                                        required property int index
                                                                        Layout.fillWidth: true
                                                                        implicitHeight: Properties.buttonHeight - 2
                                                                        small: true
                                                                        slideHighlight: true
                                                                        onSelectedChanged: if (selected) navGlow.target = subItem
                                                                        Component.onCompleted: if (selected) navGlow.target = subItem
                                                                        icon: modelData.icon
                                                                        tint: modelData.tint ?? ""
                                                                        label: modelData.title
                                                                        dim: !!modelData.action
                                                                        selected: win.query === "" && win.pageId === modelData.id
                                                                        onClicked: {
                                                                            if (modelData.action) { Panels.call(modelData.app, "addAccount"); return }
                                                                            root.pageId = modelData.id; flick.contentY = 0
                                                                        }
                                                                        // in one after another when they fold out
                                                                        opacity: navEntry.expanded ? 1 : 0
                                                                        transform: Translate { x: navEntry.expanded ? 0 : -10
                                                                            Behavior on x { NumberAnimation { duration: Anim.ms(260 + subItem.index * 30); easing.type: Anim.standard } } }
                                                                        Behavior on opacity { NumberAnimation { duration: Anim.ms(200 + subItem.index * 30); easing.type: Anim.standard } }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                }   // groupCol
                                                }   // the fold
                                            }
                                        }
                                    }
                                }

                                // settings profiles, like Zen's spaces
                                ProfileSwitcher {
                                    Layout.fillWidth: true
                                    onManage: { root.pageId = "profiles"; searchField.text = ""; flick.contentY = 0 }
                                    onFailed: root.pageId = "profiles"
                                }
                            }
                        }

                        // ── Content ───────────────────────────────────────────────
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: Tokens.space.s10

                            // header (drag handle too); taller when the description wraps (narrow window)
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: Math.max(56, headerRow.implicitHeight)

                                DragHandler {
                                    target: null
                                    onActiveChanged: if (active) bg.Window.window.startSystemMove()
                                }

                                RowLayout {
                                    id: headerRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: Tokens.space.s6
                                    spacing: Tokens.space.s8

                                    IconButton {
                                        // not for the apps' settings pages (Mail ›, Calendar ›): those switch in the sidebar
                                        visible: win.query === "" && win.hub !== null && !win.page.app
                                        icon: "󰁍"
                                        tooltip: "Back to " + (win.hub?.title ?? "")
                                        onClicked: { root.pageId = win.hub.id; flick.contentY = 0 }
                                    }

                                    // the texts fill the width (a layout is only as wide as its children let
                                    // it be): the buttons on the right stay at the right edge on every page
                                    ColumnLayout {
                                        id: titleBlock
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 0
                                        transform: Translate { id: titleShift }
                                        Text {
                                            visible: win.query === "" && win.hub !== null
                                            Layout.fillWidth: true
                                            text: (win.hub?.title ?? "") + "  ›"
                                            color: Colors.fade(0.45)
                                            font.pixelSize: Tokens.font.caption
                                            font.family: Properties.fontFamily
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: win.query !== "" ? "Search" : win.page.title
                                            color: Colors.ink
                                            font.pixelSize: Tokens.font.page
                                            font.bold: true
                                            font.family: Properties.fontFamily
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: win.query !== ""
                                                ? (win.results.length > 0 ? "Results for \"" + win.query.trim() + "\", best first" : "Nothing matches \"" + win.query.trim() + "\"")
                                                : win.page.desc
                                            color: Colors.fade(0.5)
                                            font.pixelSize: Tokens.font.small
                                            font.family: Properties.fontFamily
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    IconButton {
                                        visible: win.query === "" && !win.page.custom
                                        icon: "󰑓"
                                        tooltip: root.isWm(win.page.store) ? "Reset page to your " + Compositor.name + " config" : "Reset page to defaults"
                                        interactive: root.pageKeys(win.page)
                                            .some(k => Settings[win.page.store ?? "properties"]?.[k] !== undefined)
                                        onClicked: {
                                            for (const k of root.pageKeys(win.page)) {
                                                if (root.isWm(win.page.store)) root.wmFor(win.page.store).reset(k)
                                                else Settings.reset(win.page.store, k)
                                            }
                                        }
                                    }
                                    IconButton {
                                        icon: "󰅖"
                                        tooltip: "Close"
                                        onClicked: root.open = false
                                    }
                                }
                            }

                            // export / import result; an import waits here for confirmation
                            SettingsTransfer {
                                id: transfer
                                Layout.fillWidth: true
                                pages: root.pages
                            }

                            // compositor status: missing include / rejected config
                            Rectangle {
                                id: wmBanner
                                readonly property var svc: root.wmFor(win.page.store)
                                readonly property bool hypr: win.page.store === "hyprland"
                                Layout.fillWidth: true
                                visible: win.query === "" && root.isWm(win.page.store)
                                         && (!svc.included || svc.error !== "" || (hypr && !svc.available))
                                implicitHeight: banner.implicitHeight + 20
                                radius: Tokens.radius.card
                                color: Colors.alpha(Colors.danger, 0.12)
                                border.width: Properties.panelBorderWidth
                                border.color: Colors.alpha(Colors.danger, 0.35)

                                RowLayout {
                                    id: banner
                                    anchors.fill: parent
                                    anchors.margins: Tokens.space.s10
                                    anchors.leftMargin: Tokens.space.s14
                                    spacing: Tokens.space.s10
                                    Text {
                                        text: "󰀦"
                                        color: Colors.red
                                        font.pixelSize: Tokens.font.title
                                        font.family: Properties.fontFamily
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: wmBanner.hypr && !wmBanner.svc.available
                                            ? (wmBanner.svc.legacyConfig
                                                ? "Only Hyprland's Lua config (hyprland.lua, Hyprland 0.55+) is supported, this one is hyprland.conf."
                                                : "No Hyprland config found at " + wmBanner.svc.mainConfig)
                                            : !wmBanner.svc.included
                                            ? (wmBanner.hypr
                                                ? "Hyprland doesn't load the settings yet: " + wmBanner.svc.mainConfig
                                                  + " needs this as its last line\n" + wmBanner.svc.includeLine
                                                : "niri doesn't load the settings yet: " + wmBanner.svc.mainConfig
                                                  + " needs the line\n" + wmBanner.svc.includeLine)
                                            : Compositor.name + " rejected the change, nothing was written:\n" + wmBanner.svc.error
                                        color: Colors.ink
                                        font.pixelSize: Tokens.font.caption
                                        font.family: Properties.fontFamily
                                        wrapMode: Text.WordWrap
                                    }
                                    IconButton {
                                        visible: wmBanner.svc.included
                                        icon: "󰑓"
                                        tooltip: "Undo all " + Compositor.name + " changes"
                                        onClicked: wmBanner.svc.resetAll()
                                    }
                                }
                            }

                            // pages put bars here that must stay visible above the scrolling part: their
                            // tab bar (Network, Theme, Cleanup, Layouts), the open connection's header.
                            // A page takes it as `headerHost` and parents the bar there.
                            ColumnLayout {
                                id: headerArea
                                Layout.fillWidth: true
                                Layout.fillHeight: false
                                Layout.bottomMargin: children.length > 0 ? Tokens.space.s10 : 0
                                spacing: Tokens.space.s10
                            }

                            Flickable {
                                id: flick
                                // `pad` of room on every side: buttons grow on hover (up to
                                // ~5px per side) and got cut off at the clip edge. The
                                // flick reaches into the window padding by `pad` and the
                                // content is moved back in by it, so nothing shifts.
                                readonly property int pad: 8
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.leftMargin: -pad
                                Layout.rightMargin: -pad
                                Layout.topMargin: -pad
                                contentHeight: content.implicitHeight + pad * 2
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds

                                // same wheel scrolling as the calendar
                                SmoothWheel { flick: flick; step: 140 }

                                ColumnLayout {
                                    id: content
                                    x: flick.pad
                                    y: flick.pad
                                    width: flick.width - flick.pad * 2
                                    spacing: 18
                                    transform: Translate { id: contentShift }

                                    // another page: it comes in from where it is in the sidebar (a page
                                    // further down: from below, further up: from above), like the mail /
                                    // calendar settings; a page that isn't in the sidebar only fades in
                                    Connections {
                                        target: root
                                        function onPageIdChanged() {
                                            const i = root.navOrder.indexOf(root.pageId)
                                            contentIn.dir = contentIn.last < 0 || i < 0 || i === contentIn.last ? 0 : i > contentIn.last ? 1 : -1
                                            contentIn.last = i
                                            contentIn.restart()
                                        }
                                    }
                                    Component.onCompleted: contentIn.last = root.navOrder.indexOf(root.pageId)
                                    ParallelAnimation {
                                        id: contentIn
                                        property int dir: 0             // 1: from below, -1: from above, 0: only fades
                                        property int last: -1           // the page before, in the sidebar's order
                                        NumberAnimation { target: content; property: "opacity"; from: 0; to: 1; duration: Anim.medium; easing.type: Anim.standard }
                                        NumberAnimation { target: contentShift; property: "y"; from: contentIn.dir * 26; to: 0; duration: Anim.slow; easing.type: Anim.emphasized }
                                        NumberAnimation { target: titleBlock; property: "opacity"; from: 0; to: 1; duration: Anim.medium; easing.type: Anim.standard }
                                        NumberAnimation { target: titleShift; property: "x"; from: contentIn.dir === 0 ? 0 : 10; to: 0; duration: Anim.slow; easing.type: Anim.emphasized }
                                    }

                                    // a mail / calendar app settings page (the same pages as the app's settings dialog)
                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "appSettings" && win.page.app === "mail"
                                        visible: active
                                        sourceComponent: MailSettingsPages {
                                            page: win.page.sub ?? ""
                                            onEditAccount: a => Panels.call("mail", "editAccount", a.id)
                                            onTransfer: mode => Panels.call("mail", "transfer", mode)
                                            onOpenPage: id => { root.pageId = "mail/" + id; flick.contentY = 0 }
                                        }
                                    }
                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "appSettings" && win.page.app === "calendar"
                                        visible: active
                                        sourceComponent: CalendarSettingsPages {
                                            page: win.page.sub ?? ""
                                            onTransfer: mode => Panels.call("calendar", "transfer", mode)
                                        }
                                    }

                                    // every page from `customPages` (one file each, loaded when shown: a
                                    // mistake in one page only breaks that page, not the settings window)
                                    Loader {
                                        Layout.fillWidth: true
                                        readonly property string file: win.query === "" ? (root.customPages[win.page.custom] ?? "") : ""
                                        active: file !== ""
                                        visible: active
                                        source: file
                                        onLoaded: if (item && "headerHost" in item) item.headerHost = headerArea
                                    }


                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "keybinds"
                                        visible: active
                                        sourceComponent: KeybindsPage {
                                            focusKeys: root.pendingKeybind
                                            onFocusConsumed: root.pendingKeybind = ""
                                            anchor: root.pendingAnchor
                                            onAnchorConsumed: root.pendingAnchor = ""
                                        }
                                    }

                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "maintenance"
                                        visible: active
                                        sourceComponent: MaintenancePage {
                                            // its tools, plus pages whose state belongs to an overview of the system
                                            tools: root.visiblePages.filter(p => p.parent === "maintenance")
                                                .concat(["greeter", "lockscreen", "yubikey"].map(id => root.visiblePages.find(p => p.id === id)).filter(p => p))
                                            onOpenPage: id => { root.pageId = id; flick.contentY = 0 }
                                        }
                                    }
                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "cleanup"
                                        visible: active
                                        sourceComponent: CleanupPackagesPage {
                                            headerHost: headerArea
                                            anchor: root.pendingAnchor
                                            onAnchorConsumed: root.pendingAnchor = ""
                                        }
                                    }
                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "layouts"
                                        visible: active
                                        sourceComponent: LayoutsPage {
                                            headerHost: headerArea
                                            anchor: root.pendingAnchor
                                            onAnchorConsumed: root.pendingAnchor = ""
                                        }
                                    }


                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query === "" && win.page.custom === "network"
                                        visible: active
                                        sourceComponent: NetworkPage {
                                            footerHost: footerArea
                                            headerHost: headerArea
                                            onScrollToItem: it => {
                                                if (!it) { flick.contentY = 0; return }      // null: back to the top
                                                const y = it.mapToItem(flick.contentItem, 0, 0).y - flick.pad
                                                flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height))
                                            }
                                            anchor: root.pendingAnchor
                                            onAnchorConsumed: root.pendingAnchor = ""
                                            onOpenPage: id => { root.pageId = id; flick.contentY = 0 }
                                        }
                                    }

                                    // search
                                    Loader {
                                        Layout.fillWidth: true
                                        active: win.query.trim() !== ""
                                        visible: active
                                        sourceComponent: SearchResults {
                                            results: win.results
                                            query: win.query
                                            selected: win.selected
                                            flick: flick
                                            suggestion: win.suggestion
                                            pages: root.visiblePages
                                            onActivate: e => win.openEntry(e)
                                            onSuggestionPicked: t => searchField.text = t
                                        }
                                    }

                                    Repeater {
                                        model: win.sections
                                        ColumnLayout {
                                            id: section
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: Tokens.space.s8

                                            Text {
                                                Layout.leftMargin: Tokens.space.s6
                                                text: section.modelData.title
                                                color: Colors.fade(0.55)
                                                font.pixelSize: Tokens.font.small
                                                font.bold: true
                                                font.family: Properties.fontFamily
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: items.implicitHeight
                                                radius: Tokens.radius.card
                                                color: Colors.card
                                                border.width: Properties.panelBorderWidth
                                                border.color: Properties.cardBorder

                                                ColumnLayout {
                                                    id: items
                                                    width: parent.width
                                                    spacing: 0

                                                    Repeater {
                                                        model: section.modelData.items
                                                        ColumnLayout {
                                                            id: entry
                                                            required property var modelData
                                                            required property int index
                                                            Layout.fillWidth: true
                                                            spacing: 0

                                                            Rectangle {
                                                                visible: entry.index > 0
                                                                Layout.fillWidth: true
                                                                Layout.leftMargin: Tokens.space.s16
                                                                Layout.rightMargin: Tokens.space.s16
                                                                implicitHeight: 1
                                                                color: Colors.fade(0.06)
                                                            }

                                                            // from search: scroll here and flash
                                                            readonly property bool flashMe: root.flashKey !== ""
                                                                && root.flashKey === section.modelData.store + "." + entry.modelData.key
                                                            onFlashMeChanged: if (flashMe) flashTimer.restart()
                                                            Component.onCompleted: if (flashMe) flashTimer.restart()
                                                            Timer {
                                                                id: flashTimer
                                                                interval: 150          // after the page's layout settled
                                                                onTriggered: {
                                                                    const y = entry.mapToItem(content, 0, 0).y
                                                                    flick.contentY = Math.max(0, Math.min(y - 80, flick.contentHeight - flick.height))
                                                                    item.flash()
                                                                    root.flashKey = ""
                                                                }
                                                            }

                                                            SettingItem {
                                                                id: item
                                                                Layout.fillWidth: true
                                                                store: section.modelData.store
                                                                spec: root.fullSpec(section.modelData.store, entry.modelData)
                                                                sub: entry.modelData.dependsOn !== undefined
                                                                parentOn: entry.modelData.dependsOn === undefined
                                                                          || !!root.valueOf(section.modelData.store, entry.modelData.dependsOn)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                            }

                            // pages put bars here that must stay in reach while scrolling
                            // (network: Apply / keep-or-revert)
                            ColumnLayout {
                                id: footerArea
                                Layout.fillWidth: true
                                Layout.fillHeight: false      // layouts stretch by default; only the content should
                                spacing: 0
                            }
                        }
                    }

                    // what goes into an export (settings, monitors, accounts)
                    ExportDialog { id: exportDialog; settingsTransfer: transfer }
                    // the file manager's bookmarks and preferences (Apps → Files → Export / import)
                    FilesTransfer {
                        id: filesTransfer
                        // (the page specs live outside the window: they reach it through root)
                        Component.onCompleted: root.filesDialog = filesTransfer
                        Component.onDestruction: if (root.filesDialog === filesTransfer) root.filesDialog = null
                    }
                }
            }
        }
    }
}
