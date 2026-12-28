//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the launcher list's test
// (tests/launcher-list.nix), in place of its own shell.qml: the
// launcher's list of results and a search field, in a window, and a
// typist with no plan. Each round types a few keys (a letter more, one
// less, the lot deleted), some at once and some with a part of a moment
// between them, waits for the list to settle and looks at every line on
// show: each has to be the result for its place. The verdict is one line
// of the log, "RESULT ok" or "RESULT failed: ...".
//
// $SEED picks what's typed, so a run can be had again; $ROUNDS how many
// rounds; $GAME=1 holds the animations still, as game mode does.
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher

ShellRoot {
    id: shell

    // A generator with a seed, so that a run can be had again.
    property int seed: parseInt(Quickshell.env("SEED") || "1")
    function random(): real {
        seed = (seed * 1103515245 + 12345) % 2147483648;
        return seed / 2147483648;
    }

    property int rounds: parseInt(Quickshell.env("ROUNDS") || "40")
    property int round: 0
    property int keysLeft: 0
    property list<string> problems: []
    property string typed: ""

    readonly property real step: Tokens.sizes.launcher.itemHeight + list.spacing

    // The lines on show, top to bottom.
    function lines(): var {
        const out = [];
        for (const item of list.contentItem.children) {
            if (item.modelData === undefined || !item.visible || item.opacity < 0.01)
                continue;
            out.push({
                name: item.modelData?.name ?? "?",
                y: item.y
            });
        }
        return out.sort((a, b) => a.y - b.y);
    }

    // What's wrong with them: a line that isn't the result for its
    // place, or isn't at a place.
    function wrong(): string {
        const values = list.model.values;
        const shown = shell.lines();
        const bad = [];
        for (const line of shown) {
            const y = line.y - list.originY;
            const index = Math.round(y / shell.step);
            if (Math.abs(y - index * shell.step) > 1)
                bad.push(`${line.name} between places, at ${line.y}`);
            else if (values[index]?.name !== line.name)
                bad.push(`${line.name} at place ${index}, where ${values[index]?.name ?? "nothing"} belongs`);
        }
        if (Math.abs(list.contentY - list.originY) > 1)
            bad.push(`the list starts at ${list.contentY - list.originY}`);
        return bad.join("; ");
    }

    function key(): void {
        const r = shell.random();
        let text = search.text;
        if (r < 0.25 && text.length > 0)
            text = text.slice(0, -1);
        else if (r < 0.32)
            text = "";
        else
            text += "sovtebpk"[Math.floor(shell.random() * 8)];
        if (text.length > 4)
            text = text.slice(0, 1);
        search.text = text;
        shell.typed += `[${text}]`;
    }

    Timer {
        id: typing

        running: true
        repeat: true
        interval: 800
        onTriggered: {
            if (shell.keysLeft > 0) {
                shell.key();
                shell.keysLeft--;
                // The next key right away, or after a part of a transition.
                interval = shell.keysLeft > 0 ? Math.floor(shell.random() * shell.random() * 250) + 1 : 1500;
                return;
            }
            // Settled: look.
            if (shell.round > 0) {
                const bad = shell.wrong();
                console.log(`CHECK round ${shell.round} ${shell.typed}: ${bad || "fine"}`);
                if (bad)
                    shell.problems.push(`round ${shell.round}: ${bad}`);
            }
            if (shell.round === shell.rounds) {
                console.log(shell.problems.length > 0 ? `RESULT failed: ${shell.problems.length} of ${shell.rounds} rounds, the first ${shell.problems[0]}` : `RESULT ok (animations ${GlobalConfig.appearance.anim.durations.effectiveScale > 0 ? "moving" : "still"})`);
                Qt.quit();
                return;
            }
            shell.round++;
            shell.typed = "";
            // What game mode does to the animations
            // (home/caelestia-game-mode/StillAnims.qml).
            RuntimeState.gameMode = Quickshell.env("GAME") === "1";
            GlobalConfig.appearance.anim.durations.setStill(RuntimeState.gameMode);
            shell.keysLeft = 1 + Math.floor(shell.random() * 6);
            interval = 1;
        }
    }

    FloatingWindow {
        implicitWidth: 700
        implicitHeight: 700
        visible: true

        ScreenState {
            id: screenState

            modelData: Quickshell.screens[0]
            launcher: true
        }

        SearchBar {
            id: search

            x: 20
            y: 620
            width: 660
        }

        AppList {
            id: list

            x: 20
            y: 20
            width: 660
            search: search
            screenState: screenState
        }
    }
}
