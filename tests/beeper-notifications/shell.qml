//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the test of "Messages only from Beeper"
// (tests/beeper-notifications.nix), in place of its own shell.qml: its
// notifications and the settings page with the switch. It sends itself
// notifications in the names of a few apps, with the switch off, on, and
// on with Beeper gone, and looks at which were kept. The verdict is one
// line of the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import qs.modules.nexus
import qs.modules.nexus.pages.services

ShellRoot {
    id: shell

    property list<string> problems: []
    property int at: 0
    property int waited: 0

    function send(when: string): void {
        for (const app of ["vesktop", "ZapZap", "Beeper", "testapp"])
            Quickshell.execDetached(["notify-send", "-a", app, `${app} ${when}`]);
        // One that only its .desktop file's name gives away.
        Quickshell.execDetached(["notify-send", "-a", "Electron", "-h", "string:desktop-entry:vesktop", `entry ${when}`]);
    }
    function kept(when: string, wanted: string): void {
        const got = Notifs.list.map(n => n.summary).filter(s => s.endsWith(` ${when}`)).map(s => s.split(" ")[0]).sort().join(" ");
        shell.expect(`kept, ${when}`, got, wanted);
    }
    function expect(what: string, got: var, wanted: var): void {
        console.log(`CHECK ${what}: ${got}`);
        if (`${got}` !== `${wanted}`)
            shell.problems.push(`${what}: ${got}, not ${wanted}`);
    }
    function row(item: Item): var {
        if (item.text === "Messages only from Beeper" && item.checked !== undefined)
            return item;
        for (const child of item.children) {
            const found = shell.row(child);
            if (found)
                return found;
        }
        return null;
    }

    // Each a turn of the timer; one that gives back false is asked again.
    readonly property list<var> steps: [
        // Asking for Notifs is what starts it, and with it the service that
        // takes the notifications.
        () => Notifs.loaded && SuccubiMessages.beeperRunning,
        () => {
            shell.expect("the switch on a new install", shell.row(page).checked, false);
            shell.send("off");
        },
        () => {},
        () => {
            shell.kept("off", "Beeper ZapZap entry testapp vesktop");
            GlobalConfig.notifs.beeperOnly = true;
            shell.expect("the switch, on", shell.row(page).checked, true);
            shell.send("on");
        },
        () => {},
        () => {
            shell.kept("on", "Beeper testapp");
            Quickshell.execDetached(["touch", Quickshell.env("BEEPER_ENDS")]);
        },
        () => !SuccubiMessages.beeperRunning,
        () => shell.send("closed"),
        () => {},
        () => {
            shell.kept("closed", "Beeper ZapZap entry testapp vesktop");
            console.log(shell.problems.length > 0 ? `RESULT failed: ${shell.problems.join("; ")}` : "RESULT ok");
            Qt.quit();
        }
    ]

    FloatingWindow {
        implicitWidth: 700
        implicitHeight: 900
        visible: true

        NotificationsPage {
            id: page

            anchors.fill: parent
            nState: NexusState {
                screen: Quickshell.screens[0]
            }
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            try {
                if (shell.steps[shell.at]() !== false)
                    shell.at++;
                else if (++shell.waited > 40)
                    throw new Error(`step ${shell.at} never came`);
            } catch (e) {
                console.log(`RESULT failed: ${e} ${e.stack}`);
                Qt.quit();
            }
        }
    }
}
