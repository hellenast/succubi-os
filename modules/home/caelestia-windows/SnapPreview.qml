pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State as CState
import qs.components
import qs.components.containers
import qs.services

// Where a window dragged to the side of the screen would go, shown while
// it's held there (home/windows/windows.lua). Takes neither keys nor
// clicks: the drag goes on under it.
LazyLoader {
    id: root

    active: SuccubiWindows.snap !== null

    StyledWindow {
        screen: Quickshell.screens.find(s => s.name === SuccubiWindows.snap?.monitor) ?? Quickshell.screens[0]
        name: "snap-preview"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        StyledRect {
            x: SuccubiWindows.snap?.x ?? 0
            y: SuccubiWindows.snap?.y ?? 0
            width: SuccubiWindows.snap?.width ?? 0
            height: SuccubiWindows.snap?.height ?? 0
            radius: CState.RuntimeState.gameMode ? 0 : Tokens.rounding.medium
            color: Qt.alpha(Colours.palette.primary, 0.2)
            border.width: 2
            border.color: Colours.palette.primary
        }
    }
}
