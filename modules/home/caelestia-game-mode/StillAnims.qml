import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State

// Game mode holds the shell's animations still: every length the shell
// takes from its tokens reads 0 while it's on, as if the animation scale
// (Wallpaper & style, in the settings) were 0, which is left as it is.
// The plugin does the holding (home/caelestia.nix patches it); this tells
// it when.
Scope {
    id: root

    function sync(): void {
        GlobalConfig.appearance.anim.durations.setStill(RuntimeState.gameMode);
    }

    Component.onCompleted: sync()

    Connections {
        function onGameModeChanged(): void {
            root.sync();
        }

        target: RuntimeState
    }
}
