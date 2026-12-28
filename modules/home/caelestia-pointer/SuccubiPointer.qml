pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia

// Whether the pointer follows the mouse evenly ("flat") or speeds up with
// it ("adaptive"), read and changed through `succubi-pointer`
// (home/pointer.nix), which saves the choice and has Hyprland use it. The
// utilities panel's toggle for it is this (modules/utilities/cards/
// Toggles.qml, as home/caelestia.nix patches it).
Singleton {
    id: root

    property bool flat: false
    // What a click asked for, until the command has answered.
    property var asked: null
    readonly property bool busy: setProc.running

    function toggle(): void {
        if (setProc.running)
            return;
        asked = !flat;
        setProc.command = ["succubi-pointer", "set", asked ? "flat" : "adaptive"];
        setProc.running = true;
    }

    function reload(): void {
        getProc.running = true;
    }

    Component.onCompleted: reload()

    Process {
        id: getProc

        command: ["succubi-pointer", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.flat = text.trim() === "flat"
        }
    }

    Process {
        id: setProc

        stderr: StdioCollector {
            id: refusal
        }
        onExited: code => {
            if (code === 0) {
                root.flat = root.asked;
                if (root.flat)
                    Toaster.toast("Mouse acceleration off", "The pointer follows the mouse evenly, at any speed (flat)", "mouse");
                else
                    Toaster.toast("Mouse acceleration on", "The pointer goes further on a fast move (adaptive)", "mouse");
            } else {
                // In the command's own words, and what's saved is asked
                // again: it may have been saved and not applied.
                Toaster.toast("The mouse's acceleration wasn't changed", refusal.text.trim().replace(/^succubi-pointer: /, ""), "mouse");
                root.reload();
            }
            root.asked = null;
        }
    }
}
