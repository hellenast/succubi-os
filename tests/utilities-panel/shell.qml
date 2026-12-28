//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the utilities panel's test
// (tests/utilities-panel.nix), in place of its own shell.qml: the panel's
// card of quick toggles and its list of recordings in a window, and a
// list of steps that clicks the mouse's toggle and a recording's two
// buttons as a hand would, and looks at what's there afterwards. The
// verdict is one line of the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.utilities.cards

ShellRoot {
    id: shell

    property int at: 0
    property int waited: 0
    property list<string> problems: []

    // The card's toggles, in the order they're drawn: by row, then from
    // the left.
    function toggles(): list<var> {
        const found = [];
        const look = item => {
            if (item.visible && typeof item.icon === "string" && item.isToggle !== undefined && typeof item.clicked === "function") {
                const at = item.mapToItem(card, 0, 0);
                found.push({
                    item: item,
                    icon: item.icon,
                    x: at.x,
                    y: at.y
                });
            }
            for (const child of item.children)
                look(child);
        };
        look(card);
        return found.sort((a, b) => a.y - b.y || a.x - b.x);
    }
    function icons(): string {
        return shell.toggles().map(toggle => toggle.icon).join(" ");
    }
    function toggle(icon: string): var {
        return shell.toggles().find(toggle => toggle.icon === icon) ?? null;
    }
    function mouse(): var {
        return shell.toggle("mouse")?.item ?? null;
    }
    // A recording's button in the list, by its icon.
    function recordingButton(icon: string): var {
        let found = null;
        const look = item => {
            if (!found && item.visible && item.icon === icon && typeof item.clicked === "function")
                found = item;
            for (const child of item.children)
                look(child);
        };
        look(recordings);
        return found;
    }

    readonly property list<var> steps: [
        {
            // "flat" is what the command says is saved.
            wait: "the mouse's toggle to be there, and on",
            until: () => shell.mouse()?.checked === true,
            then: () => {
                console.log(`CHECK the toggles: ${shell.icons()}`);
                const mouse = shell.toggle("mouse");
                const game = shell.toggle("gamepad");
                if (shell.gameModeToggle) {
                    shell.expect("game mode's toggle", !!game, true);
                    shell.expect("the mouse's toggle, right before game mode's", shell.icons().includes("mouse gamepad"), true);
                    shell.expect("on the same row", mouse.y, game.y);
                    shell.expect("to its left", mouse.x < game.x, true);
                } else {
                    // A low-end machine has no game mode to toggle, and
                    // still has the mouse's.
                    shell.expect("game mode's toggle", !!game, false);
                }
                shell.expect("one toggle for the mouse", shell.toggles().filter(toggle => toggle.icon === "mouse").length, 1);
                shell.mouse().clicked();
            }
        },
        {
            wait: "the toggle to be off",
            until: () => shell.mouse().checked === false && !SuccubiPointer.busy,
            then: () => shell.mouse().clicked()
        },
        {
            wait: "the toggle to be on again",
            until: () => shell.mouse().checked === true && !SuccubiPointer.busy,
            then: () => shell.mouse().clicked()
        },
        {
            // The third change is one the command refuses: the toggle
            // stays where it was.
            wait: "the refused change to be over",
            until: () => shell.refused && !SuccubiPointer.busy,
            then: () => shell.expect("the toggle, after the refusal", shell.mouse().checked, true)
        },
        {
            // The one recording there is, with its buttons.
            wait: "the list of recordings to have the recording's play button",
            until: () => !!shell.recordingButton("play_arrow") && !!shell.recordingButton("folder"),
            then: () => {
                // What the shell starts things with when its settings
                // name nothing: programs this system has.
                shell.expect("what plays a recording", GlobalConfig.general.apps.playback.join(" "), "xdg-open");
                shell.expect("the terminal", GlobalConfig.general.apps.terminal.join(" "), "kitty");
                shell.expect("the file manager", GlobalConfig.general.apps.explorer.join(" "), "thunar");
                shell.recordingButton("play_arrow").clicked();
                shell.recordingButton("folder").clicked();
            }
        }
    ]

    // Whether this shell has game mode's toggle (not a low-end machine's).
    readonly property bool gameModeToggle: Quickshell.env("EXPECT_GAME_MODE") === "1"
    // The command has been asked for the third change, and has answered.
    property bool refused: false

    Connections {
        target: SuccubiPointer

        function onBusyChanged(): void {
            if (!SuccubiPointer.busy && shell.at === 3)
                shell.refused = true;
        }
    }

    function expect(what: string, got: var, wanted: var): void {
        console.log(`CHECK ${what}: ${got}`);
        if (got !== wanted)
            problems.push(`${what} is '${got}', not '${wanted}'`);
    }

    function end(): void {
        console.log(problems.length > 0 ? `RESULT failed: ${problems.join("; ")}` : "RESULT ok");
        Qt.quit();
    }

    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: {
            const step = shell.steps[shell.at];
            let there = false;
            try {
                there = step.until();
            } catch (e) {
                there = false;
            }
            if (!there) {
                if (++shell.waited > 300) {
                    shell.problems.push(`never got ${step.wait}`);
                    shell.end();
                }
                return;
            }
            console.log(`STEP ${step.wait}`);
            shell.waited = 0;
            try {
                step.then();
            } catch (e) {
                shell.problems.push(`after ${step.wait}: ${e}`);
            }
            if (shell.problems.length > 0 || ++shell.at === shell.steps.length)
                shell.end();
        }
    }

    FloatingWindow {
        implicitWidth: 600
        implicitHeight: 500
        visible: true

        Toggles {
            id: card

            x: 20
            y: 20
            width: 560
            screenState: null
            popouts: null
        }

        ScreenState {
            id: screenState

            modelData: Quickshell.screens[0]
        }

        RecordingList {
            id: recordings

            x: 20
            y: 260
            width: 560
            screenState: screenState
            props: QtObject {
                property bool recordingListExpanded: false
            }
        }
    }
}
