pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia

// The windows' effects, which Hyprland draws, read and changed through
// `succubi-effects` (home/effects.nix): it saves each choice and has
// Hyprland use it. The settings window's Fun page is what asks
// (modules/nexus/pages/FunPage.qml).
Singleton {
    id: root

    // What each is set to, by its name there: "glow" to "inside", say.
    // Empty until the command has answered.
    property var values: ({})
    readonly property bool loaded: Object.keys(values).length > 0
    readonly property bool busy: setProc.running

    function reload(): void {
        getProc.running = true;
    }

    function set(name: string, value: string): void {
        if (setProc.running || values[name] === value)
            return;
        setProc.command = ["succubi-effects", "set", name, value];
        setProc.running = true;
    }

    Component.onCompleted: reload()

    Process {
        id: getProc

        command: ["succubi-effects", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const said = {};
                for (const line of text.trim().split("\n")) {
                    const [name, value] = line.split(" ");
                    if (value)
                        said[name] = value;
                }
                root.values = said;
            }
        }
    }

    Process {
        id: setProc

        stderr: StdioCollector {
            id: refusal
        }
        // What's saved is asked again either way: it may have been saved
        // and not applied.
        onExited: code => {
            if (code !== 0)
                Toaster.toast("The effect wasn't changed", refusal.text.trim().replace(/^succubi-effects: /, ""), "celebration");
            root.reload();
        }
    }
}
