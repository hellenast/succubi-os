//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the lock screen's notification test
// (tests/lock-notifications.nix), in place of its own shell.qml: the
// lock screen's notification list alone, in a window, and after a while a
// check that every notification's line is where it should be. The verdict
// is one line of the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import qs.daemons
import qs.modules.lock

ShellRoot {
    id: shell

    // How many lines there should be, and how long to give them to
    // settle.
    readonly property int expected: parseInt(Quickshell.env("EXPECT_LINES") || "3")
    readonly property int settle: parseInt(Quickshell.env("SETTLE_MS") || "5000")

    // The lines: the items a notification was handed to.
    function lines(item: Item, found: list<Item>): list<Item> {
        for (const child of item.children) {
            if (child.modelData?.summary !== undefined)
                found.push(child);
            else
                shell.lines(child, found);
        }
        return found;
    }

    function check(): void {
        const found = shell.lines(dock, []);
        found.sort((a, b) => a.mapToItem(dock, 0, 0).y - b.mapToItem(dock, 0, 0).y);
        const problems = [];
        if (found.length !== shell.expected)
            problems.push(`${found.length} lines, not ${shell.expected}`);

        let above = null;
        for (const line of found) {
            const name = `"${line.modelData.summary}"`;
            const top = Math.round(line.mapToItem(dock, 0, 0).y);
            const height = Math.round(line.height);
            const text = Math.round(line.implicitHeight);
            console.log(`LINE ${name} top=${top} height=${height} text=${text} opacity=${line.opacity}`);

            if (text <= 0)
                problems.push(`${name} has no text to measure`);
            if (height < text)
                problems.push(`${name} is ${height} high, and its text ${text}`);
            if (line.opacity < 1)
                problems.push(`${name} is at opacity ${line.opacity}`);
            if (above && top < above.bottom)
                problems.push(`${name} starts at ${top}, over ${above.name}, which ends at ${above.bottom}`);
            above = { name, bottom: top + Math.max(height, text) };
        }

        console.log(problems.length > 0 ? `RESULT failed: ${problems.join("; ")}` : "RESULT ok");
        Qt.quit();
    }

    // Game mode's hold on the animations, as the shell itself has it:
    // with them at no length is how the lines once ended up in one place.
    StillAnims {}

    FloatingWindow {
        implicitWidth: 500
        implicitHeight: 700
        visible: true

        Item {
            anchors.fill: parent

            NotifDock {
                id: dock

                lock: null
            }
        }
    }

    Timer {
        interval: shell.settle
        running: true
        onTriggered: shell.check()
    }
}
