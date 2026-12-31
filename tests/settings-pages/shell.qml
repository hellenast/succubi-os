//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the settings pages' test
// (tests/settings-pages.nix), in place of its own shell.qml: the settings
// window's "Modules", "This computer" and "Updates" pages, side by side in a window,
// and a list of steps that does what a hand would (flips a switch, clicks
// a button) and looks at what the pages show afterwards. Before those, a
// look at the window's own list of pages: that each of the two is what
// its name there opens. The verdict is one line of the log, "RESULT ok"
// or "RESULT failed: ...".
import QtQuick
import Quickshell
import qs.services
import qs.modules.nexus
import qs.modules.nexus.pages

ShellRoot {
    id: shell

    property int at: 0
    property int waited: 0

    // The first thing in `item` that `wanted` says yes to.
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
    // A page's switch (DescribedSwitchRow), by its name.
    function row(page: Item, name: string): var {
        return shell.find(page, item => item.text === name && typeof item.toggled === "function" && item.note !== undefined);
    }
    // A row on show that's a button (a page's "Deploy", at its top), by
    // what it says.
    function rowButton(page: Item, name: string): var {
        return shell.find(page, item => item.visible && item.text === name && typeof item.clicked === "function" && item.subtext !== undefined);
    }
    // A button on show that's only that (the question's two).
    function button(page: Item, name: string): var {
        return shell.find(page, item => item.visible && item.text === name && typeof item.clicked === "function" && item.subtext === undefined);
    }
    // Whether the page shows these words somewhere.
    function says(page: Item, words: string): bool {
        return !!shell.find(page, item => item.visible && typeof item.text === "string" && item.text.includes(words));
    }
    // A click on a switch, as its row hears of one.
    function flip(page: Item, name: string): void {
        const row = shell.row(page, name);
        row.toggled(!row.checked);
    }
    function state(page: Item, name: string): string {
        const row = shell.row(page, name);
        return row ? `${row.checked ? "on" : "off"}${row.disabled ? ", disabled" : ""}${row.note ? `, "${row.note}"` : ""}${row.failed ? ", failed" : ""}` : "not there";
    }
    // Where the settings window lists a page by this name, and the title
    // of the page it makes for that place: the window has the names in
    // one list and the pages in another, matched by position.
    function listed(name: string): string {
        const index = PageRegistry.pages.findIndex(page => page.label === name);
        if (index < 0)
            return "not listed";
        const made = PageCompRegistry.pageComps[index].createObject(holder, {
            nState: listState
        });
        const title = made.currentItem?.title ?? "no page";
        made.destroy();
        return `${index - PageRegistry.pages.findIndex(page => page.label === "This computer")}: ${title}`;
    }

    // The Updates page's drop-down: what it shows, and a pick from its
    // menu, which keeps what was clicked before the page hears of it.
    function channelMenu(): var {
        return shell.find(updates, item => item.menuItems !== undefined && item.stateLayer !== undefined);
    }
    function pick(name: string): void {
        const menu = shell.channelMenu().menu;
        const item = menu.items.find(item => item.text === name);
        menu.active = item;
        menu.itemSelected(item);
    }
    function channelRow(): var {
        return shell.find(updates, item => item.label === "Update from");
    }

    // This computer's keyboard, the same way.
    function keyboardMenu(): var {
        return shell.find(computer, item => item.menuItems !== undefined && item.stateLayer !== undefined);
    }
    function pickKeyboard(name: string): void {
        const menu = shell.keyboardMenu().menu;
        const item = Array.from(menu.items).find(item => item.text === name);
        menu.active = item;
        menu.itemSelected(item);
    }

    function moduleRows(): int {
        let count = 0;
        shell.find(modules, item => {
            if (typeof item.toggled === "function" && item.note !== undefined)
                count++;
            return false;
        });
        return count;
    }

    // Each step: what it waits for, in words, the wait itself, and what
    // it does once that's so.
    readonly property list<var> steps: [
        {
            // A keyboard that's none of the common ones comes first.
            wait: "This computer to show its keyboard",
            until: () => shell.keyboardMenu()?.active?.text === "us altgr-intl",
            then: () => {
                shell.expect("the keyboards", shell.keyboardMenu().menu.items.length, 11);
                SuccubiSettings.hyprctl = Quickshell.env("HYPRCTL_STUB");
                shell.pickKeyboard("Portuguese (Brazil, ABNT2)");
            }
        },
        {
            wait: "the keyboard to be saved, and in use until a deploy",
            until: () => shell.says(computer, "In use now; deploy to keep it") && shell.says(computer, "Not on this computer yet: Keyboard"),
            then: () => {
                shell.expect("the keyboard", shell.keyboardMenu().active.text, "Portuguese (Brazil, ABNT2)");
                shell.expect("the keyboards, its own old one gone", shell.keyboardMenu().menu.items.length, 10);
                shell.pickKeyboard("French");
            }
        },
        {
            // Refused: why, and the menu back on what's saved.
            wait: "the refusal to show under the keyboard",
            until: () => shell.says(computer, "sets the keyboard some other way") && shell.keyboardMenu().active?.text === "us altgr-intl",
            then: () => shell.expect("nothing waiting", shell.says(computer, "Not on this computer yet: Keyboard"), false)
        },
        {
            // Every module the command lists, as it has them.
            wait: "the Modules page to list the five modules",
            until: () => shell.moduleRows() === 5 && shell.says(modules, "Nothing to deploy"),
            then: () => {
                // In the window's list: This computer, then Modules, then
                // Updates, each opening its own page.
                shell.expect("what This computer opens", shell.listed("This computer"), "0: This computer");
                shell.expect("what Modules opens", shell.listed("Modules"), "1: Modules");
                shell.expect("what Updates opens", shell.listed("Updates"), "2: Updates");
                shell.expect("as many names as pages", PageRegistry.pages.length, PageCompRegistry.pageComps.length);
                // Wallpaper & style has both Wallpapers and Colours buttons.
                const style = wallpaperAndStyle.createObject(holder);
                const has = name => !!shell.find(style, item => item.text === name && typeof item.clicked === "function");
                shell.expect("the Wallpapers button", has("Wallpapers"), true);
                shell.expect("the Colours button", has("Colours"), true);
                style.destroy();
                shell.expect("steam", shell.state(modules, "gaming/steam"), "on");
                shell.expect("vr", shell.state(modules, "gaming/vr"), "on");
                shell.expect("the secrets, on a computer with no age key", shell.state(modules, "system/secrets"), `off, disabled, "Can't be switched on: this computer has no age key (/var/lib/sops-nix/key.txt)"`);
                shell.expect("what needs the secrets", shell.state(modules, "network/protonvpn"), `off, disabled, "Can't be switched on: needs system/secrets"`);
                for (const group of ["System", "Desktop session", "Gaming", "Network"])
                    shell.expect(`the group ${group}`, shell.says(modules, group), true);
                shell.flip(modules, "gaming/steam");
            }
        },
        {
            // Off, with what needs it, and waiting for a deploy.
            wait: "steam and vr to be off",
            until: () => shell.state(modules, "gaming/steam").startsWith("off") && shell.state(modules, "gaming/vr").startsWith("off"),
            then: () => {
                shell.expect("steam", shell.state(modules, "gaming/steam"), `off, "Goes with the next deploy"`);
                shell.expect("vr", shell.state(modules, "gaming/vr"), `off, "Goes with the next deploy"`);
                shell.expect("what's waiting", shell.says(modules, "Not on this computer yet: gaming/steam, gaming/vr"), true);
                shell.flip(modules, "gaming/vr");
            }
        },
        {
            // Back on, with what it needs: nothing left to deploy.
            wait: "vr and steam to be back on",
            until: () => shell.state(modules, "gaming/steam") === "on" && shell.state(modules, "gaming/vr") === "on",
            then: () => {
                shell.expect("nothing waiting", shell.says(modules, "Nothing to deploy"), true);
                shell.flip(modules, "desktop/audio");
            }
        },
        {
            // What the command refuses, in its words, under the switch.
            wait: "the refusal to show under audio",
            until: () => shell.state(modules, "desktop/audio").includes("failed"),
            then: () => {
                shell.expect("audio", shell.state(modules, "desktop/audio"), `on, "Desktop/audio can't be left out: a module that's always installed needs it", failed`);
                shell.flip(modules, "gaming/steam");
            }
        },
        {
            wait: "steam to be off again, and the page's Deploy to be there",
            until: () => shell.state(modules, "gaming/steam").startsWith("off") && !!shell.rowButton(modules, "Deploy"),
            then: () => {
                // The refusal is gone with the next change that worked.
                shell.expect("audio", shell.state(modules, "desktop/audio"), "on");
                shell.rowButton(modules, "Deploy").clicked(null);
            }
        },
        {
            wait: "the Modules page to say it's deploying",
            until: () => shell.says(modules, "Deploying..."),
            then: () => shell.expect("This computer, while that's on its way", shell.state(computer, "Low-end PC"), "off, disabled")
        },
        {
            // No deploy is really running: the shell stops waiting for
            // one after a while.
            wait: "the deploy that never started to be given up on",
            until: () => !SuccubiUpdates.deploying && shell.state(computer, "Low-end PC") === "off",
            then: () => {
                shell.expect("no question before the switch is flipped", shell.says(computer, "Deploy now to apply it?"), false);
                shell.flip(computer, "Low-end PC");
            }
        },
        {
            // The question, right after the switch.
            wait: "the low-end switch to be on, and the question under it",
            until: () => shell.state(computer, "Low-end PC") === "on" && shell.says(computer, "Deploy now to apply it?"),
            then: () => {
                shell.expect("what the question says", shell.says(computer, "The low-end settings go on with a deploy"), true);
                shell.expect("what's waiting", shell.says(computer, "Not on this computer yet: Low-end PC, Modules"), true);
                shell.button(computer, "Later").clicked();
            }
        },
        {
            // Later: no question, and the switch says what's waiting.
            wait: "the question to go",
            until: () => !shell.says(computer, "Deploy now to apply it?"),
            then: () => {
                shell.expect("the switch", shell.state(computer, "Low-end PC"), `on, "On with the next deploy"`);
                shell.flip(computer, "Low-end PC");
            }
        },
        {
            // Back to what the system runs: nothing to ask.
            wait: "the low-end switch to be off again",
            until: () => shell.state(computer, "Low-end PC") === "off",
            then: () => {
                shell.expect("no question for a change back", shell.says(computer, "Deploy now to apply it?"), false);
                shell.flip(computer, "Low-end PC");
            }
        },
        {
            wait: "the question again",
            until: () => shell.state(computer, "Low-end PC") === "on" && shell.says(computer, "Deploy now to apply it?"),
            then: () => shell.button(computer, "Deploy").clicked()
        },
        {
            // Deploy: the question goes, and the deploy is on its way.
            wait: "the question to go, and the page to say it's deploying",
            until: () => !shell.says(computer, "Deploy now to apply it?") && shell.says(computer, "Deploying..."),
            then: () => {
                shell.expect("the switch, while that's on its way", shell.state(computer, "Low-end PC"), `on, disabled, "On with the next deploy"`);
                shell.expect("the channel, while that's on its way", shell.channelRow().enabled, false);
            }
        },
        {
            wait: "that deploy to be given up on too, and the channel to be free",
            until: () => !SuccubiUpdates.deploying && shell.channelRow().enabled,
            then: () => {
                shell.expect("the channel", shell.channelMenu().active.text, "Stable");
                shell.expect("the page's Deploy, with nothing waiting", shell.button(updates, "Deploy").disabled, true);
                shell.pick("Unstable");
            }
        },
        {
            // Saved, and waiting for a deploy no commit asks for.
            wait: "the page to be ready to switch to unstable",
            until: () => shell.says(updates, "Ready to switch to unstable") && shell.channelRow().enabled,
            then: () => {
                shell.expect("the channel", shell.channelMenu().active.text, "Unstable");
                shell.expect("what it means", shell.says(updates, "things may break"), true);
                shell.expect("the page's Deploy", shell.button(updates, "Deploy").disabled, false);
                shell.pick("Stable");
            }
        },
        {
            // GitHub out of reach: why, and the drop-down back on what's saved.
            wait: "the refusal to show under the channel",
            until: () => shell.says(updates, "Couldn't get the stable SuccubiOS from GitHub, so nothing was changed"),
            then: () => {
                shell.expect("the channel", shell.channelMenu().active.text, "Unstable");
                shell.button(updates, "Deploy").clicked();
            }
        },
        {
            wait: "the Updates page to say it's deploying",
            until: () => shell.says(updates, "Deploying..."),
            then: () => shell.expect("the channel, while that's on its way", shell.channelRow().enabled, false)
        }
    ]

    property list<string> problems: []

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
                // Half a minute for any one of them: the longest is the
                // shell giving up on a deploy, a quarter of one.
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

    Component {
        id: wallpaperAndStyle

        WallpaperAndStyle {
            nState: NexusState {
                screen: Quickshell.screens[0]
            }
        }
    }

    FloatingWindow {
        implicitWidth: 2100
        implicitHeight: 900
        visible: true

        // Where the pages of `listed` are made, out of sight.
        Item {
            id: holder

            visible: false
            width: 600
            height: 600

            NexusState {
                id: listState
            }
        }

        ModulesPage {
            id: modules

            x: 20
            y: 20
            width: 660
            height: 860
            nState: NexusState {}
        }

        ThisComputerPage {
            id: computer

            x: 720
            y: 20
            width: 660
            height: 860
            nState: NexusState {}
        }

        UpdatesPage {
            id: updates

            x: 1420
            y: 20
            width: 660
            height: 860
            nState: NexusState {}
        }
    }
}
