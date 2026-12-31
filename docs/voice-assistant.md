# Voice assistant (`apps/voice-claude.nix`, `apps/voice-gemini.nix`)

Talk to Claude or Gemini out loud, hear the answer, and have them do things on the computer. Two modules, one for each; a machine can have either or both. The example machines leave them out: to have one, take it out of `disabledModules` in the machine's `variables.nix`, or switch it on in the settings window's Modules page.

## First-time setup

1. Log in to the assistant in a terminal, once: `claude` and `/login` for Claude (it needs a claude.ai subscription), `agy login` for Gemini. A conversation counts towards the same usage limits as working in the terminal does.
2. Open the dashboard (the panel at the top of the screen, with Media, Performance and Weather), go to its last tab, **AI**, and press **Talk**. If it says it can't hear anything, the microphone is muted: Ctrl+Alt+V opens the volume mixer.

## Using it

It's all in the **AI** tab.

- **Talk** records one message. Two rising notes: it's listening. Take as long as you like, a silence doesn't send it, and press **Send**. The answer is read out. Two falling notes: it's over.
- Talk again goes on with the same conversation, after a reboot too. The button next to it, a speech bubble with a plus, starts a new one.
- Your words show up while you say them. That's a first reading: the whole message is read once more when it's sent, so a word can still change.
- **Edit** ends the recording and lets you change that second reading before anything is sent: a name it misheard, a word too many. Enter or **Send** sends it as you left it, Shift+Enter starts a new line, **Discard** drops it. Nothing more can be recorded into it, only typed.
- **Pause** closes the microphone and keeps what was said, **Resume** goes on, **Discard** drops it. **Stop** cuts an answer short, or what the assistant is doing, and drops what waits for it.
- **While it works or talks**, Talk and the box take the next message. Talk makes it quiet at once, and it goes on working while you speak. Claude reads the message at its next step and works it into what it's doing. Gemini can't: it would start over and run its commands twice, so the message waits until it's done. Until it's read, it's there as **Not read yet**. Only to the one that's working: the other's Talk is off until then.
- **The box under each one** takes a message that's typed: a link, a name, or when talking isn't an option. Enter sends it, Escape leaves it. While there's a cursor in it the panel stays open, and it keeps what's typed if it's closed.
- **What it does** is listed under your words, each command as it runs it, with what failed or was refused.
- **When it needs permission**, the tab shows all of what it wants to do, with **Allow once** and **Deny**, and a notification says so. No answer in five minutes is a no. [More below](#what-they-may-do).
- **The model** is the lit name under each one's own: press another, or say "use Sonnet" as a message of its own. It stays until another is picked.
- **Voice on** switches the reading out off and on, also in the middle of an answer. **Repeat** reads the last one again, even with the voice off.
- The bars around an icon move while that assistant is talking, with whatever the computer is playing, as the Media tab's do.
- Closing the dashboard doesn't stop anything. A minute without a word does.
- **How much of the limits is used**, of the five hours and of the week, is for the whole account and not only for talking. It comes from `claude`'s and `agy`'s own usage commands, which use nothing up, when the tab opens and every five minutes while it's open.
- **History** has every conversation held with the voice assistant, with either one, and what was done in them. The search looks through all of what was said. **Go on with this one** makes it the one that Talk and the box go on with; the line under the models says which that is. Those in a terminal or an editor aren't there.

There's no keyboard shortcut. For one, bind `voice-assistant claude` (or `gemini`) to a key: started like that it goes back and forth without the tab, a second of silence sends what was said, it listens again after each answer, and the key again stops it.

## What they may do

They run commands as you do, in `claude`'s and `agy`'s auto mode: each judges by itself what's safe, and most things run without a question. What it isn't sure of waits for you in the AI tab. Claude's safety check doesn't ask but refuses; the tab then asks you, and **Allow once** tells Claude that you want exactly that action. The check still has the last word, and some things it never lets through. They're told to ask before anything that deletes, sends or buys something, since a word can be misheard. Nothing that needs `sudo` works, a deploy included: that takes your password.

Read the whole of what you allow: it's shown as it will run, and a long one scrolls. Auto mode is a judgement, not a wall. Don't leave one listening next to a video or to someone you wouldn't let use the keyboard.

## Voice messages through Beeper

"Send Ana a voice message that I'm ten minutes late": the assistant writes it, and it's sent in the assistant's voice as a voice message, on whatever network the chat is. With [Beeper Desktop](https://www.beeper.com/) open, connect it once in a terminal:

```sh
voice-assistant beeper connect
```

Beeper asks in the browser whether to allow it; `voice-assistant beeper disconnect` undoes that. It works with both assistants, and is apart from a Beeper connection that `claude` itself may have.

**Nothing is sent without your yes.** The AI tab shows who it goes to and every word of it, with **Allow once** and **Deny**; after 100 seconds without an answer it isn't sent. Look at the name: two people can share one. The person who gets it hears an artificial voice, not yours.

## What's kept, and what leaves the computer

- **Written down**: every conversation, both sides and what was done, one file each in `~/Documents/Assistant`, which only you can read.
- **The sound stays here.** Whisper turns your speech into text and Supertonic reads the answer out, in a calm woman's voice, both on this computer, and no recording is kept. The text goes to Anthropic or Google, as whatever is typed to `claude` or `agy` does.
- **Beeper**, once connected: finding a chat gives the assistant the names of the chats that match. The key to it is in `~/.local/state/voice-assistant/beeper.json`, which only you can read; whoever has it can read and write your messages.
- Claude Code deletes its own copy of a session after 30 days (`cleanupPeriodDays` in its settings). Going on with an older one starts a new session, which is told to read the file in `Assistant` first.

## Settings

In a module of the config repo ([getting-started.md](getting-started.md#modules-secrets-and-inputs-of-your-own)):

```nix
{
  succubios.voiceAssistant = {
    languages = [ "en-US" "pt-BR" ]; # what you speak: American English, Brazilian Portuguese or both (["en-US"] unless set)
    microphone = "bluez_input";     # part of the microphone's PipeWire name; the default input unless set, which is best for most
    speed = 1.35;                    # how fast it talks: 1 is the voice's own pace, 1.35 (unless set) a third faster
    assistants.claude.model = "claude-sonnet-5-6";
  };
}
```

The languages are also how it answers: in that country's words, and with its accent. `transcripts` is the folder the conversations go in, and `whisperUrl` a whisper.cpp server that already runs on the machine, to use instead of starting one for each conversation. `modules/apps/voice-assistant/default.nix` describes them all.

## Notes

- **Size**: with a GPU, Whisper's large-v3-turbo model is 1.6 GB, and the rest about 700 MB, 400 MB of it the voice. Without one it's the small model, 260 MB: lighter, and it mishears more. Whisper is only in memory during a conversation.
- **A Bluetooth headset** sounds like a phone call while it listens, and goes back after: Bluetooth has no microphone at full quality. A USB microphone avoids it.
- **On speakers**, it can't hear itself, as it doesn't listen while it speaks; for the same reason it's interrupted with Stop and not by talking over it.
- **When something fails**, the tab and a notification say what. A muted microphone has an **Unmute** button there. `~/.local/state/voice-assistant/<name>-errors.log` has what the assistant's command last printed.
