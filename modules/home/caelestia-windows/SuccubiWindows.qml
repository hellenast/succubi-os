pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia
import qs.services

// Windows that lie over each other, or tiles: which of the two, read and
// changed through `succubi-windows` (home/windows), the windows that are
// minimised, and what Alt+Tab is at. All of it happens in Hyprland's
// config (home/windows/windows.lua); this is what the shell shows of it.
Singleton {
    id: root

    // "tiles" or "floating". Empty until the command has answered.
    property string layout
    readonly property bool loaded: layout !== ""
    readonly property bool busy: setProc.running

    // Minimised windows are on a hidden workspace named after the one
    // they're from.
    readonly property string hidden: "special:minimised-"
    readonly property var minimised: Hypr.toplevels.values.filter(t => t.workspace?.name.startsWith(hidden) ?? false)

    // Alt+Tab's windows by address, and which of them it's at; none
    // while Alt isn't held.
    property var switching: []
    property int current: -1

    function set(wanted: string): void {
        if (setProc.running || layout === wanted)
            return;
        setProc.command = ["succubi-windows", "set", wanted];
        setProc.running = true;
    }

    function restore(address: string): void {
        Hypr.dispatch(`function() succubi_windows.restore(${Hypr.luaString(withPrefix(address))}) end`);
    }

    // An address with its 0x, which Hyprland gives and Quickshell doesn't.
    function withPrefix(address: string): string {
        return address.startsWith("0x") ? address : `0x${address}`;
    }

    function toplevel(address: string): HyprlandToplevel {
        return Hypr.toplevels.values.find(t => withPrefix(t.address) === withPrefix(address)) ?? null;
    }

    // "succubi-switcher 2 0x55d1,0x55d2": the second of these two.
    function switcher(said: string): void {
        const [name, at, addresses] = said.split(" ");
        if (name !== "succubi-switcher")
            return;
        switching = addresses ? addresses.split(",") : [];
        current = Number(at) - 1;
    }

    Component.onCompleted: getProc.running = true

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "custom")
                root.switcher(event.data);
        }

        target: Hyprland
    }

    IpcHandler {
        // The titles of the windows the bar has as minimised, a line each.
        function minimised(): string {
            return root.minimised.map(t => t.title).join("\n");
        }

        target: "windows"
    }

    Process {
        id: getProc

        command: ["succubi-windows", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.layout = text.trim()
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
                Toaster.toast("The windows weren't changed", refusal.text.trim().replace(/^succubi-windows: /, ""), "select_window");
            getProc.running = true;
        }
    }
}
