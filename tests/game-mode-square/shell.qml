//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the test of game mode's square corners
// (tests/game-mode-square.nix), in place of its own shell.qml: the bar and
// every panel, open, and the settings window's list and pages one after
// another, all looked through for anything with a rounded corner, with
// game mode off, on, and off again. The verdict is one line of the log,
// "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import M3Shapes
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

    readonly property list<string> names: ["extraSmall", "small", "medium", "large", "largeIncreased", "extraLarge", "extraLargeIncreased", "extraExtraLarge", "full", "effectiveScale"]
    readonly property list<string> corners: ["radius", "topLeftRadius", "topRightRadius", "bottomLeftRadius", "bottomRightRadius"]
    readonly property ShellScreen screen: Quickshell.screens[0]
    readonly property ScreenState screenState: ShellState.forScreen(screen)
    property list<string> problems: []
    property int at: 0
    property int page: -1
    property var made: null
    property int looked: 0
    property var before: ({})

    // What's rounded in `item`, itself included, each kind once.
    function rounded(item: Item, where: string, found: var): void {
        shell.looked++;
        for (const corner of shell.corners) {
            // The dashboard's round gauges are dials, not corners.
            if (`${item}`.includes("WavyLine"))
                break;
            if (typeof item[corner] === "number" && item[corner] > 0)
                found[`${where} > ${`${item}`.replace(/_QML.*|\(.*/, "")} ${corner}`] = item[corner];
        }
        for (const child of item.children)
            shell.rounded(child, `${where}/${`${child}`.replace(/_QML.*|\(.*/, "")}`.split("/").slice(-6).join("/"), found);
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
    function look(what: string, item: Item, square: bool): void {
        const found = {};
        shell.looked = 0;
        shell.rounded(item, what, found);
        const count = Object.keys(found).length;
        console.log(`LOOKED ${what}, game mode ${RuntimeState.gameMode ? "on" : "off"}: ${count} of ${shell.looked} rounded`);
        if (square) {
            for (const [name, value] of Object.entries(found))
                shell.problems.push(`${name}: ${value}`);
        } else if (count === 0) {
            shell.problems.push(`${what}: nothing is rounded with game mode off`);
        }
    }
    function roundings(): var {
        const found = {};
        for (const name of shell.names)
            found[name] = Tokens.rounding[name];
        // Where a circle's edge is, half way between up and right: on its
        // corner once it's square.
        found.circle = Math.round(circle.pointAtAngle(45).x);
        return found;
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
            shell.before = shell.roundings();
            for (const name of shell.names)
                shell.expect(`${name}, game mode off`, shell.before[name] > 0, true);
            shell.expect("the circle, game mode off", shell.before.circle, 85);
            shell.expect("the music bars, game mode off", bars.shouldBeActive, true);
            shell.look("panels", all, false);
            RuntimeState.gameMode = true;
        },
        () => {},
        () => {
            const now = shell.roundings();
            for (const name of shell.names)
                shell.expect(`${name}, game mode on`, now[name], 0);
            shell.expect("the circle, game mode on", now.circle, 100);
            shell.expect("the music bars, game mode on", bars.shouldBeActive, false);
            // The settings themselves are as they were: the shell would
            // save them.
            shell.expect("the scale set", GlobalConfig.appearance.rounding.scale, 1);
            shell.expect("the music bars' setting", GlobalConfig.background.visualiser.enabled, true);
            shell.look("panels", all, true);
        },
        // The dashboard's other tabs.
        () => shell.screenState.dashboardTab = 1,
        () => shell.look("panels, dashboard tab 2", all, true),
        () => shell.screenState.dashboardTab = 2,
        () => shell.look("panels, dashboard tab 3", all, true),
        () => shell.screenState.dashboardTab = 3,
        () => shell.look("panels, dashboard tab 4", all, true),
        () => {
            // The settings window's Fun, closed on a low-end PC only.
            const fun = shell.find(all, item => item.modelData?.label === "Fun");
            const area = shell.find(fun, item => item.disabled !== undefined && item.circleRadius !== undefined);
            shell.expect("the Fun tab closed", area.disabled, Quickshell.env("LOW_END") === "1");
            shell.expect("another tab closed", shell.find(shell.find(all, item => item.modelData?.label === "Apps"), item => item.disabled !== undefined && item.circleRadius !== undefined).disabled, false);
        }
    ]

    // A page of the settings window a turn, then game mode off again.
    function next(): void {
        if (shell.at < shell.steps.length) {
            shell.steps[shell.at++]();
            return;
        }
        if (shell.made) {
            shell.look(PageRegistry.pages[shell.page].label, shell.made, true);
            shell.made.destroy();
            shell.made = null;
        }
        if (++shell.page < PageRegistry.pages.length) {
            shell.made = PageCompRegistry.pageComps[shell.page].createObject(holder, {
                nState: state
            });
            return;
        }
        if (RuntimeState.gameMode) {
            RuntimeState.gameMode = false;
            return;
        }
        shell.expect("the roundings, game mode off again", JSON.stringify(shell.roundings()), JSON.stringify(shell.before));
        console.log(shell.problems.length > 0 ? `RESULT failed: ${shell.problems.join("; ")}` : "RESULT ok");
        Qt.quit();
    }

    StillAnims {}
    SquareShapes {}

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

        MaterialShape {
            id: circle

            implicitSize: 100
            width: 100
            height: 100
            shape: MaterialShape.Circle
            animationDuration: 0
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
                shell.next();
            } catch (e) {
                console.log(`RESULT failed: ${e} ${e.stack}`);
                Qt.quit();
            }
        }
    }
}
