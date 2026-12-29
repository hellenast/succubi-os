//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the Fun page's test (tests/fun-page.nix), in
// place of its own shell.qml: the page and its list of wallpaper
// transitions side by side in a window, and a list of steps that does
// what a hand would and looks at what the page shows afterwards. The
// verdict is one line of the log, "RESULT ok" or "RESULT failed: ...".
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
    function row(name: string): var {
        return shell.find(name === "Overlapping windows" ? style : fun, item => item.text === name && typeof item.toggled === "function" && item.note !== undefined);
    }
    function flip(name: string): void {
        const row = shell.row(name);
        row.toggled(!row.checked);
    }
    function state(name: string): string {
        const row = shell.row(name);
        return row?.visible ? `${row.checked ? "on" : "off"}${row.disabled ? ", disabled" : ""}` : "not there";
    }
    function choice(name: string): var {
        return shell.find(fun, item => item.label === name && item.choices !== undefined);
    }
    // What a drop-down shows, and a pick from its menu, which keeps what
    // was clicked before the page hears of it.
    function menu(name: string): var {
        return shell.find(shell.choice(name), item => item.menuItems !== undefined && item.stateLayer !== undefined).menu;
    }
    function shown(name: string): string {
        return shell.choice(name).visible ? shell.menu(name).active?.text ?? "nothing" : "not there";
    }
    function pick(name: string, what: string): void {
        const menu = shell.menu(name);
        const item = menu.items.find(item => item.text === what);
        menu.active = item;
        menu.itemSelected(item);
    }
    function transition(name: string): var {
        return shell.find(transitions, item => item.text === name && typeof item.clicked === "function" && item.chosen !== undefined);
    }
    function chosen(): string {
        const all = [];
        shell.find(transitions, item => {
            if (item.chosen === true)
                all.push(item.text);
            return false;
        });
        return all.join(", ");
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

    readonly property list<var> steps: [
        {
            wait: "the page to have the windows' effects",
            until: () => SuccubiEffects.loaded && shell.state("Gradient border") === "off",
            then: () => {
                // The window's list opens this page by this name, and the
                // pages the bar's popouts open by number are where they were.
                const index = PageRegistry.pages.findIndex(page => page.label === "Fun");
                const made = PageCompRegistry.pageComps[index].createObject(holder, { nState: listState });
                shell.expect("what Fun opens", made.currentItem?.title, "Fun");
                made.destroy();
                shell.expect("as many names as pages", PageRegistry.pages.length, PageCompRegistry.pageComps.length);
                shell.expect("the pages the bar opens", PageRegistry.pages.slice(0, 4).map(page => page.icon).join(" "), "palette wifi devices_other volume_up");

                // A new install: everything off.
                for (const name of ["Clock", "Music bars", "Gradient border", "Motion blur", "Now playing", "Wallpaper on the lock screen"])
                    shell.expect(name, shell.state(name), "off");
                for (const name of ["Frosted panel behind the clock", "Hide the bars behind windows"])
                    shell.expect(name, shell.state(name), "not there");
                shell.expect("the clock's place, without one", shell.shown("Clock's place"), "not there");
                shell.expect("glow", shell.shown("Glow"), "Off");
                shell.expect("windows not in use", shell.shown("Windows not in use"), "Normal");
                shell.expect("wobble", shell.shown("Wobbly windows"), "Off");
                shell.expect("stretch", shell.shown("Panels' stretch"), "Normal");
                shell.expect("transition", shell.chosen(), "Crossfade");

                shell.flip("Clock");
                shell.flip("Music bars");
                shell.flip("Now playing");
                shell.flip("Wallpaper on the lock screen");
                shell.pick("Panels' stretch", "Jelly");
                shell.pick("Glow", "Around the window");
            }
        },
        {
            wait: "the glow to be saved",
            until: () => shell.shown("Glow") === "Around the window" && SuccubiEffects.values.glow === "around" && !SuccubiEffects.busy,
            then: () => {
                for (const name of ["Clock", "Music bars", "Now playing", "Wallpaper on the lock screen", "Hide the bars behind windows"])
                    shell.expect(name, shell.state(name), "on");
                shell.expect("stretch", shell.shown("Panels' stretch"), "Jelly");
                shell.expect("the clock's place", shell.shown("Clock's place"), "Bottom right");
                shell.expect("the clock's size", shell.shown("Clock's size"), "Medium");
                shell.pick("Clock's place", "Centre");
                shell.pick("Clock's size", "Large");
                shell.flip("Frosted panel behind the clock");
                shell.flip("Hide the bars behind windows");
                shell.transition("Ink splash").clicked(null);
                shell.flip("Gradient border");
            }
        },
        {
            wait: "the border to be saved",
            until: () => shell.state("Gradient border") === "on",
            then: () => {
                shell.expect("the clock's place", shell.shown("Clock's place"), "Centre");
                shell.expect("the clock's size", shell.shown("Clock's size"), "Large");
                shell.expect("transition", shell.chosen(), "Ink splash");
                // Changed elsewhere (by hand in shell.json): shown here too.
                GlobalConfig.background.desktopClock.position = "top-left";
                shell.expect("the clock's place, changed elsewhere", shell.shown("Clock's place"), "Top left");
                // Every transition can be picked, and is the one saved.
                for (const name of transitions.transitions) {
                    GlobalConfig.background.wallpaperTransition = WallpaperTransition[name];
                    shell.expect(name, CUtils.enumToString(GlobalConfig.background, "wallpaperTransition"), name);
                }
                console.log(`TRANSITIONS ${transitions.transitions.join(" ")}`);
                shell.transition("Voronoi shatter").clicked(null);
                shell.pick("Windows not in use", "See-through");
            }
        },
        {
            wait: "see-through to be saved",
            until: () => SuccubiEffects.values.inactive === "see-through" && !SuccubiEffects.busy,
            then: () => shell.pick("Wobbly windows", "Jelly")
        },
        {
            wait: "the wobble to be saved",
            until: () => SuccubiEffects.values.wobble === "jelly" && !SuccubiEffects.busy,
            then: () => shell.flip("Motion blur")
        },
        {
            // Refused: the switch stays where it was.
            wait: "motion blur's refusal",
            until: () => shell.waited > 10 && !SuccubiEffects.busy,
            then: () => {
                shell.expect("motion blur", shell.state("Motion blur"), "off");
                // Wallpaper & style's own, for windows over each other.
                shell.expect("overlapping windows", shell.state("Overlapping windows"), "off");
                shell.flip("Overlapping windows");
            }
        },
        {
            wait: "the windows to be saved",
            until: () => shell.state("Overlapping windows") === "on",
            then: () => shell.flip("Overlapping windows")
        },
        {
            wait: "the windows' refusal",
            until: () => shell.waited > 10 && !SuccubiWindows.busy,
            then: () => {
                shell.expect("overlapping windows, refused", shell.state("Overlapping windows"), "on");
                // What Hyprland says of Alt+Tab, and that it's over.
                SuccubiWindows.heard("succubi-switcher 2 0xa,0xb,0xc");
                shell.expect("Alt+Tab's windows", `${SuccubiWindows.switching.join(" ")} at ${SuccubiWindows.current}`, "0xa 0xb 0xc at 1");
                SuccubiWindows.heard("something else 1 0xd");
                shell.expect("another's event", SuccubiWindows.switching.length, 3);
                SuccubiWindows.heard("succubi-switcher 0 ");
                shell.expect("Alt let go", SuccubiWindows.switching.length, 0);
                SuccubiWindows.heard("succubi-snap DP-1 60 10 900 1000");
                shell.expect("a window at the side", JSON.stringify(SuccubiWindows.snap), '{"monitor":"DP-1","x":60,"y":10,"width":900,"height":1000}');
                SuccubiWindows.heard("succubi-snap");
                shell.expect("and not any more", SuccubiWindows.snap, null);
                SuccubiWindows.heard("succubi-dragging yes");
                shell.expect("a window being dragged", SuccubiWindows.dragging, true);
                SuccubiWindows.heard("succubi-dragging");
                shell.expect("and let go of", SuccubiWindows.dragging, false);
            }
        },
        {
            // The settings are written a moment after they change.
            wait: "the shell to have saved its settings",
            until: () => shell.waited > 30,
            then: () => {}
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
        implicitWidth: 2100
        implicitHeight: 1500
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

        FunPage {
            id: fun

            x: 20
            y: 20
            width: 660
            height: 1460
            nState: NexusState {}
        }

        WallpaperAndStyle {
            id: style

            x: 1420
            y: 20
            width: 660
            height: 1460
            nState: NexusState {
                screen: Quickshell.screens[0]
            }
        }

        WallpaperTransitionPage {
            id: transitions

            x: 720
            y: 20
            width: 660
            height: 1460
            nState: NexusState {}
        }
    }
}
