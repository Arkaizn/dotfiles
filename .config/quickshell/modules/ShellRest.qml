import Quickshell
import QtQuick
import qs.services
import "bar"
import "notifications"
import "dashboard"
import "launcher"
import "controlcenter"
import "settings"
import "calendar"
import "mail"
import "polkit"
import "capture"
import "wizard"
import "perfmon"
import "desktop"
import "paneleditor"
import "servers"
import "pets"
import "themetransition"

// Everything in the shell but the lockscreen. A file of its own, loaded by
// shell.qml's LazyLoader through `source`: inline there, all of these modules
// were compiled with shell.qml, before the lockscreen could lock at login.
Scope {
    // start the niri settings service with the shell, so its override file
    // follows settings.json even when the settings app isn't open
    readonly property string niriConfig: NiriSettings.configDir
    // same for the low-battery notifications
    readonly property string batteryTier: BatteryAlerts.tier
    // and the health check (its startup check)
    readonly property int healthErrors: Health.errors
    // and the dotfiles IPC target (it runs nothing until called)
    readonly property bool dotfilesRepo: Dotfiles.isRepo
    // and the VNC server (start with the shell, IPC target, connect notifications)
    readonly property bool vncServer: VncServer.running
    // and the power IPC target / power-saver-on-battery
    readonly property string powerProfile: Power.current
    // and the profiles IPC target
    readonly property string settingsProfile: SettingsProfiles.active
    // and the theme IPC target (theme apply / undo)
    readonly property bool themeApplying: Theme.applying
    // and the theme engine (themes/: finds the themes, feeds Properties / Anim)
    readonly property string looksActive: Looks.active
    // and "Wi-Fi off while wired" (Settings → Network)
    readonly property bool wiredWifi: WiredWifi.turnedOff
    // and the failed-services notification (Settings → Maintenance → Failed services)
    readonly property int failedUnits: FailedUnits.units.length
    // and the Servers app's scans (at start + every 6 h, notifications) and a run that was still going
    readonly property bool serverRuns: ServerRuns.busy
    // and the login screen's theme copy (/var/lib/quickshell-greeter)
    readonly property string greeterSync: GreeterSync.status
    // and the target the file manager's process writes its settings through
    readonly property bool settingsStore: SettingsStore !== null

    DesktopLayer {}
    PetLayer {}
    // the theme-switch overlay (one window per monitor, only while a switch runs)
    ThemeTransition {}

    Variants {
        model: Quickshell.screens
        Bar {}
    }

    NotifPopup {}
    ControlCenter {}
    Launcher {}
    Dashboard {}
    SettingsWindow {}
    CalendarWindow {}
    MailWindow {}
    ServersWindow {}
    PolkitDialog {}
    SecretDialog {}
    CaptureMenu {}
    Wizard {}
    PerfMonWindow {}
    // the panel editor, only while it's open (EditMode "panels")
    LazyLoader {
        active: EditMode.target === "panels"
        PanelEditor {}
    }
}
