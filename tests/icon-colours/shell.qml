//@ pragma IconTheme Papirus
//@ pragma Env QS_NO_RELOAD_POPUP=1

import QtQuick
import Quickshell
import qs.components.effects

// The icons ICONS names, a dozen at a time and each at a few sizes at once,
// as the bar, the dashboard and the lock screen show the system's logo. The
// next dozen comes when every icon of this one is there.
ShellRoot {
    id: root

    settings.watchFiles: false

    readonly property var names: Quickshell.env("ICONS").split(" ")
    readonly property var sizes: [16, 24, 48, 96]
    readonly property int perRound: 12
    readonly property int rounds: Math.floor(names.length / perRound)
    property int round: 0
    property int loaded: 0

    function icons(): var {
        const all = [];
        for (const name of names.slice(round * perRound, (round + 1) * perRound))
            for (const size of sizes)
                all.push({ name, size });
        return all;
    }

    onLoadedChanged: {
        if (loaded === perRound * sizes.length)
            next.start();
    }

    FloatingWindow {
        implicitWidth: 800
        implicitHeight: 600

        Repeater {
            model: root.icons()

            ColouredIcon {
                required property var modelData

                source: Quickshell.iconPath(modelData.name)
                implicitSize: modelData.size
                colour: "red"
                onStatusChanged: {
                    if (status === Image.Ready)
                        root.loaded++;
                }
            }
        }
    }

    Timer {
        id: next

        interval: 20
        onTriggered: {
            if (root.round + 1 === root.rounds) {
                console.log("RESULT ok,", root.rounds * root.perRound, "icons at", root.sizes.length, "sizes");
                Qt.quit();
                return;
            }
            root.loaded = 0;
            root.round++;
        }
    }
}
