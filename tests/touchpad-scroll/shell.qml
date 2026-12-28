//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// What the shell starts in the touchpad scrolling test
// (tests/touchpad-scroll.nix), in place of its own shell.qml: the shell's
// two scrolling containers in a window, and fingers on them. Each step
// logs "CHECK <what>: ok" or "CHECK <what>: WRONG, ...", and the last line
// is "RESULT ok" or "RESULT failed". $LIST says which of the two.
import QtQuick
import Quickshell
import Caelestia
import Fingers
import qs.components.containers

ShellRoot {
    id: shell

    property bool failed: false
    property var target: flickable
    property real before
    property real wheelAngle

    function check(what: string, value: real, from: real, to: real): void {
        const fine = value >= from && value <= to;
        failed = failed || !fine;
        console.info(`CHECK ${what}: ${fine ? "ok" : "WRONG"}, ${value.toFixed(1)} (${from} to ${to})`);
    }

    // [what to do, how long to wait after it]
    property var steps: []

    function plan(name: string, list: var): void {
        const at = () => list.contentY - list.originY;
        const slide = (count, distance) => {
            for (let i = 0; i < count; i++)
                steps.push([() => Fingers.move(list, distance), 10]);
        };
        const rest = (what, from, to) => {
            steps.push([() => {}, 200]);
            steps.push([() => Fingers.up(list), 300]);
            steps.push([() => shell.check(`${name}, ${what}`, at() - shell.before, from, to), 0]);
        };
        const start = () => steps.push([() => {
            shell.before = at();
            Fingers.down(list);
        }, 10]);

        // 30 from the compositor is 120 on the list, less the first two
        // steps, which Qt spends on telling a drag. Resting first: no
        // glide.
        start();
        slide(20, 1.5);
        rest("the distance", 105, 121);

        // The same 30 in steps of under a pixel, each of which Qt rounds
        // to a twelfth of one: a tenth more, for these.
        start();
        slide(100, 0.3);
        rest("the distance, slowly", 110, 134);

        // And back up.
        start();
        slide(20, -1.5);
        rest("the distance, up", -121, -105);

        // Let go of while moving: on it goes, then stops.
        start();
        slide(20, 3);
        steps.push([() => {
            shell.before = at();
            Fingers.up(list);
        }, 2500]);
        steps.push([() => shell.check(`${name}, the glide`, at() - shell.before, 80, 1500), 0]);
        steps.push([() => shell.check(`${name}, moving after it`, list.moving ? 1 : 0, 0, 0), 0]);

        // Both ends hold, for fingers that leave on the move past one, for
        // fingers that rest there first, and for a glide that gets there.
        const ends = [["top", -1, () => 0], ["bottom", 1, () => list.contentHeight - list.height]];
        for (const [end, way, where] of ends) {
            for (const [how, pause, from] of [["moving", 0, 100], ["resting", 200, 100], ["gliding", 0, 700]]) {
                steps.push([() => list.contentY = list.originY + where() - way * from, 100]);
                start();
                slide(15, way * 10);
                steps.push([() => {}, pause]);
                steps.push([() => Fingers.up(list), 1500]);
                steps.push([() => shell.check(`${name}, at the ${end}, ${how}`, at() - where(), -0.5, 0.5), 0]);
            }
        }
        steps.push([() => list.contentY = list.originY, 200]);

        // A mouse wheel, as Qt has it: 4 times that would be past 200.
        steps.push([() => {
            shell.before = at();
            Fingers.notch(list);
        }, 1500]);
        steps.push([() => shell.check(`${name}, a wheel's notch`, at() - shell.before, 20, 150), 0]);
        steps.push([() => list.contentY = list.originY, 200]);
    }

    Component.onCompleted: {
        // The plugin with the filter, loaded by this as by the shell.
        console.info("CHECK plugin", CUtils.version);
        if (Quickshell.env("LIST") === "ListView")
            plan("ListView", listView);
        else
            plan("Flickable", flickable);

        // What goes by the angle gets it as it was.
        steps.push([() => Fingers.down(area), 10]);
        for (let i = 0; i < 20; i++)
            steps.push([() => Fingers.move(area, 1.5), 10]);
        steps.push([() => Fingers.up(area), 100]);
        steps.push([() => shell.check("the angle", shell.wheelAngle, -360, -360), 0]);
        timer.start();
    }

    Timer {
        id: timer

        interval: 1500
        onTriggered: {
            const step = shell.steps.shift();
            if (!step) {
                console.info(shell.failed ? "RESULT failed" : "RESULT ok");
                Qt.exit(shell.failed ? 1 : 0);
                return;
            }
            step[0]();
            interval = Math.max(1, step[1]);
            start();
        }
    }

    FloatingWindow {
        implicitWidth: 900
        implicitHeight: 400

        Row {
            anchors.fill: parent

            StyledFlickable {
                id: flickable

                width: 300
                height: 400
                contentHeight: 6000
                contentWidth: width

                Rectangle {
                    width: 300
                    height: 6000
                }
            }

            StyledListView {
                id: listView

                width: 300
                height: 400
                model: 150
                delegate: Rectangle {
                    width: 300
                    height: 40
                }
            }

            MouseArea {
                id: area

                width: 300
                height: 400
                onWheel: event => shell.wheelAngle += event.angleDelta.y
            }
        }
    }
}
