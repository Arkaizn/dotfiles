import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.services

// One monitor's part of the theme-switch transition (ThemeTransition.qml): a
// full-screen overlay without input that shows this screen's still (taken by the
// host's grim job before anything here is drawn) and, once every monitor shows
// its still, loads the run's kind, which plays the still away over the new look.
PanelWindow {
    id: win

    required property var modelData
    property var host

    screen: modelData
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell-transition"
    mask: Region {}

    // the old look (a file per run, so never a cached picture)
    Image {
        id: still
        anchors.fill: parent
        source: win.host && win.host.stills !== "" ? "file://" + win.host.stills + win.modelData.name + ".ppm" : ""
        cache: false
        asynchronous: true
        smooth: false
        fillMode: Image.Stretch
        onStatusChanged: {
            if (status === Image.Ready) win.host.screenReady(win.modelData.name)
            else if (status === Image.Error) Looks.transitionDone()
        }
    }
    // what the kinds draw from (the still itself is hidden while they play)
    ShaderEffectSource {
        id: tex
        sourceItem: still
        hideSource: kind.status === Loader.Ready
        visible: false
        width: win.width; height: win.height
    }
    Loader {
        id: kind
        anchors.fill: parent
        active: win.host !== null && win.host.covering && win.host.run !== null
        source: active ? "kinds/" + win.host.files[win.host.run.kind] + ".qml" : ""
        onLoaded: { item.host = win.host; item.tex = tex }
    }
}
