//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the test of the Wi-Fi password window
// (tests/wifi-password.nix), in place of its own shell.qml: that window,
// and a list of steps that types a password and clicks Connect as a hand
// would. The verdict is one line of the log, "RESULT ok" or "RESULT
// failed: ...".
import QtQuick
import Quickshell
import qs.services
import qs.modules.bar.popouts

ShellRoot {
    id: shell

    property int at: 0
    property int waited: 0
    property real since: 0
    property list<string> problems: []

    function find(test: var): var {
        let found = null;
        const look = item => {
            if (!found && test(item))
                found = item;
            for (const child of item.children)
                look(child);
        };
        look(dialog);
        return found;
    }
    function button(): var {
        return shell.find(item => item.connecting !== undefined && item.hasError !== undefined);
    }
    function connectWith(password: string): void {
        shell.find(item => item.objectName === "passwordContainer").passwordBuffer = password;
        shell.since = Date.now();
        shell.button().clicked();
    }
    function expect(what: string, got: var, wanted: var): void {
        console.log(`CHECK ${what}: ${got}`);
        if (got !== wanted)
            problems.push(`${what} is '${got}', not '${wanted}'`);
    }

    readonly property list<var> steps: [
        {
            wait: "the network to be there",
            until: () => Nmcli.networks.length === 1 && !!shell.button(),
            then: () => shell.connectWith("wrong")
        },
        {
            // Said as soon as it's known, not when the time is up.
            wait: "a wrong password to be refused",
            until: () => shell.button().hasError,
            then: () => {
                const took = (Date.now() - shell.since) / 1000;
                console.log(`CHECK seconds until it said so: ${took}`);
                shell.expect("it waited for the network's answer", took > 7, true);
                shell.expect("nothing still waits to give up", Nmcli.connectionCheckTimer.running, false);
            }
        },
        {
            wait: "the refused one to be forgotten",
            until: () => Nmcli.savedConnections.length === 0 && Date.now() - shell.since > 10000,
            then: () => shell.connectWith("far")
        },
        {
            wait: "a network out of reach to fail too",
            until: () => shell.button().hasError,
            then: () => {
                shell.expect("it waited for the network's answer", Date.now() - shell.since > 7000, true);
                shell.expect("nothing still waits to give up", Nmcli.connectionCheckTimer.running, false);
            }
        },
        {
            wait: "that one to be forgotten",
            until: () => Nmcli.savedConnections.length === 0 && Date.now() - shell.since > 10000,
            then: () => shell.connectWith("right")
        },
        {
            wait: "the right password to connect, or an error",
            until: () => shell.button().hasError || popoutState.currentName === "network",
            then: () => {
                shell.expect("an error", shell.button().hasError, false);
                shell.expect("the network that's connected", Nmcli.active?.ssid ?? "none", "Home");
            }
        }
    ]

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
                if (++shell.waited > 300) {
                    shell.problems.push(`never got ${step.wait} (networks: ${Nmcli.networks.length}, saved: ${Nmcli.savedConnections.length}, button: ${!!shell.button()})`);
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

    PopoutState {
        id: popoutState

        currentName: "wirelesspassword"
    }

    FloatingWindow {
        implicitWidth: 500
        implicitHeight: 500
        visible: true

        WirelessPassword {
            id: dialog

            popouts: popoutState
            network: ({
                    ssid: "Home",
                    bssid: "AA:BB:CC:DD:EE:FF",
                    isSecure: true
                })
        }
    }
}
