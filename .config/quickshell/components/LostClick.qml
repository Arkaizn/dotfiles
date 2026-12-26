import QtQuick

// A press on the bar that the shell loses half-way is still a click.
//
//   MouseArea { id: mouse; onClicked: m => act(m) }
//   LostClick { area: mouse; onClicked: m => act(m) }
//
// While a popup is open it holds the keyboard. niri takes the keyboard away at the press on the bar,
// the shell stops being the active app and Qt cancels the press: no `clicked`, the click did nothing
// (Gotchas, 2026-12-26). This sees a press that was cancelled together with that focus loss and
// reports it. `m`: { button, buttons, modifiers, x, y } of the press. Any other cancel (a drag taking
// over, a press while the shell wasn't the active app) stays cancelled.
Item {
    id: root

    required property MouseArea area
    signal clicked(var mouse)

    visible: false
    property var _press: null

    function _report() {
        const p = _press
        _press = null
        wait.stop()
        if (p && area.containsMouse) root.clicked(p)
    }

    Connections {
        target: root.area
        function onPressed(m) {
            root._press = { button: m.button, buttons: m.buttons, modifiers: m.modifiers, x: m.x, y: m.y,
                            wasActive: Qt.application.state === Qt.ApplicationActive }
        }
        function onReleased() { root._press = null }
        function onCanceled() {
            if (!root._press || !root._press.wasActive) root._press = null
            else if (Qt.application.state !== Qt.ApplicationActive) root._report()
            else wait.restart()
        }
    }
    // the focus loss may arrive a moment after the cancel
    Timer { id: wait; interval: 80; onTriggered: root._press = null }
    Connections {
        target: Qt.application
        function onStateChanged() { if (wait.running && Qt.application.state !== Qt.ApplicationActive) root._report() }
    }
}
