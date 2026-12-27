//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the tray menu's test (tests/tray-menu.nix), in
// place of its own shell.qml: the bar's popouts alone, in a window. Once
// both of the test's tray icons are there it opens the menu of the one
// called "leaves". Then, as HOW says: it picks the menu's "Quit" the way
// a click does (HOW quit), or says the menu is open by making the file
// OPENED_MARK names, for the icon's program to do the rest. And it waits
// for that icon to go. The verdict
// is one line of the log, "RESULT ok" or "RESULT failed: ...". What the
// test is after is in the rest of the log: no line of the menu may have
// failed while its entries, and then its icon, went away.
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.modules.bar.popouts as Popouts

ShellRoot {
    id: shell

    property bool opened: false
    property bool sawEntries: false
    property bool leaving: false

    function finish(verdict: string): void {
        console.log(verdict);
        Qt.quit();
    }

    // What a click on an entry does (TrayMenu.qml): the entry is told,
    // and the popout that there's nothing to show any more.
    function pick(item: Item, text: string): bool {
        for (const child of item.children) {
            if (child.modelData?.text === text) {
                console.log(`PICKED ${text}`);
                child.modelData.triggered();
                popoutState.hasCurrent = false;
                return true;
            }
            if (shell.pick(child, text))
                return true;
        }
        return false;
    }

    function step(): void {
        const items = SystemTray.items.values;
        const there = id => items.some(i => i.id === id && i.hasMenu);
        if (!shell.opened) {
            if (there("leaves") && there("stays")) {
                popoutState.currentName = `traymenu${content.trayItemsToIndices["leaves"]}`;
                popoutState.hasCurrent = true;
                shell.opened = true;
            }
        } else if (!shell.sawEntries) {
            if (content.current?.currentItem?.hasChildren) {
                shell.sawEntries = true;
                console.log("MENU open, with its entries");
                if (Quickshell.env("HOW") === "quit")
                    shell.pick(content.current.currentItem, "Quit");
                else
                    Quickshell.execDetached(["touch", Quickshell.env("OPENED_MARK")]);
            }
        } else if (!there("leaves") && !shell.leaving) {
            shell.leaving = true;
            console.log("ICON gone");
            settle.start();
        }
    }

    Popouts.PopoutState {
        id: popoutState
    }

    FloatingWindow {
        implicitWidth: 500
        implicitHeight: 700
        visible: true

        Popouts.Content {
            id: content

            anchors.centerIn: parent
            popouts: popoutState
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: shell.step()
    }

    // After the icon went: what its going sets off has been said by then.
    Timer {
        id: settle

        interval: 2000
        onTriggered: shell.finish("RESULT ok")
    }

    Timer {
        interval: 60000
        running: true
        onTriggered: shell.finish(`RESULT failed: menu opened ${shell.opened}, entries seen ${shell.sawEntries}, ${SystemTray.items.values.length} icon(s) left`)
    }
}
