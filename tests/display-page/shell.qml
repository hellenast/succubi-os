//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the Display page's test (tests/display-page.nix),
// in place of its own shell.qml: the page in a window, and a list of steps
// that does what a hand would and looks at what the page shows afterwards.
// The verdict is one line of the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.services
import qs.modules.nexus
import qs.modules.nexus.pages

ShellRoot {
    id: shell

    property int at: 0
    property int waited: 0
    property list<string> problems: []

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
    function choice(name: string): var {
        return shell.find(page, item => item.label === name && item.choices !== undefined);
    }
    function menu(name: string): var {
        return shell.find(shell.choice(name), item => item.menuItems !== undefined && item.stateLayer !== undefined).menu;
    }
    function shown(name: string): string {
        return shell.menu(name).active?.text ?? "nothing";
    }
    function offered(name: string): string {
        return shell.menu(name).items.map(item => item.text).join(", ");
    }
    function pick(name: string, what: string): void {
        const menu = shell.menu(name);
        const item = menu.items.find(item => item.text === what);
        menu.active = item;
        menu.itemSelected(item);
    }
    function button(text: string): var {
        return shell.find(page, item => item.text === text && typeof item.clicked === "function" && item.visible);
    }
    function says(text: string): bool {
        return shell.find(page, item => item.visible && typeof item.text === "string" && item.text.startsWith(text)) !== null;
    }
    // A screen on the map.
    function onMap(name: string): var {
        return shell.find(page, item => item.name === name && typeof item.drop === "function");
    }
    function drag(name: string, x: real, y: real): void {
        const screen = shell.onMap(name);
        screen.offX = x * screen.parent.factor;
        screen.offY = y * screen.parent.factor;
        screen.drop();
    }
    function places(): string {
        return SuccubiDisplay.draft.map(screen => `${screen.x},${screen.y}`).join(" ");
    }
    function now(): string {
        return SuccubiDisplay.screens.map(SuccubiDisplay.line).join(" ");
    }
    function made(name: string, x: int, y: int, width: int, height: int): var {
        return { name, title: name, modes: [], width, height, rate: "60.00", x, y, scale: 1, transform: 0 };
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

    readonly property string first: "DP-2 2560x1440@165.00 0x0 1 0 HDMI-A-1 2560x1080@60.00 2560x0 1 3"
    readonly property string kept: "DP-2 1920x1080@60.00 1080x300 1.25 0 HDMI-A-1 2560x1080@60.00 0x0 1 3"

    readonly property list<var> steps: [
        {
            wait: "the page to have the screens",
            until: () => SuccubiDisplay.screens.length > 0 && shell.shown("Resolution") !== "nothing",
            then: () => {
                const index = PageRegistry.pages.findIndex(page => page.label === "Display");
                const made = PageCompRegistry.pageComps[index].createObject(holder, { nState: listState });
                shell.expect("what Display opens", made.currentItem?.title, "Display");
                made.destroy();
                shell.expect("as many names as pages", PageRegistry.pages.length, PageCompRegistry.pageComps.length);
                shell.expect("the pages the bar opens", PageRegistry.pages.slice(0, 4).map(page => page.icon).join(" "), "palette wifi devices_other volume_up");

                // The one that's off isn't there.
                shell.expect("the screens", shell.now(), shell.first);
                shell.expect("its name", shell.says("SFP2701G (DP-2)"), true);
                shell.expect("resolution", shell.shown("Resolution"), "2560 × 1440");
                shell.expect("resolutions", shell.offered("Resolution"), "2560 × 1440, 1920 × 1080, 1680 × 1050, 1400 × 1050, 1600 × 900, 1280 × 1024, 1440 × 900, 1280 × 960");
                shell.expect("rate", shell.shown("Refresh rate"), "165 Hz");
                shell.expect("rates", shell.offered("Refresh rate"), "165 Hz, 144 Hz, 119.99 Hz, 59.95 Hz");
                shell.expect("scale", shell.shown("Scale"), "100%");
                shell.expect("scales", shell.offered("Scale"), "100%, 125%, 160%, 167%, 200%, 250%");
                shell.expect("rotation", shell.shown("Rotation"), "Normal");
                shell.expect("Apply, with nothing changed", shell.button("Apply"), null);
                shell.expect("the way back to the machine's own", shell.button("Back to this computer's own"), null);

                // A list longer than the room under it is all there.
                const list = shell.menu("Resolution");
                shell.expect("the list ends in the window", list.children[0].y >= 0 && list.children[0].y + list.children[0].height <= list.parent.height, true);
                shell.expect("and wouldn't have", list.attachTo.mapToItem(list.parent, 0, list.attachTo.height).y + list.children[0].height > list.parent.height, true);

                // A pick, and Undo.
                shell.pick("Refresh rate", "59.95 Hz");
                shell.expect("another rate", shell.shown("Refresh rate"), "59.95 Hz");
                shell.expect("Apply is there", shell.button("Apply") !== null, true);
                shell.button("Undo").clicked();
                shell.expect("undone", shell.shown("Refresh rate"), "165 Hz");
                shell.expect("nothing to apply", SuccubiDisplay.changed, false);

                // What's to the right stays there as the left one changes
                // size, and the rate and the scale go along.
                shell.pick("Scale", "125%");
                shell.expect("places, larger", shell.places(), "0,0 2048,0");
                shell.pick("Resolution", "1920 × 1080");
                shell.expect("places, 1080p", shell.places(), "0,0 1536,0");
                shell.expect("its rate", shell.shown("Refresh rate"), "60 Hz");
                shell.expect("its scale", shell.shown("Scale"), "125%");

                // Dragged to its left, a little too far and over it.
                shell.drag("HDMI-A-1", -2500, -300);
                shell.expect("places, dragged left", shell.places(), "1080,300 0,0");
                // The one on the page is the one that was there.
                shell.expect("the page's screen", page.screen.name, "DP-2");
                shell.button("Apply").clicked();
            }
        },
        {
            wait: "the question",
            until: () => SuccubiDisplay.trying && shell.now() === shell.kept,
            then: () => {
                shell.expect("it asks", shell.says("Keep it like this?"), true);
                shell.expect("it counts", SuccubiDisplay.left <= 15 && SuccubiDisplay.left > 10, true);
                shell.expect("changing meanwhile", shell.choice("Scale").enabled, false);
                shell.drag("HDMI-A-1", 5000, 0);
                shell.expect("dragging meanwhile", shell.places(), "1080,300 0,0");
                shell.button("Keep").clicked();
            }
        },
        {
            wait: "it to be kept",
            until: () => !SuccubiDisplay.trying && SuccubiDisplay.saved && !SuccubiDisplay.busy,
            then: () => {
                shell.expect("kept", shell.now(), shell.kept);
                shell.expect("nothing to apply", SuccubiDisplay.changed, false);
                shell.button("Back to this computer's own").clicked(null);
            }
        },
        {
            wait: "the machine's own",
            until: () => !SuccubiDisplay.saved && shell.now() === shell.first,
            then: () => {
                shell.expect("on the page too", shell.shown("Resolution"), "2560 × 1440");
                shell.pick("Refresh rate", "144 Hz");
                page.picked = "HDMI-A-1";
                shell.expect("the other's name", shell.says("LG ULTRAWIDE (HDMI-A-1)"), true);
                shell.expect("its rotation", shell.shown("Rotation"), "270°");
                shell.pick("Rotation", "Normal");
                shell.button("Apply").clicked();
            }
        },
        {
            wait: "the question again",
            until: () => SuccubiDisplay.trying && shell.now() !== shell.first,
            then: () => shell.button("Go back").clicked()
        },
        {
            wait: "it to be as it was",
            until: () => !SuccubiDisplay.trying && !SuccubiDisplay.busy && shell.now() === shell.first,
            then: () => {
                shell.expect("on the page too", shell.shown("Rotation"), "270°");
                shell.expect("nothing to apply", SuccubiDisplay.changed, false);
                page.picked = "DP-2";
                shell.pick("Refresh rate", "119.99 Hz");
                shell.button("Apply").clicked();
            }
        },
        {
            // Nobody answers. (Hyprland is who goes back: here nobody
            // does, and the page shows what's there.)
            wait: "the last question",
            until: () => SuccubiDisplay.trying && shell.now() !== shell.first,
            then: () => {
                SuccubiDisplay.left = 1;
                shell.expect("the last second", shell.says("Back to how it was in 1 second"), true);
            }
        },
        {
            wait: "the page to say it's going back",
            until: () => shell.says("Going back to how it was"),
            then: () => {}
        },
        {
            wait: "the question to be over",
            until: () => !SuccubiDisplay.trying,
            then: () => SuccubiDisplay.reset()
        },
        {
            wait: "the first ones once more",
            until: () => !SuccubiDisplay.busy && shell.now() === shell.first && !SuccubiDisplay.changed,
            then: () => {
                page.picked = "HDMI-A-1";
                shell.pick("Resolution", "1920 × 1080");
                shell.pick("Refresh rate", "50 Hz");
                shell.button("Apply").clicked();
            }
        },
        {
            wait: "the refusal",
            until: () => shell.waited > 10 && !SuccubiDisplay.busy,
            then: () => {
                shell.expect("no question", SuccubiDisplay.trying, false);
                shell.expect("still there to change", shell.shown("Refresh rate"), "50 Hz");
                SuccubiDisplay.undo();

                // More than two: nothing is left on its own, or on top of
                // another.
                const a = shell.made("A", 0, 0, 1920, 1080);
                const b = shell.made("B", 1920, 0, 1920, 1080);
                const c = shell.made("C", 3840, 0, 1920, 1080);
                const at = all => all.map(screen => `${screen.name}:${screen.x},${screen.y}`).join(" ");
                shell.expect("three that are fine", at(SuccubiDisplay.arrange([a, b, c], 0, true)), "A:0,0 B:1920,0 C:3840,0");
                shell.expect("one far off", at(SuccubiDisplay.arrange([a, b, shell.made("C", 9000, 50, 1920, 1080)], 0, true)), "A:0,0 B:1920,0 C:3840,0");
                shell.expect("two in one place", at(SuccubiDisplay.arrange([a, shell.made("B", 1500, 0, 1920, 1080)], 0, true)), "A:0,0 B:1920,0");
                SuccubiDisplay.draft = [a, b, c];
                SuccubiDisplay.move("B", 3900, 1000);
                shell.expect("the middle one taken out", shell.places(), "0,0 3840,810 1920,0");
                SuccubiDisplay.draft = [a, b, c];
                SuccubiDisplay.change("A", { transform: 1 });
                shell.expect("the first one upright", shell.places(), "0,0 1080,0 3000,0");

                // What a screen lists isn't always what it's in.
                const odd = SuccubiDisplay.read([{ name: "eDP-1", model: "0x1", width: 1366, height: 768, refreshRate: 60, x: 0, y: 0, scale: 1, transform: 0, availableModes: [] }])[0];
                shell.expect("a screen with no list", `${odd.title}: ${SuccubiDisplay.line(odd)}, ${SuccubiDisplay.scales(odd).join(" ")}`, "Built-in screen: eDP-1 1366x768@60.00 0x0 1 0, 1");
                const scaled = SuccubiDisplay.read([{ name: "DP-1", model: "", width: 2560, height: 1440, refreshRate: 60, x: 0, y: 0, scale: 1.6666666, transform: 0 }])[0];
                shell.expect("a scale that's rounded", `${scaled.title} ${scaled.scale}`, "DP-1 1.666667");

                // One screen has no map.
                SuccubiDisplay.draft = [a];
                shell.expect("the map, with one screen", shell.says("Drag the screens"), false);
            }
        }
    ]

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
                if (++shell.waited > 200) {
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
        implicitWidth: 700
        implicitHeight: 700
        visible: true

        Item {
            id: holder

            visible: false
            width: 600
            height: 600

            NexusState {
                id: listState
            }
        }

        DisplayPage {
            id: page

            x: 20
            y: 20
            width: 660
            height: 660
            nState: NexusState {}
        }
    }
}
