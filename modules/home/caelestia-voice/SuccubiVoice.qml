pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Talking to Claude and Gemini (`voice-assistant`, modules/apps/voice-assistant
// in SuccubiOS), for the dashboard's AI tab: who there is to talk to, what
// the conversation that's open is doing, how much of each one's limits is
// used and what was said before. The command does all of it; it writes what
// it's doing in a file, where what the last conversation left stays.
Singleton {
    id: root

    // [{ name, title, model, models: [{ name, model }], conversation }]:
    // `conversation` is how the one that Talk goes on with began. None on a
    // machine without the command, which has no AI tab then.
    property var assistants: []
    readonly property bool available: assistants.length > 0

    // The open conversation: whose, and "starting", "listening", "paused",
    // "sending" and "editing" (a message to be edited), "thinking", "speaking" or "waiting", which is for the message below;
    // "" with none.
    property string assistant: ""
    property string phase: ""
    readonly property bool open: phase !== ""
    readonly property bool recording: ["starting", "listening", "paused", "sending", "editing"].includes(phase)
    // The same of a message that's recorded while the assistant works, or
    // "sending" while it's turned into text; its words; and those it was
    // sent meanwhile and hasn't read yet.
    property string beside: ""
    property string adding: ""
    property string queued: ""
    // The words, while they're said too, and the answer. The last ones
    // stay when it's over.
    property string said: ""
    property string answer: ""
    property int seconds: 0
    // What it did on the computer: [{ what, state }], the state being
    // running, done, failed, refused or stopped.
    property var actions: []
    // What it waits to be allowed: { id, detail, reason, blocked }, or null.
    // `blocked` is what its own safety check had stopped already.
    property var request: null
    // Why it didn't work, and whether that's a muted microphone.
    property string problem: ""
    property bool muted: false

    // Whether answers are read out.
    property bool voice: true

    // What's being typed: which box has the keyboard, and what's in each.
    // Here, as the dashboard forgets everything when it closes.
    property string typing: ""
    property var drafts: ({})
    // The words of a recorded message, while they're edited before it's
    // sent, and whether that was asked for just now: the cursor goes there.
    readonly property bool editing: phase === "editing" || beside === "editing"
    property string edited: ""
    property bool editAsked: false

    // By name: { limits: [{ name, used (percent), resets (Unix time or null) }], error }
    property var usage: ({})
    property real usageAt: 0
    readonly property bool usageLoading: usageProc.running

    // [{ file, assistant, messages: [{ who, at, text }] }], the newest first.
    property var conversations: []
    readonly property bool historyLoading: historyProc.running

    function title(name: string): string {
        return assistants.find(a => a.name === name)?.title ?? name;
    }

    // Whether there can be another message now: with nothing open, or to the
    // one that's working. Talk not twice at a time.
    function canType(name: string): bool {
        return !open || (assistant === name && !recording);
    }
    function canTalk(name: string): bool {
        return canType(name) && beside === "";
    }

    // Detached: a conversation outlives a shell that restarts.
    function talk(name: string, fresh: bool): void {
        Quickshell.execDetached(["voice-assistant", name, "--message", ...(fresh ? ["--new"] : [])]);
    }

    function say(name: string, text: string): void {
        Quickshell.execDetached(["voice-assistant", name, `--text=${text}`]);
    }

    // Its last answer, once more.
    function again(name: string): void {
        Quickshell.execDetached(["voice-assistant", name, "--again"]);
    }

    function answerRequest(id: string, allowed: bool): void {
        Quickshell.execDetached(["voice-assistant", "--do", allowed ? "allow" : "deny", "--request", id]);
    }

    function pickModel(name: string, model: string): void {
        change([name, "--model", model]);
    }

    function goOn(conversation: var): void {
        change([conversation.assistant, "--open", conversation.file]);
    }

    function setVoice(on: bool): void {
        voice = on;
        change(["--do", on ? "unmute" : "mute"]);
    }

    function change(what: list<string>): void {
        changeProc.command = ["voice-assistant", ...what];
        changeProc.running = true;
    }

    // Ends the recording; its words can be changed until they're sent.
    function edit(): void {
        editAsked = true;
        act("edit");
    }
    function sendEdited(): void {
        if (edited.trim())
            Quickshell.execDetached(["voice-assistant", "--do", "send", `--text=${edited}`]);
    }

    // "pause" (and again to go on), "send", "discard", "stop" or
    // "unmute-microphone".
    function act(what: string): void {
        Quickshell.execDetached(["voice-assistant", "--do", what]);
    }

    function refreshUsage(): void {
        if (available)
            usageProc.running = true;
    }

    function refresh(): void {
        if (available)
            listProc.running = true;
        refreshHistory();
    }

    function refreshHistory(): void {
        if (available)
            historyProc.running = true;
    }

    Process {
        id: listProc

        running: true
        command: ["sh", "-c", "command -v voice-assistant > /dev/null && exec voice-assistant list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim())
                    return;
                const list = JSON.parse(text);
                root.assistants = list.assistants;
                root.voice = list.voice;
            }
        }
    }

    Process {
        id: changeProc

        onExited: root.refresh()
    }

    Process {
        id: usageProc

        command: ["voice-assistant", "usage"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim())
                    return;
                // One that couldn't be read just now keeps what it had.
                const usage = JSON.parse(text);
                let whole = true;
                for (const name in usage) {
                    if (!usage[name].error)
                        continue;
                    whole = false;
                    if (root.usage[name]?.limits.length > 0)
                        usage[name] = root.usage[name];
                }
                root.usage = usage;
                root.usageAt = whole ? Date.now() : 0;
            }
        }
    }

    Process {
        id: historyProc

        command: ["voice-assistant", "history"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim())
                    root.conversations = JSON.parse(text);
            }
        }
    }

    FileView {
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/voice-assistant.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const now = JSON.parse(text());
                // Before the box for them is there.
                if (!root.editing && now.phase === "editing")
                    root.edited = now.said;
                else if (!root.editing && now.recording === "editing")
                    root.edited = now.adding;
                root.assistant = now.assistant;
                root.said = now.said;
                root.answer = now.answer;
                root.seconds = now.seconds;
                root.problem = now.problem;
                root.beside = now.recording ?? "";
                root.adding = now.adding ?? "";
                root.queued = now.queued ?? "";
                root.muted = now.muted;
                // Only when they're news: both are lists to draw again.
                if (JSON.stringify(now.actions) !== JSON.stringify(root.actions))
                    root.actions = now.actions;
                if (now.request?.id !== root.request?.id)
                    root.request = now.request;
                const over = root.open && !now.phase;
                root.phase = now.phase;
                if (over) {
                    root.refreshUsage();
                    root.refresh();
                }
            } catch (e) {
                // Caught between two writes: the next one reloads it.
            }
        }
    }
}
