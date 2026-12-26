import Quickshell
import Quickshell.Wayland
import QtQuick

// Where a tab dragged out of a Files window can be let go: while one is carried
// (FilesApp.tabDrag), a see-through surface on every screen's bottom layer, under
// all windows and bars, so only the empty desktop reaches it. It takes nothing but
// the tab drag's own type and says on which screen it landed (FilesApp.dropTab).
//   TabCatcher { app: FilesApp }
Scope {
    id: root
    property var app: null
    readonly property string tabMime: "application/x-quickshell-files-tab"

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: catcher
            required property var modelData
            screen: modelData
            visible: root.app !== null && root.app.tabDrag !== null
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell:files-tab-drop"
            DropArea {
                anchors.fill: parent
                keys: [root.tabMime]
                onDropped: d => {
                    if (root.app.dropTab(catcher.modelData.name, d.getDataAsString(root.tabMime))) d.accept(Qt.MoveAction)
                    else d.accepted = false
                }
            }
        }
    }
}
