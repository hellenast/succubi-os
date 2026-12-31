//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the test of game mode's hold on the animations
// (tests/game-mode-animations.nix), in place of its own shell.qml: the
// daemon that sets the hold, and the lengths the shell's animations take,
// read with game mode off, on, and off again. The verdict is one line of
// the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State
import qs.components
import qs.components.controls
import qs.components.effects
import qs.daemons
import qs.modules.bar.popouts as Popouts

ShellRoot {
    id: shell

    readonly property list<string> names: ["small", "normal", "large", "extraLarge", "expressiveFastSpatial", "expressiveDefaultSpatial", "expressiveSlowSpatial", "expressiveFastEffects", "expressiveDefaultEffects", "expressiveSlowEffects"]
    property list<string> problems: []

    // Every length an animation can take: the tokens, the three shared
    // components as the shell's files use them, and the scale in effect.
    function lengths(): var {
        const found = {};
        for (const name of shell.names)
            found[name] = Tokens.anim.durations[name];
        found["Anim"] = anim.duration;
        found["CAnim"] = canim.duration;
        found["AnchorAnim"] = anchorAnim.duration;
        found["an Anim given a length"] = given.duration;
        found["the bar's popouts, a tray icon's menu among them"] = popouts.animLength;
        found["the scale in effect"] = Tokens.anim.durations.effectiveScale;
        return found;
    }

    function expect(what: string, found: var, check: var): void {
        for (const [name, value] of Object.entries(found)) {
            if (!check(name, value))
                shell.problems.push(`${what}: ${name} is ${value}`);
        }
        console.log(`LENGTHS ${what}: ${JSON.stringify(found)}`);
    }

    // What moves without end, or is drawn only for its looks.
    function extras(on: bool): void {
        const found = {
            "a spinner turns": spinner.animated,
            "a shadow is drawn": shadow.visible
        };
        for (const [name, value] of Object.entries(found)) {
            if (value !== on)
                shell.problems.push(`game mode ${on ? "off" : "on"}: ${name} is ${value}`);
        }
    }

    function run(): void {
        // What a popout turned into a window does (Popouts.Wrapper's
        // detach): from then on the popouts had a length of their own,
        // which game mode didn't reach.
        popouts.setAnims(true);
        popouts.setAnims(false);

        const before = shell.lengths();
        shell.expect("game mode off", before, (name, value) => value > 0);
        shell.extras(true);

        RuntimeState.gameMode = true;
        shell.expect("game mode on", shell.lengths(), (name, value) => value === 0);
        shell.extras(false);
        // The setting itself is as it was: the shell would save it.
        if (GlobalConfig.appearance.anim.durations.scale !== 1)
            shell.problems.push(`game mode on: the animation scale of the settings is ${GlobalConfig.appearance.anim.durations.scale}`);

        RuntimeState.gameMode = false;
        shell.expect("game mode off again", shell.lengths(), (name, value) => value === before[name]);
        shell.extras(true);

        console.log(shell.problems.length > 0 ? `RESULT failed: ${shell.problems.join("; ")}` : "RESULT ok");
        Qt.quit();
    }

    StillAnims {}

    Anim {
        id: anim
    }

    CAnim {
        id: canim
    }

    AnchorAnim {
        id: anchorAnim
    }

    // As many of the shell's files have them: a length of their own, from
    // the tokens.
    Anim {
        id: given

        duration: Tokens.anim.durations.expressiveSlowEffects * 2
    }

    FloatingWindow {
        implicitWidth: 200
        implicitHeight: 200
        visible: true

        Popouts.Wrapper {
            id: popouts

            screen: Quickshell.screens[0]
            offsetScale: 0
        }

        LoadingIndicator {
            id: spinner
        }

        Elevation {
            id: shadow

            level: 1
        }
    }

    Timer {
        interval: 2000
        running: true
        onTriggered: shell.run()
    }
}
