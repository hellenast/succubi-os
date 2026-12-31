//@ pragma Env QS_NO_RELOAD_POPUP=1

// What the shell starts in the AI tab's test (tests/voice-tab.nix), in
// place of its own shell.qml: the dashboard in a window, and a list of
// steps that presses the tab's buttons and looks at what it shows. The
// verdict is one line of the log, "RESULT ok" or "RESULT failed: ...".
import QtQuick
import Quickshell
import Caelestia.Scheme
import qs.components
import qs.components.filedialog
import qs.services
import qs.modules.dashboard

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
    function named(name: string): var {
        return shell.find(dashboard, item => item.objectName === name);
    }
    function shows(text: string): bool {
        return shell.find(dashboard, item => item.visible && item.text === text) !== null;
    }
    function button(name: string): string {
        const button = shell.named(name);
        return button?.visible ? `${button.text}${button.disabled ? ", disabled" : ""}` : "not there";
    }
    function talking(): string {
        const all = [];
        shell.find(dashboard, item => {
            if (item.speaking === true)
                all.push(item.icon);
            return false;
        });
        return all.join(" ");
    }
    function model(): string {
        const all = [];
        shell.find(dashboard, item => {
            if (item.current === true && item.objectName.startsWith("model-"))
                all.push(item.text);
            return false;
        });
        return all.join(" ");
    }
    function expect(what: string, got: var, wanted: var): void {
        console.log(`CHECK ${what}: ${got}`);
        if (got !== wanted)
            problems.push(`${what} is '${got}', not '${wanted}'`);
    }
    // Whether all of it is inside the panel, and none of its text cut off.
    function fits(name: string): bool {
        const item = shell.named(name);
        const at = item.mapToItem(dashboard, 0, 0);
        return item.height > 0 && at.x >= 0 && at.y >= 0 && at.x + item.width <= dashboard.width && at.y + item.height <= dashboard.height;
    }
    function cut(): string {
        const all = [];
        shell.find(dashboard, item => {
            if (item.truncated === true && item.visible && !item.mayBeCut)
                all.push(item.text);
            return false;
        });
        return all.join(", ");
    }
    // To see it: with PICTURES set, on a GPU. The software drawing the
    // test does in the sandbox leaves out everything inside the tabs.
    function picture(name: string): void {
        if (!Quickshell.env("PICTURES"))
            return;
        backdrop.grabToImage(result => result.saveToFile(`${Quickshell.env("VOICE")}/${name}.png`));
    }
    function end(): void {
        console.log(problems.length > 0 ? `RESULT failed: ${problems.join("; ")}` : "RESULT ok");
        Qt.quit();
    }

    readonly property list<var> steps: [
        {
            wait: "the tab",
            until: () => dashboard.dashboardTabs.length === 5,
            then: () => {
                shell.expect("the last tab", dashboard.dashboardTabs[4].text, "AI");
                state.dashboardTab = 4;
            }
        },
        {
            wait: "the usage",
            until: () => shell.waited > 12 && shell.shows("5 hours: 30%"),
            then: () => {
                shell.expect("when it's over", shell.shows("resets in 2h 0m"), true);
                shell.expect("the week", shell.shows("resets in 6 days"), true);
                shell.expect("Gemini's", shell.shows("Usage: Couldn't be read. Is it logged in?"), true);
                for (const name of ["pause", "send", "discard", "beside-send", "stop", "again", "unmute"])
                    shell.expect(name, shell.button(name), "not there");
                for (const name of ["type-claude", "type-gemini", "message"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.expect("Claude's conversation", shell.named("conversation-claude").text.startsWith("Goes on: How many days"), true);
                shell.expect("Gemini's", shell.named("conversation-gemini").text, "A new conversation");
                shell.expect("the model", shell.model(), "Opus Neon");
                shell.named("model-opus").clicked(); // it's that one already
                shell.named("model-sonnet").clicked();
            }
        },
        {
            wait: "the other model",
            until: () => shell.model() === "Sonnet Neon",
            then: () => shell.named("voice").clicked()
        },
        {
            wait: "the voice to be off",
            until: () => shell.waited > 5 && shell.button("voice") === "Voice off",
            then: () => shell.named("voice").clicked()
        },
        {
            wait: "a word that's typed",
            until: () => shell.waited > 5 && shell.button("voice") === "Voice on",
            then: () => {
                const field = shell.named("type-claude");
                field.focus = true;
                shell.expect("the keyboard is asked for", SuccubiVoice.typing, "claude");
                field.text = " ";
                field.accepted();
                field.text = "Open ~/a file.txt";
                shell.expect("it's kept", SuccubiVoice.drafts.claude, "Open ~/a file.txt");
                field.accepted();
                shell.expect("sent", field.text, "");
                shell.expect("the keyboard is given back", SuccubiVoice.typing, "");
                shell.expect("nobody talking", shell.talking(), "");
                shell.expect("text that's cut off", shell.cut(), "");
                shell.picture("idle");
            }
        },
        {
            // Both start a command: pressed at once, either can be first.
            wait: "that one to be on its way",
            until: () => shell.waited > 8,
            then: () => shell.named("talk-claude").clicked()
        },
        {
            wait: "the words while they're said",
            until: () => shell.named("said").text === "Open the browser and",
            then: () => {
                shell.expect("status", shell.named("status").text, "Claude is listening · 0:03");
                shell.expect("Claude's button", shell.button("talk-claude"), "Talk, disabled");
                // It would throw away what's being recorded.
                shell.expect("Gemini's button", shell.button("talk-gemini"), "Talk, disabled");
                const field = shell.named("type-gemini");
                field.text = "For later";
                field.accepted();
                shell.expect("typed meanwhile", field.text, "For later");
                field.text = "";
                shell.expect("pause", shell.button("pause"), "Pause");
                shell.expect("send", shell.button("send"), "Send");
                shell.expect("discard", shell.button("discard"), "Discard");
                shell.expect("stop", shell.button("stop"), "not there");
                for (const name of ["message", "status", "said", "send", "discard"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.expect("room for the words", shell.named("message").height > 120, true);
                shell.picture("listening");
                shell.named("pause").clicked();
            }
        },
        {
            wait: "the pause",
            until: () => shell.button("pause") === "Resume",
            then: () => {
                shell.expect("status", shell.named("status").text, "Paused · 0:03");
                shell.named("pause").clicked();
            }
        },
        {
            wait: "it to go on",
            until: () => shell.named("said").text === "Open the browser and play",
            then: () => {
                shell.expect("edit", shell.button("edit"), "Edit");
                shell.named("edit").clicked();
            }
        },
        {
            wait: "the words to edit",
            until: () => shell.waited > 5 && shell.named("edit-message")?.text === "Open the browser and play some music.",
            then: () => {
                const box = shell.named("edit-message");
                shell.expect("status", shell.named("status").text, "Edit your message, then send it");
                shell.expect("the keyboard is asked for", SuccubiVoice.typing, "message");
                shell.expect("the words aren't there twice", shell.named("said").visible, false);
                for (const name of ["pause", "edit"])
                    shell.expect(name, shell.button(name), "not there");
                for (const name of ["edit-message", "send", "discard"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.expect("text that's cut off", shell.cut(), "");
                box.text = " ";
                shell.expect("nothing to send", shell.button("send"), "Send, disabled");
                box.text = "Open the browser and play Chopin.";
                shell.expect("send", shell.button("send"), "Send");
                shell.picture("editing");
            }
        },
        {
            wait: "its picture",
            until: () => shell.waited > 5,
            then: () => shell.named("send").clicked()
        },
        {
            wait: "what it asks",
            until: () => shell.waited > 10 && shell.button("allow") === "Allow once",
            then: () => {
                shell.expect("status", shell.named("status").text, "Claude asks to do this:");
                shell.expect("the keyboard is given back", SuccubiVoice.typing, "");
                shell.expect("all of it", shell.named("request-detail").text, "rm -r old\nrm -r older");
                shell.expect("why", shell.named("request-reason").text, "It deletes files");
                for (const name of ["allow", "deny", "request-detail"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.picture("asking");
                shell.named("deny").clicked();
            }
        },
        {
            wait: "the next one",
            until: () => shell.named("request-detail").text === "git push --force",
            then: () => shell.expect("a click meant for the last one", shell.button("allow"), "Allow once, disabled")
        },
        {
            wait: "it to take an answer",
            until: () => shell.button("allow") === "Allow once",
            then: () => {
                shell.expect("status", shell.named("status").text, "Claude's safety check stopped this. Allow it anyway?");
                shell.named("allow").clicked();
            }
        },
        {
            wait: "the answer",
            until: () => shell.waited > 8 && shell.talking() !== "",
            then: () => {
                shell.expect("who's talking", shell.talking(), "emergency");
                shell.expect("answer", shell.named("answer").text, "Your browser is on its way.");
                shell.expect("pause", shell.button("pause"), "not there");
                shell.expect("stop", shell.button("stop"), "Stop");
                shell.expect("the other one's button", shell.button("talk-gemini"), "Talk, disabled");
                shell.expect("what it asked is gone", shell.named("request").visible, false);
                shell.expect("what it did", shell.shows("zen-beta --new-window https://example.com/"), true);
                shell.expect("what it didn't", shell.shows("rm -r old (refused)"), true);
                shell.picture("speaking");
                // One that's typed, while it's at it.
                const field = shell.named("type-claude");
                field.text = "And lower the volume";
                field.accepted();
                shell.expect("sent meanwhile", field.text, "");
            }
        },
        {
            wait: "it to be shown as not read",
            until: () => shell.shows("Not read yet: And lower the volume"),
            then: () => {
                shell.expect("Talk while it works", shell.button("talk-claude"), "Talk");
                shell.named("talk-claude").clicked();
            }
        },
        {
            wait: "the words of the next message",
            until: () => shell.waited > 5 && shell.named("adding").text === "Something by Chopin",
            then: () => {
                shell.expect("status", shell.named("status").text, "Claude is working on it...");
                shell.expect("the message's", shell.named("beside-status").text, "Your next message · 0:02");
                shell.expect("not twice", shell.button("talk-claude"), "Talk, disabled");
                shell.expect("the first one's buttons", shell.button("send"), "not there");
                shell.expect("stop", shell.button("stop"), "Stop");
                for (const name of ["beside-status", "beside-pause", "beside-send", "beside-discard", "stop", "adding"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.expect("text that's cut off", shell.cut(), "");
                shell.picture("beside");
            }
        },
        {
            wait: "its picture",
            until: () => shell.waited > 5,
            then: () => shell.named("beside-discard").clicked()
        },
        {
            wait: "only that one to be dropped",
            until: () => shell.waited > 3 && !shell.named("beside").visible,
            then: () => {
                shell.expect("it goes on", shell.button("stop"), "Stop");
                shell.named("stop").clicked();
            }
        },
        {
            wait: "the end",
            until: () => shell.named("status").text === "Last message",
            then: () => {
                shell.expect("nobody talking", shell.talking(), "");
                shell.expect("the answer stays", shell.named("answer").text, "Your browser is on its way.");
                shell.expect("again", shell.button("again"), "Repeat");
                shell.named("again").clicked();
                shell.named("history").clicked();
            }
        },
        {
            wait: "the history",
            until: () => shell.waited > 5 && shell.shows("28 this year."),
            then: () => {
                shell.expect("both AIs'", shell.shows("Claude · 2026-12-29 10:00") && shell.shows("Gemini · 2026-12-30 14:24"), true);
                shell.picture("history");
                shell.named("search").text = "kernel LINUX";
            }
        },
        {
            wait: "the other conversation",
            until: () => shell.shows("Linux 6.18."),
            then: () => {
                shell.expect("history's button", shell.button("history"), "Back");
                shell.expect("only what was searched for", shell.shows("Gemini · 2026-12-30 14:24"), false);
                shell.expect("what it did", shell.shows("uname -r"), true);
                shell.named("search").text = "nothing like it";
                shell.expect("none", shell.shows("Nothing found") && !shell.named("go-on").visible, true);
                shell.named("search").text = "kernel";
                shell.named("go-on").clicked();
            }
        },
        {
            wait: "the conversation to be the one Talk goes on with",
            until: () => shell.named("conversation-claude").text === "Goes on: Which kernel is this?",
            then: () => {
                shell.expect("back", shell.button("talk-gemini"), "Talk");
                for (const name of ["new-gemini", "talk-gemini"])
                    shell.expect(`${name} is inside the panel`, shell.fits(name), true);
                shell.named("new-gemini").clicked();
            }
        },
        {
            wait: "what went wrong",
            until: () => shell.waited > 5 && shell.button("unmute") === "Unmute",
            then: () => {
                shell.expect("why", shell.named("problem").text.startsWith("Your microphone is muted."), true);
                shell.expect("text that's cut off", shell.cut(), "");
                shell.picture("problem");
                shell.named("unmute").clicked();
            }
        },
        {
            wait: "the pictures",
            until: () => shell.waited > 5 && shell.button("unmute") === "not there",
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
            shell.waited++;
            if (!there) {
                if (shell.waited > 150) {
                    shell.problems.push(`waited 15 s for ${step.wait}`);
                    shell.end();
                }
                return;
            }
            console.log(`STEP ${step.wait}: there`);
            shell.waited = 0;
            step.then();
            shell.at++;
            if (shell.at === shell.steps.length)
                shell.end();
        }
    }

    ScreenState {
        id: state

        modelData: Quickshell.screens[0]
        dashboard: true
    }

    FloatingWindow {
        implicitWidth: 1100
        implicitHeight: 700

        Rectangle {
            id: backdrop

            width: dashboard.implicitWidth
            height: dashboard.implicitHeight
            color: Colours.palette.surface

            Content {
                id: dashboard

                anchors.fill: parent
                screenState: state
                facePicker: FileDialog {
                    title: ""
                }
            }
        }
    }
}
