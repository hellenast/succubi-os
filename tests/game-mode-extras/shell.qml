//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the test of what game mode holds off
// (tests/game-mode-extras.nix), in place of its own shell.qml: the bar,
// every panel, open, the settings window's list and the music bars, with
// game mode off, on, and off again. The verdict is one line of the log,
// "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State
import qs.components
import qs.daemons
import qs.services
import qs.modules.bar
import qs.modules.background
import qs.modules.drawers
import qs.modules.nexus
import qs.modules.nexus.navpane

ShellRoot {
    id: shell

    readonly property list<string> corners: ["radius", "topLeftRadius", "topRightRadius", "bottomLeftRadius", "bottomRightRadius"]
    readonly property ShellScreen screen: Quickshell.screens[0]
    readonly property ScreenState screenState: ShellState.forScreen(screen)
    property list<string> problems: []
    property int at: 0
    property int before: 0

    // How many corners in `item`, itself included, are rounded.
    function rounded(item: Item): int {
        let count = shell.corners.filter(corner => typeof item[corner] === "number" && item[corner] > 0).length;
        for (const child of item.children)
            count += shell.rounded(child);
        return count;
    }
    function find(item: Item, wanted: var): var {
        if (wanted(item))
            return item;
        for (const child of item.children) {
            const found = shell.find(child, wanted);
            if (found)
                return found;
        }
        return null;
    }
    function expect(what: string, got: var, wanted: var): void {
        console.log(`CHECK ${what}: ${got}`);
        if (`${got}` !== `${wanted}`)
            shell.problems.push(`${what} is ${got}, not ${wanted}`);
    }
    function open(shown: bool): void {
        for (const panel of ["bar", "osd", "session", "launcher", "dashboard", "utilities", "sidebar"])
            shell.screenState[panel] = shown;
    }

    // One a turn of the timer, so that what each opens is there for the
    // next.
    readonly property list<var> steps: [
        () => {
            GlobalConfig.background.visualiser.enabled = true;
            GlobalConfig.background.visualiser.autoHide = false;
            shell.open(true);
        },
        () => {},
        () => {
            shell.expect("the music bars, game mode off", bars.shouldBeActive, true);
            shell.before = shell.rounded(all);
            shell.expect("the panels have rounded corners", shell.before > 100, true);
            RuntimeState.gameMode = true;
        },
        () => {},
        () => {
            shell.expect("the music bars, game mode on", bars.shouldBeActive, false);
            // The setting itself is as it was: the shell would save it.
            shell.expect("the music bars' setting", GlobalConfig.background.visualiser.enabled, true);
            // Inside the panels it's all as round as before, give or take
            // what comes and goes there (a toast, a song).
            const now = shell.rounded(all);
            console.log(`CHECK rounded corners: ${shell.before}, and in game mode ${now}`);
            if (now < shell.before * 0.9)
                shell.problems.push(`game mode squares the panels' insides: ${now} of ${shell.before} corners are still round`);

            // The settings window's Fun, closed on a low-end PC only.
            for (const [label, closed] of [["Fun", Quickshell.env("LOW_END") === "1"], ["Apps", false]]) {
                const entry = shell.find(all, item => item.modelData?.label === label);
                const area = shell.find(entry, item => item.disabled !== undefined && item.circleRadius !== undefined);
                shell.expect(`${label} closed`, area.disabled, closed);
            }
            RuntimeState.gameMode = false;
        },
        () => {},
        () => {
            shell.expect("the music bars, game mode off again", bars.shouldBeActive, true);
            console.log(shell.problems.length > 0 ? `RESULT failed: ${shell.problems.join("; ")}` : "RESULT ok");
            Qt.quit();
        }
    ]

    StillAnims {}

    FloatingWindow {
        implicitWidth: 1900
        implicitHeight: 1000
        visible: true

        Item {
            id: all

            anchors.fill: parent

            BarWrapper {
                id: bar

                anchors.top: parent.top
                anchors.bottom: parent.bottom
                screen: shell.screen
                screenState: shell.screenState
                popouts: panels.popouts
                fullscreen: false
            }

            Panels {
                id: panels

                screen: shell.screen
                screenState: shell.screenState
                bar: bar
                borderThickness: 10
            }

            NavLocations {
                width: 300
                height: 900
                nState: state
            }
        }

        Visualiser {
            id: bars

            anchors.fill: parent
            screen: shell.screen
            wallpaper: holder
        }

        Item {
            id: holder

            width: 700
            height: 900

            NexusState {
                id: state

                screen: shell.screen
            }
        }
    }

    Timer {
        interval: 700
        running: true
        repeat: true
        onTriggered: {
            try {
                shell.steps[shell.at++]();
            } catch (e) {
                console.log(`RESULT failed: ${e} ${e.stack}`);
                Qt.quit();
            }
        }
    }
}
