import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State
import M3Shapes

// Game mode squares everything the shell draws, not just the frame and the
// panels that hang from it: every rounding the shell takes from its
// tokens reads 0 while it's on, and the shapes it draws some things in (the
// profile picture's pill, today's cookie in the calendar, a workspace's
// dot) have straight corners. As with the animations (StillAnims.qml), the
// plugins do the holding (home/caelestia.nix patches them) and the setting
// itself is left alone. When the frame is: with game mode on, unless its
// options keep the windows' rounding.
Scope {
    id: root

    readonly property bool square: RuntimeState.gameMode && GlobalConfig.utilities.gameMode.options["decoration:rounding"] === 0

    function sync(): void {
        GlobalConfig.appearance.rounding.setSquare(root.square);
        shape.holdSquare(root.square);
    }

    Component.onCompleted: sync()
    onSquareChanged: sync()

    // Never shown: one hold for every shape there is, set through any.
    MaterialShape {
        id: shape

        visible: false
    }
}
