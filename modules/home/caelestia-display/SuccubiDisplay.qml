pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia

// The screens: what each is set to, what's being changed, and trying it
// through `succubi-display` (home/display), which has Hyprland go back by
// itself unless it's told to keep it. The settings window's Display page is
// what asks (modules/nexus/pages/DisplayPage.qml).
//
// A screen here is { name, title, modes, width, height, rate, x, y, scale,
// transform }: the mode's own width and height, before scale and rotation,
// and the rate as Hyprland lists it ("165.00").
Singleton {
    id: root

    // As Hyprland has them now, and as they'd be with the changes made on
    // the page.
    property var screens: []
    property var draft: []
    property bool edited: false
    readonly property bool changed: draft.some((screen, i) => line(screen) !== line(screens[i]))

    // Whether something was ever picked here, over the machine's own.
    property bool saved: false
    property bool trying: false
    property int left: 0
    readonly property bool busy: commandProc.running

    readonly property int seconds: 15

    // --- What there is to pick ---

    function resolutions(screen: var): var {
        const all = [];
        for (const mode of screen.modes)
            if (!all.some(other => other.width === mode.width && other.height === mode.height))
                all.push(mode);
        all.sort((a, b) => b.width * b.height - a.width * a.height);
        // The largest: a screen lists every old one it can still show.
        return all.filter((mode, i) => i < 8 || (mode.width === screen.width && mode.height === screen.height));
    }

    function rates(screen: var): var {
        const all = screen.modes.filter(mode => mode.width === screen.width && mode.height === screen.height).map(mode => mode.rate);
        return all.filter((rate, i) => all.indexOf(rate) === i).sort((a, b) => Number(b) - Number(a));
    }

    // Hyprland only has a scale that leaves whole pixels, in steps of
    // 1/120, and takes the nearest one for any other. These are the ones
    // nearest the usual steps.
    function fits(width: int, height: int, scale: real): bool {
        // Exactly, as Hyprland looks at it.
        return Number.isInteger(width / scale) && Number.isInteger(height / scale);
    }
    function nearestScale(width: int, height: int, wanted: real, reach: real): real {
        const middle = Math.round(wanted * 120);
        for (let i = 0; i <= reach * 120; i++)
            for (const step of [middle + i, middle - i])
                if (step > 0 && fits(width, height, step / 120))
                    return Number((step / 120).toFixed(6));
        return 0;
    }
    function scales(screen: var): var {
        const all = [screen.scale];
        for (const wanted of [1, 1.25, 1.5, 1.75, 2, 2.5, 3]) {
            const scale = nearestScale(screen.width, screen.height, wanted, 0.13);
            // Smaller than this and the settings window itself doesn't fit.
            const roomy = Math.max(screen.width, screen.height) / scale >= 960 && Math.min(screen.width, screen.height) / scale >= 540;
            if (scale > 0 && (roomy || scale === 1) && !all.includes(scale))
                all.push(scale);
        }
        return all.sort((a, b) => a - b);
    }

    // --- Changing it ---

    function change(name: string, changes: var): void {
        const index = draft.findIndex(screen => screen.name === name);
        if (index < 0 || trying || busy)
            return;
        const before = draft[index];
        const after = Object.assign({}, before, changes);
        if (after.width !== before.width || after.height !== before.height) {
            // The rate and the scale nearest the ones it had.
            const had = Number(before.rate);
            after.rate = rates(after).reduce((best, rate) => Math.abs(Number(rate) - had) < Math.abs(Number(best) - had) ? rate : best);
            after.scale = nearestScale(after.width, after.height, before.scale, 0.75) || 1;
        }
        const was = box(before);
        const is = box(after);
        let all = draft.map((screen, i) => i === index ? after : screen);
        if (was.width !== is.width || was.height !== is.height) {
            // What was to its right or under it stays there.
            all = all.map((screen, i) => {
                if (i !== index && screen.x >= was.x + was.width)
                    return Object.assign({}, screen, { x: screen.x + is.width - was.width });
                if (i !== index && screen.y >= was.y + was.height)
                    return Object.assign({}, screen, { y: screen.y + is.height - was.height });
                return screen;
            });
            all = arrange(all, index, true);
        }
        draft = all;
        edited = true;
    }

    // Where a screen was let go of on the page's map: it goes to the
    // nearest place next to another one.
    function move(name: string, x: real, y: real): void {
        const index = draft.findIndex(screen => screen.name === name);
        if (index < 0 || draft.length < 2 || trying || busy)
            return;
        const others = arrange(draft.filter((_, i) => i !== index), 0, false);
        const placed = Object.assign({}, draft[index], beside(Object.assign({}, draft[index], { x, y }), others));
        draft = fromCorner(draft.map((screen, i) => i === index ? placed : others.find(other => other.name === screen.name)));
        edited = true;
    }

    function undo(): void {
        draft = screens;
        edited = false;
    }

    // --- Next to each other ---
    //
    // The pointer only gets from one screen to another where they touch,
    // and Hyprland complains about screens that overlap.

    // The place a screen takes, scaled and rotated.
    function box(screen: var): var {
        const sideways = screen.transform % 2 === 1;
        const width = Math.round((sideways ? screen.height : screen.width) / screen.scale);
        const height = Math.round((sideways ? screen.width : screen.height) / screen.scale);
        return { x: screen.x, y: screen.y, width, height };
    }
    function shared(a: var, b: var): var {
        return {
            across: Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x),
            down: Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y)
        };
    }
    function overlap(a: var, b: var): bool {
        const { across, down } = shared(a, b);
        return across > 0 && down > 0;
    }
    function touch(a: var, b: var): bool {
        const { across, down } = shared(a, b);
        return (across === 0 && down > 0) || (down === 0 && across > 0);
    }

    // The nearest place for `screen` that touches one of `others` and
    // overlaps none. Lined up with an edge or the middle when it's close.
    function beside(screen: var, others: var): var {
        const own = box(screen);
        const boxes = others.map(box);
        let best = null;
        const consider = (x, y, linedUp) => {
            const place = Object.assign({}, own, { x: Math.round(x), y: Math.round(y) });
            if (boxes.some(other => overlap(place, other)))
                return;
            const distance = Math.hypot(place.x - own.x, place.y - own.y) - (linedUp ? 150 : 0);
            if (best === null || distance < best.distance)
                best = { x: place.x, y: place.y, distance };
        };
        // Along an edge: where it is, as far as it still touches enough
        // of it for the pointer to find.
        const along = (at, size, from, length, put) => {
            const enough = Math.min(size, length) / 4;
            put(Math.max(from - size + enough, Math.min(at, from + length - enough)), false);
            for (const linedUp of [from, from + length - size, from + (length - size) / 2])
                put(linedUp, true);
        };
        for (const other of boxes) {
            for (const x of [other.x - own.width, other.x + other.width])
                along(own.y, own.height, other.y, other.height, (y, linedUp) => consider(x, y, linedUp));
            for (const y of [other.y - own.height, other.y + other.height])
                along(own.x, own.width, other.x, other.width, (x, linedUp) => consider(x, y, linedUp));
        }
        return { x: best.x, y: best.y };
    }

    // Every screen next to another: the one at `first` stays, and of the
    // rest only those that overlap or touch nothing move.
    function arrange(all: var, first: int, corner: bool): var {
        const middle = screen => {
            const { x, y, width, height } = box(screen);
            return { x: x + width / 2, y: y + height / 2 };
        };
        const from = middle(all[first]);
        const far = screen => Math.hypot(middle(screen).x - from.x, middle(screen).y - from.y);
        const placed = [all[first]];
        for (const screen of all.filter((_, i) => i !== first).sort((a, b) => far(a) - far(b))) {
            const own = box(screen);
            const fine = placed.some(other => touch(own, box(other))) && !placed.some(other => overlap(own, box(other)));
            placed.push(fine ? screen : Object.assign({}, screen, beside(screen, placed)));
        }
        const inOrder = all.map(screen => placed.find(other => other.name === screen.name));
        return corner ? fromCorner(inOrder) : inOrder;
    }

    // The leftmost at 0 and the topmost at 0: X11 apps misplace their
    // menus on a screen that starts below it.
    function fromCorner(all: var): var {
        const x = Math.min(...all.map(screen => screen.x));
        const y = Math.min(...all.map(screen => screen.y));
        return all.map(screen => Object.assign({}, screen, { x: screen.x - x, y: screen.y - y }));
    }

    // --- Trying it ---

    // As `succubi-display try` takes it.
    function line(screen: var): string {
        return screen ? `${screen.name} ${screen.width}x${screen.height}@${screen.rate} ${screen.x}x${screen.y} ${screen.scale} ${screen.transform}` : "";
    }

    function run(command: list<string>): void {
        if (commandProc.running)
            return;
        commandProc.command = ["succubi-display", ...command];
        commandProc.running = true;
    }
    function tryOut(): void {
        if (changed && !trying)
            run(["try", ...draft.map(line)]);
    }
    function keep(): void {
        if (trying)
            run(["keep"]);
    }
    function goBack(): void {
        if (trying)
            run(["revert"]);
    }
    function reset(): void {
        if (!trying)
            run(["reset"]);
    }

    function over(): void {
        trying = false;
        edited = false;
        settle.restart();
    }

    function reload(): void {
        screensProc.running = true;
        savedProc.running = true;
    }

    // What Hyprland says of its screens, as this has them.
    function read(said: var): var {
        return said.filter(screen => !screen.disabled && (screen.mirrorOf ?? "none") === "none" && screen.width > 0).map(screen => {
            const { name, width, height, x, y, transform } = screen;
            const modes = [];
            for (const mode of screen.availableModes ?? []) {
                const found = mode.match(/^(\d+)x(\d+)@([\d.]+)Hz$/);
                if (found)
                    modes.push({ width: Number(found[1]), height: Number(found[2]), rate: found[3] });
            }
            // The one it's in, by the name the list has for it.
            const near = modes.filter(mode => mode.width === width && mode.height === height).sort((a, b) => Math.abs(Number(a.rate) - screen.refreshRate) - Math.abs(Number(b.rate) - screen.refreshRate))[0];
            let rate = near?.rate;
            if (!near || Math.abs(Number(near.rate) - screen.refreshRate) > 0.5) {
                rate = screen.refreshRate.toFixed(2);
                modes.push({ width, height, rate });
            }
            // The same number `scales` has for it: Hyprland's is rounded.
            const scale = nearestScale(width, height, screen.scale, 0.01) || screen.scale;
            const title = /^(eDP|LVDS|DSI)/.test(name) ? "Built-in screen" : (screen.model || name);
            return { name, title, modes, width, height, rate, x, y, scale, transform };
        });
    }

    Component.onCompleted: reload()

    // Hyprland takes a moment to have the screens in their new mode.
    Timer {
        id: settle

        interval: 1000
        onTriggered: root.reload()
    }

    // It's Hyprland that goes back, and its config read again says it did.
    // This is for the page, and for a Hyprland that says nothing.
    Timer {
        interval: 1000
        repeat: true
        running: root.trying
        onTriggered: {
            root.left--;
            if (root.left < -2)
                root.over();
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded" && root.trying)
                root.over();
            else if (["configreloaded", "monitoraddedv2", "monitorremovedv2"].includes(event.name))
                settle.restart();
        }

        target: Hyprland
    }

    Process {
        id: screensProc

        command: ["succubi-display", "screens"]
        stdout: StdioCollector {
            onStreamFinished: {
                let now;
                try {
                    now = root.read(JSON.parse(text));
                } catch (e) {
                    console.warn(`The screens couldn't be read: ${e}`);
                    return;
                }
                const names = all => all.map(screen => screen.name).join(" ");
                const same = names(now) === names(root.draft);
                if (!same || !root.edited) {
                    root.draft = now;
                    root.edited = false;
                }
                root.screens = now;
            }
        }
    }

    Process {
        id: savedProc

        command: ["succubi-display", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.saved = text.trim() !== ""
        }
    }

    Process {
        id: commandProc

        stderr: StdioCollector {
            id: refusal
        }
        onExited: code => {
            if (code !== 0)
                Toaster.toast("The screens weren't changed", refusal.text.trim().replace(/^succubi-display: /, ""), "monitor");
            if (command[1] !== "try") {
                root.over();
            } else if (code === 0) {
                root.left = root.seconds;
                root.trying = true;
                settle.restart();
            }
        }
    }
}
