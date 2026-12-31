pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Who uses this machine (name, time zone, language, the SSH keys let in),
// whether it's set up as a low-end PC and which modules it has, read and
// changed through `succubi-settings` (modules/system/settings.nix), which
// checks each value and saves it in ~/.succubi-os. Nothing here knows the
// rules: a value the command refuses comes back as its own words. What's
// saved reaches the machine at the next deploy; `pending` is what's
// waiting for one.
Singleton {
    id: root

    // The command has answered. Not on a machine whose ~/.succubi-os has no
    // user.json.
    property bool loaded: false
    property string host: ""
    // user.json's settings as saved, and as the running system was built
    // with (null on a system from before the command).
    property var saved: ({})
    property var applied: null
    // The settings this machine's variables.nix sets itself: not for
    // changing here.
    property list<string> overridden: []
    // Saved, and not what the system was built with.
    property list<string> pending: []
    // Whether the machine is set up as a low-end PC, as saved. null
    // where the command can't say (a system from before it could).
    property var lowMemory: null
    // The desktop's keyboard as saved, { layout, variant, model } in XKB's
    // names, or null like lowMemory.
    property var keyboard: null
    // What sets it for this session (tests/settings-pages has its own).
    property string hyprctl: "hyprctl"
    // Which SuccubiOS the updates bring, as saved: "stable", "unstable",
    // "other" (flake.nix names one of its own), "checkout" (built from a
    // folder here), or null where there's no channel.
    property var channel: null

    // Every module the machine can leave out (`succubi-settings modules
    // --json`): { key, group, description, needs, own, on, locked,
    // deployed }. Read when a page asks (reloadModules), and again after
    // every change from then on.
    property bool modulesLoaded: false
    property list<var> modules: []
    // On or off as saved, and not as the system was built.
    property list<string> modulesPending: []
    // Why there's no list, in the command's words.
    property string modulesProblem
    property bool modulesWanted: false
    readonly property bool busy: changeProc.running

    // The changes asked for while one was being made.
    property var queue: []
    property var current: null

    function reload(): void {
        if (stateProc.running)
            again = true;
        else
            stateProc.running = true;
    }

    // A reload asked for while one was running: what it read may be from
    // before the change.
    property bool again: false
    property bool modulesAgain: false

    function reloadModules(): void {
        modulesWanted = true;
        if (modulesProc.running)
            modulesAgain = true;
        else
            modulesProc.running = true;
    }

    // change(["timezone", "Europe/Lisbon"], (ok, why) => ...): one of the
    // command's changes. `why` is what it said when it refused.
    function change(args: var, callback: var): void {
        queue.push({
            args: args,
            callback: callback
        });
        next();
    }

    // The keyboard, saved, and this session's from then on: the deploy
    // is what keeps it past the next login.
    function changeKeyboard(wanted: var, callback: var): void {
        change(["keyboard", wanted.layout, wanted.variant, wanted.model], (ok, why) => {
            if (ok) {
                const quoted = s => JSON.stringify(s);
                Quickshell.execDetached([root.hyprctl, "eval", `hl.config({ input = { kb_layout = ${quoted(wanted.layout)}, kb_variant = ${quoted(wanted.variant)}, kb_model = ${quoted(wanted.model)} } })`]);
            }
            callback(ok, why);
        });
    }

    function next(): void {
        if (changeProc.running || queue.length === 0)
            return;
        current = queue.shift();
        changeProc.command = ["succubi-settings", ...current.args];
        changeProc.running = true;
    }

    // "Close to it: Europe/Lisbon" and "succubi-settings: 'Lisbon' isn't a
    // time zone (`succubi-settings timezones` lists them)." as one line
    // for under a field: "'Lisbon' isn't a time zone. Close to it:
    // Europe/Lisbon".
    function reason(error: string): string {
        const lines = error.trim().split("\n").filter(line => line);
        if (lines.length === 0)
            return "It couldn't be saved";
        const close = lines.find(line => line.startsWith("Close to it: ")) ?? "";
        let why = lines[lines.length - 1].replace(/^succubi-settings: /, "").replace(/ \(.*\)\.?$/, "").replace(/\.$/, "");
        why = why.charAt(0).toUpperCase() + why.slice(1);
        return close ? `${why}. ${close}` : why;
    }

    Process {
        id: changeProc

        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: changeError
        }

        onExited: code => {
            Qt.callLater(() => {
                const job = root.current;
                root.current = null;
                try {
                    if (job?.callback)
                        job.callback(code === 0, code === 0 ? "" : root.reason(changeError.text ?? ""));
                } catch (e) {
                    // The field that asked is gone: its page was closed.
                }
                root.reload();
                if (root.modulesWanted)
                    root.reloadModules();
                root.next();
            });
        }
    }

    Process {
        id: stateProc

        command: ["succubi-settings", "show", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.host = data.host ?? "";
                    // Only what changed: a list set again, though the
                    // same, has its rows made again.
                    for (const name of ["saved", "applied", "overridden", "pending", "lowMemory", "keyboard", "channel"]) {
                        if (JSON.stringify(root[name]) !== JSON.stringify(data[name] ?? null))
                            root[name] = data[name] ?? null;
                    }
                    root.loaded = true;
                } catch (e) {
                    root.loaded = false;
                }
            }
        }
        onExited: {
            if (root.again) {
                root.again = false;
                Qt.callLater(root.reload);
            }
        }
    }

    Process {
        id: modulesProc

        command: ["succubi-settings", "modules", "--json"]
        stdout: StdioCollector {
            id: modulesOut
        }
        stderr: StdioCollector {
            id: modulesError
        }
        onExited: code => {
            Qt.callLater(() => {
                try {
                    const data = JSON.parse(modulesOut.text);
                    // Only what changed: a list set again, though the
                    // same, has its rows made again.
                    if (JSON.stringify(root.modules) !== JSON.stringify(data.modules))
                        root.modules = data.modules;
                    if (JSON.stringify(root.modulesPending) !== JSON.stringify(data.pending))
                        root.modulesPending = data.pending;
                    root.modulesProblem = "";
                    root.modulesLoaded = true;
                } catch (e) {
                    root.modulesLoaded = false;
                    root.modulesProblem = root.reason(modulesError.text ?? "");
                }
                if (root.modulesAgain) {
                    root.modulesAgain = false;
                    root.reloadModules();
                }
            });
        }
    }
}
