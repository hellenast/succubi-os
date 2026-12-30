"""Talk to Claude or Gemini and hear the answer (docs/voice-assistant.md).

    voice-assistant ASSISTANT         start talking; again to stop, whatever
                                      it's doing
    voice-assistant ASSISTANT --new   the same, in a new conversation
    voice-assistant ASSISTANT --message
                                      one message: however long the pauses
                                      in it, it's sent when told to
    voice-assistant ASSISTANT --text TEXT
                                      one message that's typed
    voice-assistant ASSISTANT --again read its last answer out again
    voice-assistant ASSISTANT --model NAME
                                      the model that answers from now on
    voice-assistant ASSISTANT --open FILE
                                      go on with a written-down conversation
    voice-assistant --do pause|send|stop
                                      to the conversation that's open; pause
                                      again goes on recording
    voice-assistant --do allow|deny --request ID
                                      to what the assistant asks to do
    voice-assistant --do mute|unmute  whether answers are read out
    voice-assistant --do unmute-microphone
    voice-assistant list|usage|history
                                      for the shell's AI tab, as JSON: the
                                      assistants, how much of their limits is
                                      used, what was said

A conversation takes turns: a beep, you speak, a pause sends it, the answer
is read out, and it listens again. One process runs it; a second one started
by the key only passes the key press on to the first, and exits. What it's doing
is in $XDG_RUNTIME_DIR/voice-assistant.json, for the AI tab.

Hearing (Silero for when somebody speaks, Whisper for what they said) and
speaking (Supertonic) happen on this computer. The text goes to the assistant's
own command, `claude` or `agy`, with the login it has.
"""

import argparse
import array
import collections
import datetime
import fcntl
import json
import math
import os
import pathlib
import queue
import re
import select
import signal
import socket
import subprocess
import sys
import threading
import time
import unicodedata
import urllib.request
import uuid

RATE = 16000
CHUNK = 1024  # bytes: the 512 samples Silero takes at a time, 32 ms
CHUNK_SECONDS = CHUNK / 2 / RATE

END_OF_TURN = 1.0  # seconds of silence that send what was said
GIVE_UP = 15.0  # seconds without a word that end the conversation
LONGEST_TURN = 180.0
# The same for a message, which waits to be told.
GIVE_UP_MESSAGE = 60.0
LONGEST_MESSAGE = 600.0
MIC_WARM_UP = 2.0  # a Bluetooth headset sends silence while it switches over
STILL_WORKING = 8.0  # seconds without an answer until it says so
ANSWER_WITHIN = 300.0  # seconds until something nobody allowed is refused

PHRASES = {
    "en": {
        "working": "Working on it.",
        "failed": "Sorry, that didn't work. The details are in the notification.",
        "muted": "I can't hear anything. Your microphone may be muted.",
        "model": "Okay, using {}.",
        "allow": "I need your permission. It's in the AI tab.",
        "refused": "Okay, I won't.",
    },
    "pt": {
        "working": "Estou vendo isso.",
        "failed": "Desculpe, não funcionou. Os detalhes estão na notificação.",
        "muted": "Não estou ouvindo nada. Seu microfone pode estar mudo.",
        "model": "Certo, usando {}.",
        "allow": "Preciso da sua permissão. Está na aba AI.",
        "refused": "Certo, não vou fazer.",
    },
}
WHISPER_NAMES = {"english": "en", "portuguese": "pt"}
COMMON_WORDS = {
    "en": set("the and is are you your to of it in that this i for with was not on have what".split()),
    "pt": set("o os um uma e é de do da que você seu sua não em para com está foi eu isso no na".split()),
}
SWITCH_MODEL = re.compile(r"(?:please |por favor )?(?:use|switch to|usa|usar|mude para|muda para) (?:o |a |the )?(.+)")

INSTRUCTIONS = """\
You are a voice assistant on the user's Linux desktop (NixOS, Hyprland). What they say reaches you through \
speech recognition, and your answer is read aloud. Answer in the language they spoke, in short, plain \
sentences: no markdown, lists, code, paths or links unless they ask. A misheard word is likely: if a request \
is odd, or would delete, send, buy or publish something, say what you understood and ask before doing it. \
You can act on this computer. The home folder is {home}. Start a program so that it outlives you: \
systemd-run --user --collect -- PROGRAM. sudo needs a password you can't type, so never try it. If an action \
is blocked, say so instead of looking for a way around it. The user sees each thing you do on a panel, and is \
asked there to allow what needs their permission."""
# To an assistant that no longer has the conversation it goes on with.
EARLIER = " This goes on from an earlier conversation with the user, written down in {file}: read it first."


def log(*words):
    print(datetime.datetime.now().strftime("%H:%M:%S"), *words, file=sys.stderr, flush=True)


def notify(title, body=""):
    subprocess.run(["notify-send", "-a", "Voice assistant", title, body[:300]], check=False)


class Status:
    """What the conversation is doing, in a file the shell's AI tab watches.
    `phase` is starting, listening, paused, thinking or speaking, and empty
    with no conversation open: the rest is then what the last one left."""

    def __init__(self, path):
        self.path = path
        self.lock = threading.Lock()
        self.closed = False
        self.now = {"assistant": "", "phase": "", "said": "", "answer": "", "seconds": 0, "problem": "",
                    "muted": False, "actions": [], "request": None}  # fmt: skip
        try:
            self.now.update(json.loads(path.read_text()))
        except (OSError, ValueError):
            pass

    def set(self, **changes):
        with self.lock:
            if self.closed or all(self.now[name] == value for name, value in changes.items()):
                return
            self.now.update(changes)
            temporary = self.path.with_suffix(".tmp")
            temporary.write_text(json.dumps(self.now))
            temporary.replace(self.path)

    def close(self):
        self.set(phase="", request=None)
        self.closed = True


class Controls:
    """What the person pressed."""

    def __init__(self):
        self.stop = threading.Event()
        self.send = threading.Event()
        self.paused = threading.Event()
        self.answers = queue.Queue()  # (the request's id, whether it's allowed)

    def reset(self):
        self.send.clear()
        self.paused.clear()


# --- Text ---


def plain_words(text):
    """What was said, without case and punctuation, to compare it with."""
    text = unicodedata.normalize("NFC", text).lower()
    return " ".join(re.sub(r"[^\w\s.]|\.(?!\d)", " ", text).split())


def speakable(text):
    """An answer's text without what only makes sense on a screen."""
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"https?://\S+", "", text)
    text = re.sub(r"^\s*(?:[-*+]|#+|>)\s+", "", text, flags=re.M)
    text = re.sub(r"[*`#|]+|(?<!\w)_+|_+(?!\w)", "", text)
    # Emoji and other symbols, which would be spelled out.
    text = "".join(c for c in text if unicodedata.category(c) not in ("So", "Sk", "Cs", "Co"))
    text = " ".join(text.split())
    return text if re.search(r"\w", text) else ""


MONEY = re.compile(r"(R\$|US\$|\$|€|£) ?(\d+(?:[.,]\d{3})*)(?:[.,](\d\d))?(?!\d)")
# One, several, and the hundredths; "and" between them.
COINS = {
    "en": {"$": "dollar dollars cents", "R$": "real reais cents", "€": "euro euros cents", "£": "pound pounds pence",
           "and": "and"},
    "pt": {"$": "dólar dólares centavos", "R$": "real reais centavos", "€": "euro euros centavos",
           "£": "libra libras centavos", "and": "e"},
}  # fmt: skip


def spelled_out(text, lang):
    """What the voice gets wrong as it's written, in words: amounts of money
    and the ends of file names."""

    def money(found):
        sign, whole, part = found.groups()
        whole = re.sub(r"[.,]", "", whole)
        one, several, parts = COINS[lang][sign.removeprefix("US")].split()
        said = f"{whole} {one if whole == '1' else several}"
        return f"{said} {COINS[lang]['and']} {int(part)} {parts}" if part and int(part) else said

    text = MONEY.sub(money, text)
    return re.sub(r"(?<=\w)\.(?=[a-z]\w{0,4}\b)", " dot " if lang == "en" else " ponto ", text)


class Sentences:
    """Cuts text that arrives in pieces into sentences, leaving out code blocks."""

    END = re.compile(r"(?<=[.!?…])(?<!\b\d\.)[\"')\]*]*\s+|\n+")

    def __init__(self):
        self.rest = ""
        self.in_code = False

    def add(self, piece):
        self.rest += piece
        yield from self._cut()

    def flush(self):
        yield from self._cut()
        rest, self.rest = self.rest, ""
        if not self.in_code and speakable(rest):
            yield speakable(rest)

    def _cut(self):
        while True:
            fence = self.rest.find("```")
            if self.in_code:
                if fence < 0:
                    return
                self.rest = self.rest[fence + 3 :]
                self.in_code = False
                continue
            end = self.END.search(self.rest)
            if fence >= 0 and (end is None or fence < end.start()):
                before, self.rest = self.rest[:fence], self.rest[fence + 3 :]
                self.in_code = True
            elif end:
                before, self.rest = self.rest[: end.end()], self.rest[end.end() :]
            else:
                return
            if speakable(before):
                yield speakable(before)


def language_of(text, languages, otherwise):
    """Which of the languages a text is in, by its commonest words."""
    words = plain_words(text).split()
    scores = {lang: sum(word in COMMON_WORDS[lang] for word in words) for lang in languages}
    best = max(scores.values())
    winners = [lang for lang in languages if scores[lang] == best]
    return winners[0] if len(winners) == 1 else otherwise


# --- Sound ---


def beep(*notes):
    """Short notes, one after the other, without waiting for them."""
    samples = array.array("h")
    for frequency in notes:
        length = int(RATE * 0.09)
        for i in range(length):
            fade = min(1, i / 200, (length - i) / 200)
            samples.append(int(6000 * fade * math.sin(2 * math.pi * frequency * i / RATE)))
    player = subprocess.Popen(play_command(RATE), stdin=subprocess.PIPE, stderr=subprocess.DEVNULL)

    def feed():
        try:
            player.communicate(samples.tobytes())
        except OSError:
            pass

    threading.Thread(target=feed, daemon=True).start()


def play_command(rate):
    return ["pw-play", "--raw", "--format", "s16", "--channels", "1", "--rate", str(rate), "-"]


def find_microphone(wanted):
    """The first input whose PipeWire name contains `wanted`: (name, id), or
    (None, None) for the default one."""
    if not wanted:
        return None, None
    try:
        nodes = json.loads(subprocess.run(["pw-dump"], capture_output=True, check=True).stdout)
        for node in nodes:
            props = (node.get("info") or {}).get("props") or {}
            if props.get("media.class") == "Audio/Source" and wanted in props.get("node.name", ""):
                return props["node.name"], node["id"]
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        log("pw-dump:", error)
    log("no microphone matches", wanted, "- using the default one")
    return None, None


def is_muted(node):
    try:
        volume = subprocess.run(
            ["wpctl", "get-volume", str(node or "@DEFAULT_AUDIO_SOURCE@")], capture_output=True, text=True
        ).stdout
    except OSError:
        return False
    return "MUTED" in volume or bool(re.search(r"Volume: 0\.00\b", volume))


def unmute(node):
    node = str(node or "@DEFAULT_AUDIO_SOURCE@")
    subprocess.run(["wpctl", "set-mute", node, "0"], check=False)
    if is_muted(node):  # its volume is what's at nothing
        subprocess.run(["wpctl", "set-volume", node, "100%"], check=False)
    return not is_muted(node)


class Voices:
    """Supertonic, one voice for every language: loaded once, in the
    background from the start. It reads letters as they are; what comes out
    of its last step is sound."""

    STEPS = 8  # more is clearer, and slower
    LONGEST = 300  # characters at a time
    # More threads than that get in each other's way.
    THREADS = min(4, os.cpu_count() or 1)

    def __init__(self, files):
        self.files = files  # by name: the four models, tts, unicode_indexer and voice
        self.models = None
        self.lock = threading.Lock()
        threading.Thread(target=self._load, daemon=True).start()

    def _load(self):
        with self.lock:
            if self.models:
                return
            import numpy
            import onnxruntime

            def read(name):
                return json.loads(pathlib.Path(self.files[name]).read_text())

            def style(values):
                return numpy.array(values["data"], dtype=numpy.float32).reshape(values["dims"])

            settings, voice = read("tts"), read("voice")
            self.rate = settings["ae"]["sample_rate"]
            # What it makes sound of: columns of `depth` numbers, each good
            # for `column` samples.
            self.column = settings["ae"]["base_chunk_size"] * settings["ttl"]["chunk_compress_factor"]
            self.depth = settings["ttl"]["latent_dim"] * settings["ttl"]["chunk_compress_factor"]
            self.letters = read("unicode_indexer")
            self.manner, self.pace = style(voice["style_ttl"]), style(voice["style_dp"])
            options = onnxruntime.SessionOptions()
            options.intra_op_num_threads = self.THREADS
            self.models = {
                name: onnxruntime.InferenceSession(self.files[name], options, providers=["CPUExecutionProvider"])
                for name in ("duration_predictor", "text_encoder", "vector_estimator", "vocoder")
            }

    def pieces(self, text):
        """A long text, cut between words."""
        text = " ".join(text.split())
        while len(text) > self.LONGEST:
            end = text.rfind(" ", 1, self.LONGEST)
            end = end if end > 0 else self.LONGEST
            yield text[:end]
            text = text[end:].strip()
        if re.search(r"\w", text):
            yield text

    def speak(self, text, lang):
        """Its sound, as 16-bit samples: in pieces when it's long."""
        import numpy

        self._load()
        for piece in self.pieces(spelled_out(text, lang)):
            if piece[-1] not in ".!?;:,":
                piece += "."
            marked = f"<{lang}>{unicodedata.normalize('NFKD', piece)}</{lang}>"
            numbers = [self.letters[ord(c)] for c in marked if ord(c) < len(self.letters)]
            ids = numpy.array([[n for n in numbers if n >= 0]], dtype=numpy.int64)
            words = {"text_ids": ids, "text_mask": numpy.ones((1, 1, ids.shape[1]), dtype=numpy.float32)}
            seconds = self.models["duration_predictor"].run(None, {**words, "style_dp": self.pace})[0]
            read = self.models["text_encoder"].run(None, {**words, "style_ttl": self.manner})[0]
            samples = int(seconds[0] * self.rate)
            columns = max(1, -(-samples // self.column))
            # From noise to speech, a step at a time.
            sound = numpy.random.default_rng().standard_normal((1, self.depth, columns), dtype=numpy.float32)
            for step in range(self.STEPS):
                sound = self.models["vector_estimator"].run(None, {
                    "noisy_latent": sound, "text_emb": read, "style_ttl": self.manner, "text_mask": words["text_mask"],
                    "latent_mask": numpy.ones((1, 1, columns), dtype=numpy.float32),
                    "current_step": numpy.array([step], dtype=numpy.float32),
                    "total_step": numpy.array([self.STEPS], dtype=numpy.float32),
                })[0]  # fmt: skip
            sound = self.models["vocoder"].run(None, {"latent": sound})[0].reshape(-1)[:samples]
            yield (sound.clip(-1, 1) * 32767).astype("<i2").tobytes()


class Speaker:
    """Reads one answer out: a sentence is turned into sound while the one
    before it plays."""

    def __init__(self, voices, heard=lambda speaking: None, quiet=None):
        self.voices = voices
        self.quiet = quiet or threading.Event()  # set: nothing is read out
        self.heard = heard  # told when its voice starts and stops
        self.texts = queue.Queue()
        self.sounds = queue.Queue(maxsize=3)
        self.silenced = threading.Event()
        self.player = None
        self.lock = threading.Lock()
        self.threads = [threading.Thread(target=run, daemon=True) for run in (self._make, self._play)]
        for thread in self.threads:
            thread.start()

    def say(self, text, lang):
        self.texts.put((text, lang))

    def finish(self):
        self.texts.put(None)

    def speaking(self):
        return any(thread.is_alive() for thread in self.threads)

    def silence(self):
        self.silenced.set()
        self.texts.put(None)
        self.hush()

    def hush(self):
        """Cuts off what's playing; the next sentence is `quiet`'s to stop."""
        with self.lock:
            if self.player and self.player.poll() is None:
                self.player.kill()

    def _make(self):
        try:
            while (item := self.texts.get()) and not self.silenced.is_set():
                if self.quiet.is_set():
                    continue
                for sound in self.voices.speak(*item):
                    if not self._put(sound):
                        return
        except Exception as error:  # a voice that fails must not leave the turn waiting
            log("speaking failed:", repr(error))
        finally:
            self._put(None)

    def _put(self, sound):
        while not self.silenced.is_set():
            try:
                self.sounds.put(sound, timeout=0.1)
                return True
            except queue.Full:
                pass
        return False

    def _play(self):
        while not self.silenced.is_set():
            try:
                sound = self.sounds.get(timeout=0.1)
            except queue.Empty:
                continue
            if sound is None:
                return
            with self.lock:
                if self.silenced.is_set():
                    return
                if self.quiet.is_set():
                    continue
                self.player = subprocess.Popen(
                    play_command(self.voices.rate), stdin=subprocess.PIPE, stderr=subprocess.DEVNULL
                )
            self.heard(True)
            try:
                self.player.communicate(sound)
            except OSError:
                pass
            if self.sounds.empty():
                self.heard(False)


# --- Hearing ---


class Whisper:
    """Speech to text, from a whisper.cpp server: one that's already running
    (`url`), or one of our own for as long as this process lives, so its
    model takes no memory the rest of the time."""

    def __init__(self, url, command):
        self.url = url
        self.server = None
        if not url:
            with socket.socket() as free:
                free.bind(("127.0.0.1", 0))
                port = free.getsockname()[1]
            self.url = f"http://127.0.0.1:{port}"
            self.server = subprocess.Popen(
                [*command, "--host", "127.0.0.1", "--port", str(port)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

    def close(self):
        if self.server:
            self.server.terminate()

    def transcribe(self, sound, languages, last):
        """(text, language). A short phrase can be taken for a language
        nobody here speaks: then it's read again as the last one spoken."""
        if len(languages) == 1:
            return self._ask(sound, languages[0])[0], languages[0]
        text, lang = self._ask(sound, "auto")
        if lang not in languages:
            return self._ask(sound, last)[0], last
        return text, lang

    def _ask(self, sound, language):
        header = b"RIFF" + (36 + len(sound)).to_bytes(4, "little") + b"WAVEfmt " + (16).to_bytes(4, "little")
        header += (1).to_bytes(2, "little") * 2 + RATE.to_bytes(4, "little") + (RATE * 2).to_bytes(4, "little")
        header += (2).to_bytes(2, "little") + (16).to_bytes(2, "little") + b"data" + len(sound).to_bytes(4, "little")
        boundary = uuid.uuid4().hex
        body = b""
        for name, value in (("response_format", "verbose_json"), ("language", language), ("temperature", "0")):
            body += f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
        body += (
            f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="speech.wav"\r\n'
            "Content-Type: audio/wav\r\n\r\n"
        ).encode()
        body += header + sound + f"\r\n--{boundary}--\r\n".encode()
        request = urllib.request.Request(
            self.url + "/inference", body, {"Content-Type": f"multipart/form-data; boundary={boundary}"}
        )
        deadline = time.monotonic() + 60
        while True:
            try:
                with urllib.request.urlopen(request, timeout=120) as response:
                    answer = json.load(response)
                break
            except OSError:
                # Our own server is still loading its model.
                if self.server is None or self.server.poll() is not None or time.monotonic() > deadline:
                    raise
                time.sleep(0.2)
        # What Whisper writes for sounds that aren't speech: [MUSIC], (coughs).
        text = " ".join(re.sub(r"\[[^\]]*\]|\([^)]*\)|\*[^*]*\*", " ", answer.get("text", "")).split())
        spoken = str(answer.get("detected_language") or answer.get("language") or "").lower()
        return text, WHISPER_NAMES.get(spoken, spoken)


class Muted(Exception):
    """Nothing comes from the microphone; `known` when it's because it's
    muted, which unmute() can change."""

    known = False


class KnownMuted(Muted):
    known = True


class Preview:
    """The words so far, while they're still being said. Whisper reads what
    was recorded again and again, as fast as it can; what's before a pause is
    settled after a while, so that a long message doesn't take ever longer."""

    def __init__(self, whisper, languages, last, show):
        self.whisper, self.languages, self.last, self.show = whisper, languages, last, show
        self.heard = bytearray()
        self.pause = 0  # where in it somebody last stopped for breath
        self.over = threading.Event()
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        settled, start, read = "", 0, 0
        while not self.over.wait(0.1):
            end = len(self.heard)
            if end - read < RATE * 2 * 0.7:
                continue
            # Up to the last pause once that's 15 s on, and in any case
            # before the 30 s that Whisper reads at a time.
            settle = None
            if self.pause - start > 15 * RATE * 2:
                settle = self.pause
            elif end - start > 28 * RATE * 2:
                settle = end
            try:
                began = time.monotonic()
                text, self.last = self.whisper.transcribe(
                    bytes(self.heard[start : settle or end]), self.languages, self.last
                )
            except (OSError, ValueError) as error:
                log("no preview:", error)
                return
            if settle:
                settled, start = f"{settled} {text}".strip(), settle
                read = settle
                text = ""
            else:
                read = end
            if not self.over.is_set():
                self.show(f"{settled} {text}".strip())
            # On a computer that's slow at it, half the time is left free.
            self.over.wait(time.monotonic() - began)


def listen(microphone, controls, status, preview, message):
    """One turn of speech as 16 kHz samples; None when it was stopped or
    nobody spoke. The microphone is open only in here, and not in a pause."""
    from pysilero_vad import SileroVoiceActivityDetector

    is_speech = SileroVoiceActivityDetector()
    name, node = find_microphone(microphone)
    if is_muted(node):
        raise KnownMuted
    command = ["pw-record", "--raw", "--format", "s16", "--channels", "1", "--rate", str(RATE)]
    command += [*(["--target", name] if name else []), "-"]
    before = collections.deque(maxlen=int(0.6 / CHUNK_SECONDS))
    heard = preview.heard
    speaking = sound_came = False
    recorder = None
    try:
        while True:
            if controls.paused.is_set():
                # Whoever pauses wants to think: from here on nothing is
                # sent until they say so.
                message = True
                status.set(phase="paused")
                if recorder:
                    recorder.kill()
                    recorder.wait()
                    recorder = None
                if controls.stop.is_set():
                    return None
                if controls.send.is_set():
                    return bytes(heard) if speaking else None
                time.sleep(0.05)
                continue
            if recorder is None:
                recorder = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                buffer, ready, voiced = b"", False, 0
                started = quiet_since = time.monotonic()
            now = time.monotonic()
            if controls.stop.is_set():
                return None
            if controls.send.is_set():
                return bytes(heard) if speaking else None
            if select.select([recorder.stdout], [], [], 0.1)[0]:
                data = os.read(recorder.stdout.fileno(), CHUNK)
                if not data:
                    raise RuntimeError("the microphone stopped (pw-record)")
                buffer += data
            sound_came = sound_came or any(buffer)
            if not ready and (any(buffer) or now - started > MIC_WARM_UP):
                ready, quiet_since = True, now
                status.set(phase="listening")
                beep(660, 880)
            while len(buffer) >= CHUNK:
                chunk, buffer = buffer[:CHUNK], buffer[CHUNK:]
                if not ready:
                    continue
                voice = is_speech(chunk) >= (0.35 if speaking else 0.5)
                voiced = voiced + 1 if voice else 0
                if speaking:
                    heard += chunk
                    if voice:
                        quiet_since = now
                    elif now - quiet_since > 0.5:
                        preview.pause = len(heard)
                else:
                    before.append(chunk)
                    if voiced >= 4:
                        speaking, quiet_since = True, now
                        heard += b"".join(before)
            status.set(seconds=len(heard) // (RATE * 2))
            if speaking:
                if len(heard) > (LONGEST_MESSAGE if message else LONGEST_TURN) * RATE * 2:
                    return bytes(heard)
                if not message and now - quiet_since > END_OF_TURN:
                    return bytes(heard)
            elif ready and now - quiet_since > (GIVE_UP_MESSAGE if message else GIVE_UP):
                if not sound_came:
                    raise Muted
                return None
            elif message and not sound_came and now - started > GIVE_UP:
                raise Muted
    finally:
        preview.over.set()
        if recorder:
            recorder.kill()
            recorder.wait()


# --- The assistants ---


# What they tell while they work, as tuples:
#   ("text", piece)  ("paragraph",)  ("session", id)
#   ("action", id, what, state)      something it does; `what` is None when
#                                    only the state is news: running, done,
#                                    failed or refused
#   ("request", id, action, detail, reason)
#                                    it waits for allow() with that id
#   ("withdrawn", id)                it no longer does
#   ("blocked", action, detail, reason)
#                                    refused without asking, but the person
#                                    can say otherwise: approve()
#   ("done", error)                  the end of the turn; error may be None


def one_line(text, most=300):
    text = " ".join(str(text).split())
    return text if len(text) <= most else text[: most - 1] + "…"


def in_full(values):
    """A tool's input to decide on: all of it, a line for each value."""
    return "\n".join(f"{k}: {v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)}" for k, v in values.items())


class Claude:
    # Its own bookkeeping, and nothing it does on the computer.
    SILENT = {"ToolSearch", "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet"}

    def __init__(self, model, session, instructions, folder, errors):
        command = [
            "claude", "--print", "--model", model,
            # Its own judgement of what's safe; what it would ask about
            # comes here. Its questions with choices have nowhere to go.
            "--permission-mode", "auto", "--permission-prompt-tool", "stdio", "--disallowedTools", "AskUserQuestion",
            "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
            "--append-system-prompt", instructions, "--add-dir", str(pathlib.Path.home()),
        ]  # fmt: skip
        self.process = start(command + (["--resume", session] if session else []), folder, errors)
        self.inputs = {}  # of the tools it used, by the use's id

    def send(self, text):
        write(self.process, {"type": "user", "message": {"role": "user", "content": text}})

    @staticmethod
    def what(tool, values):
        for key in ("command", "file_path", "notebook_path", "url", "query", "pattern", "description"):
            if values.get(key):
                return one_line(values[key] if key == "command" else f"{tool}: {values[key]}")
        return one_line(f"{tool} {json.dumps(values, ensure_ascii=False)}" if values else tool)

    @staticmethod
    def detail(tool, values):
        return values["command"] if tool == "Bash" and values.get("command") else f"{tool}\n{in_full(values)}"

    def read(self, event):
        kind = event.get("type")
        if event.get("session_id"):
            yield "session", event["session_id"]
        if kind == "stream_event" and not event.get("parent_tool_use_id"):
            inner = event["event"]
            delta = inner.get("delta") or {}
            if delta.get("type") == "text_delta":
                yield "text", delta.get("text", "")
            elif inner.get("type") == "content_block_stop":
                yield ("paragraph",)
        elif kind in ("assistant", "user"):
            content = event["message"].get("content")
            for block in content if isinstance(content, list) else []:
                if block.get("type") == "tool_use" and block["name"] not in self.SILENT:
                    self.inputs[block["id"]] = (block["name"], block["input"])
                    yield "action", block["id"], self.what(block["name"], block["input"]), "running"
                elif block.get("type") == "tool_result" and block["tool_use_id"] in self.inputs:
                    yield "action", block["tool_use_id"], None, "failed" if block.get("is_error") else "done"
        elif kind == "control_request" and event["request"].get("subtype") == "can_use_tool":
            asked = event["request"]
            self.inputs[event["request_id"]] = asked["input"]
            detail = self.detail(asked["tool_name"], asked["input"])
            yield "request", event["request_id"], asked.get("tool_use_id"), detail, asked.get("decision_reason") or ""
        elif kind == "control_cancel_request":
            yield "withdrawn", event["request_id"]
        elif kind == "system" and event.get("subtype") == "permission_denied":
            action = event.get("tool_use_id")
            yield "action", action, None, "refused"
            if event.get("decision_reason_type") == "classifier" and action in self.inputs:
                yield "blocked", action, self.detail(*self.inputs[action]), event.get("decision_reason") or ""
        # One with an origin isn't about our message: a session whose
        # background command was cut off starts with an empty one about that.
        elif kind == "result" and not event.get("origin"):
            error = event.get("result") or event.get("errors") or event.get("subtype")
            yield "done", str(error) if event.get("is_error") else None

    def allow(self, request, allowed):
        answer = {"behavior": "allow", "updatedInput": self.inputs[request]}
        if not allowed:
            answer = {"behavior": "deny", "message": "The user didn't allow this. Don't try it another way."}
        response = {"subtype": "success", "request_id": request, "response": answer}
        write(self.process, {"type": "control_response", "response": response})

    def approve(self, detail):
        """Its safety check goes by what the user asks for: a message that
        names the action is how they clear one that it stopped. It's still
        the check that decides, and some things it never lets through."""
        self.send(f"I've read the action that was blocked and I allow it, exactly this one, once. Do it now:\n\n{detail}")

    def interrupt(self):
        # As Ctrl+C: it stops its own tools and saves its session.
        self.process.send_signal(signal.SIGINT)

    def close(self):
        self.process.stdin.close()


class Gemini:
    """`agy` as an editor runs it, over the Agent Client Protocol: unlike
    `agy --print`, it can ask before it does something."""

    def __init__(self, model, session, instructions, folder, errors):
        self.process = start(["agy", "acp"], folder, errors)
        self.session = session
        self.number = 0
        self.asked = {}  # what each of our requests was
        self.options = {}  # its own requests' answers, by id
        self.message = None
        place = {
            "cwd": str(folder), "mcpServers": [], "additionalDirectories": [str(pathlib.Path.home())],
            "_meta": {"antigravity": {"systemPrompt": {"append": instructions}}},
        }  # fmt: skip
        # One after the other, each once the one before it was answered.
        self.steps = [
            ("initialize", {"protocolVersion": 1, "clientCapabilities": {}}),
            ("session/resume", {"sessionId": session, **place}) if session else ("session/new", place),
            # Its own judgement of what's safe; the rest it asks about.
            ("session/set_mode", {"modeId": "auto"}),
            ("session/set_model", {"modelId": model}),
        ]

    def send(self, text):
        self.steps.append(("session/prompt", {"prompt": [{"type": "text", "text": text}]}))
        self._next()

    def _next(self):
        method, values = self.steps.pop(0)
        if self.session and method != "initialize":
            values = {"sessionId": self.session, **values}
        self.number += 1
        self.asked[self.number] = method
        write(self.process, {"jsonrpc": "2.0", "id": self.number, "method": method, "params": values})

    @staticmethod
    def what(call):
        return one_line((call.get("rawInput") or {}).get("CommandLine") or call.get("title") or call.get("name") or "")

    def read(self, event):
        method = event.get("method")
        if method == "session/update" and "session/prompt" in self.asked.values():
            update = event["params"]["update"]
            kind = update.get("sessionUpdate")
            if kind == "agent_message_chunk":
                if self.message not in (None, update.get("messageId")):
                    yield ("paragraph",)
                self.message = update.get("messageId")
                yield "text", (update.get("content") or {}).get("text", "")
            elif kind in ("tool_call", "tool_call_update"):
                state = {"completed": "done", "failed": "failed"}.get(update.get("status"), "running")
                # A command that failed, or never ran, is "completed" too.
                output = update.get("rawOutput")
                if state == "done" and isinstance(output, dict):
                    if output.get("exit_code") or str(output.get("output")).startswith("Command failed to run"):
                        state = "failed"
                yield "action", update["toolCallId"], self.what(update) or None, state
        elif method == "session/request_permission":
            call, number = event["params"]["toolCall"], str(event["id"])
            kinds = {option["kind"]: option["optionId"] for option in event["params"]["options"]}
            self.options[number] = (event["id"], kinds)
            values = call.get("rawInput") or {}
            detail = values.get("CommandLine") or f"{call.get('title') or call.get('name')}\n{in_full(values)}"
            review = ((event["params"].get("_meta") or {}).get("antigravity") or {}).get("autoReview") or {}
            yield "request", number, call.get("toolCallId"), detail, str(review.get("reason") or review.get("rationale") or "")
        elif method and "id" in event:
            write(self.process, {"jsonrpc": "2.0", "id": event["id"], "error": {"code": -32601, "message": "Not here"}})
        elif event.get("id") in self.asked and not method:
            if error := event.get("error"):
                yield "done", str(error.get("message") or error)
                return
            result = event.get("result") or {}
            if self.asked[event["id"]] == "session/prompt":
                yield "done", None if result.get("stopReason") == "end_turn" else f"It stopped: {result.get('stopReason')}"
                return
            if result.get("sessionId"):
                self.session = result["sessionId"]
                yield "session", self.session
            if self.steps:
                self._next()

    def allow(self, request, allowed):
        number, kinds = self.options.pop(request)
        # Only ever this once, whatever else it offers.
        option = kinds.get("allow_once" if allowed else "reject_once")
        outcome = {"outcome": "selected", "optionId": option} if option else {"outcome": "cancelled"}
        write(self.process, {"jsonrpc": "2.0", "id": number, "result": {"outcome": outcome}})

    def interrupt(self):
        write(self.process, {"jsonrpc": "2.0", "method": "session/cancel", "params": {"sessionId": self.session}})

    def close(self):
        self.process.stdin.close()
        self.process.terminate()


KINDS = {"claude": Claude, "gemini": Gemini}


def start(command, folder, errors):
    return subprocess.Popen(
        command, cwd=folder, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errors, text=True
    )


def write(process, message):
    try:
        process.stdin.write(json.dumps(message) + "\n")
        process.stdin.flush()
    except (OSError, ValueError):
        pass  # it ended already: its exit says why


class Conversation:
    """What's remembered of one between key presses, in the state folder: the
    file it's written down in, the assistant's own session of each file, and
    the model, once another one than the settings' was picked."""

    def __init__(self, name, settings, transcripts, state_folder, new=False):
        self.name = name
        self.title = settings["title"]
        self.settings = settings
        self.folder = transcripts
        self.state_file = state_folder / f"{name}.json"
        self.picked, self.language, self.file, self.sessions = None, None, None, {}
        self.fresh = True  # nothing was said in it before this message
        try:
            saved = json.loads(self.state_file.read_text())
            self.language, self.picked = saved["language"], saved["model"]
            self.sessions = {file: session for file, session in saved["sessions"].items() if os.path.exists(file)}
            if not new and saved["file"] and os.path.exists(saved["file"]):
                self.file = saved["file"]
        except (OSError, ValueError, KeyError, AttributeError):
            pass
        # Unless the settings lost it.
        if self.picked not in settings["alternatives"].values():
            self.picked = None

    @property
    def model(self):
        return self.picked or self.settings["model"]

    @property
    def session(self):
        return self.sessions.get(self.file)

    @session.setter
    def session(self, session):
        if session:
            self.sessions[self.file] = session
        else:
            self.sessions.pop(self.file, None)

    def save(self):
        state = {"model": self.picked, "language": self.language, "file": self.file, "sessions": self.sessions}
        temporary = self.state_file.with_suffix(".tmp")
        temporary.write_text(json.dumps(state))
        temporary.replace(self.state_file)

    def open(self, file):
        """Goes on with another written-down conversation of this assistant."""
        path = self.folder / pathlib.Path(file).name
        if not path.is_file() or path.stem.rpartition(" ")[2] != self.title:
            raise ValueError(f"no conversation with {self.title} in {path}")
        self.file = str(path)
        self.save()

    def pick(self, name):
        if name not in self.settings["alternatives"]:
            raise ValueError(f"no such model; there's {', '.join(self.settings['alternatives'])}")
        self.picked = self.settings["alternatives"][name]
        self.save()

    def messages(self):
        return read_down(pathlib.Path(self.file), [self.title]) if self.file else []

    def write_down(self, who, text):
        now = datetime.datetime.now()
        if who == "You":
            self.fresh = not self.file or not os.path.exists(self.file)
            if self.fresh:
                self.file = str(self.folder / f"{now:%Y-%m-%d %H.%M.%S} {self.title}.md")
                pathlib.Path(self.file).write_text(f"# {self.title}, {now:%Y-%m-%d %H:%M}\n")
        with open(self.file, "a") as file:
            file.write(f"\n**{who}** ({now:%Y-%m-%d %H:%M}): {text.strip()}\n")
        self.save()

    def other_model(self, said):
        """The name of the model that "use Sonnet" asks for, or None."""
        match = SWITCH_MODEL.fullmatch(plain_words(said))
        return match[1] if match and match[1] in self.settings["alternatives"] else None


class App:
    def __init__(self, config, status):
        self.config = config
        self.status = status
        self.languages = config["languages"]
        self.transcripts = pathlib.Path(config["transcripts"]).expanduser()
        self.state = state_folder()
        # A person's conversations: nobody else's to read.
        self.transcripts.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.voices = Voices(config["speech"])
        self.whisper = None
        self.controls = Controls()
        self.quiet = threading.Event()
        if quiet_file().exists():
            self.quiet.set()
        self.speaking = None
        self.next = None

    def key(self, wanted, current):
        """The key again, from another process."""
        if wanted["new"] or wanted["name"] != current:
            self.next = wanted
        self.controls.stop.set()

    def do(self, what, request=None):
        """A button of the AI tab."""
        if what == "stop":
            self.controls.stop.set()
        elif what == "send":
            self.controls.send.set()
        elif what == "pause":
            if self.controls.paused.is_set():
                self.controls.paused.clear()
            else:
                self.controls.paused.set()
        elif what in ("allow", "deny"):
            self.controls.answers.put((request, what == "allow"))
        elif what == "mute":
            self.quiet.set()
            if self.speaking:
                self.speaking.hush()
        elif what == "unmute":
            self.quiet.clear()

    def speaker(self, quiet=None):
        self.speaking = Speaker(
            self.voices,
            lambda speaking: self.status.set(phase="speaking" if speaking else "thinking"),
            quiet or self.quiet,
        )
        return self.speaking

    def say(self, text, lang):
        """A phrase of ours, until it's over or the key is pressed."""
        speaker = self.speaker()
        speaker.say(text, lang)
        speaker.finish()
        self.wait_for(speaker)

    def wait_for(self, speaker):
        while speaker.speaking():
            if self.controls.stop.wait(0.05):
                speaker.silence()
                return

    def problem(self, title, body):
        self.status.set(problem=f"{title}. {body}" if body else title)
        notify(title, body)

    def talk(self, name, new=False, message=False, text=None, again=False):
        conversation = Conversation(name, self.config["assistants"][name], self.transcripts, self.state, new)
        lang = conversation.language if conversation.language in self.languages else self.languages[0]
        self.controls.stop.clear()
        if again:
            self.again(conversation, lang)
            return
        self.status.set(assistant=name, phase="thinking" if text else "starting", said="", answer="", seconds=0,
                        problem="", muted=False, actions=[], request=None)  # fmt: skip
        if text:
            self.turn(conversation, text, language_of(text, self.languages, lang))
            return
        self.whisper = self.whisper or Whisper(self.config["whisper"]["url"], self.config["whisper"]["command"])
        while not self.next:
            # A button pressed after the last message was sent isn't about
            # the next one.
            self.controls.reset()
            preview = Preview(self.whisper, self.languages, lang, lambda text: self.status.set(said=text))
            try:
                sound = listen(self.config["microphone"], self.controls, self.status, preview, message)
            except Muted as silence:
                self.status.set(muted=silence.known)
                if silence.known:
                    self.problem("Your microphone is muted", "Unmute it in the AI tab or the volume mixer (Ctrl+Alt+V).")
                else:
                    self.problem("Your microphone is silent", "It's not muted, but no sound comes from it.")
                self.say(PHRASES[lang]["muted"], lang)
                return
            if sound is None:
                break
            beep(880)
            self.status.set(phase="thinking", answer="", problem="", actions=[])
            said, lang = self.whisper.transcribe(sound, self.languages, lang)
            if self.controls.stop.is_set():
                break  # stopped before it was sent: nobody gets it
            log("heard", len(sound) // (RATE * 2), "s,", lang)
            if re.search(r"\w", said):
                self.turn(conversation, said, lang)
            elif message:
                self.status.set(said="", problem="No words were heard in that message.")
            if self.controls.stop.is_set() or message:
                break
        if not self.next:
            beep(660, 440)

    def turn(self, conversation, said, lang):
        """What was said or typed, and what comes of it."""
        self.status.set(said=said)
        conversation.language = lang
        if other := conversation.other_model(said):
            conversation.pick(other)
            answer = PHRASES[lang]["model"].format(other.capitalize())
            self.status.set(answer=answer)
            self.say(answer, lang)
        else:
            conversation.write_down("You", said)
            self.answer(conversation, said, lang)

    def again(self, conversation, lang):
        """The last answer once more, also with the voice switched off."""
        answers = [m["text"] for m in conversation.messages() if m["who"] == conversation.title]
        if not answers:
            return
        text = answers[-1].removesuffix(" [interrupted]")
        self.status.set(assistant=conversation.name, phase="thinking", answer=text, problem="")
        speaker, sentences = self.speaker(threading.Event()), Sentences()
        for sentence in [*sentences.add(text), *sentences.flush()]:
            speaker.say(sentence, language_of(sentence, self.languages, lang))
        speaker.finish()
        self.wait_for(speaker)

    def answer(self, conversation, said, lang):
        text, error = self.ask(conversation, said, lang)
        if error and not text and conversation.session and not self.status.now["actions"]:
            if not self.controls.stop.is_set():
                # The assistant may have deleted the old session (Claude Code
                # does after 30 days): once more, in a new one.
                log("trying again in a new session:", error)
                conversation.session = None
                text, error = self.ask(conversation, said, lang)
        for action in self.status.now["actions"]:
            conversation.write_down("Action", f"{action['what']} ({action['state']})")
        if text:
            conversation.write_down(conversation.title, text + (" [interrupted]" if self.controls.stop.is_set() else ""))
        if error and not self.controls.stop.is_set():
            log("failed:", error)
            self.problem(f"{conversation.title} couldn't answer", error)
            self.say(PHRASES[lang]["failed"], lang)
        conversation.save()

    def ask(self, conversation, said, lang):
        """Sends it and reads the answer out as it comes: (text, error)."""
        instructions = INSTRUCTIONS.format(home=pathlib.Path.home())
        if not conversation.session and not conversation.fresh:
            instructions += EARLIER.format(file=conversation.file)
        with open(self.state / f"{conversation.name}-errors.log", "w+") as errors:
            try:
                assistant = KINDS[conversation.name](
                    conversation.model, conversation.session, instructions, self.transcripts, errors
                )
            except OSError as error:
                return "", str(error)
            try:
                text, error, ended = self.follow(assistant, conversation, said, lang)
            finally:
                try:
                    assistant.close()
                    assistant.process.wait(timeout=5)
                except (OSError, subprocess.TimeoutExpired):
                    assistant.process.kill()
                    assistant.process.wait()
            if not ended and not error and not self.controls.stop.is_set():
                errors.seek(0)
                error = errors.read().strip()[-300:] or f"It ended with {assistant.process.returncode}."
        return text.strip(), error

    def follow(self, assistant, conversation, said, lang):
        """One turn of it: (text, error, whether it got to its end)."""
        lines = queue.Queue()

        def read():
            for line in assistant.process.stdout:
                lines.put(line)
            lines.put(None)

        threading.Thread(target=read, daemon=True).start()
        assistant.send(said.lstrip("-/ "))  # not a slash command, whatever was heard
        speaker, sentences = self.speaker(), Sentences()
        text, error, ended, silent_since = "", None, False, time.monotonic()
        actions = {}  # by id, in the order they came
        requests = []  # what waits for the person, the first of them shown
        blocked, asked_about = None, set()

        def say(sentence):
            speaker.say(sentence, language_of(sentence, self.languages, lang))

        def act(action, what, state):
            if action not in actions:
                if what is None:
                    return
                actions[action] = {"what": what, "state": state}
            elif actions[action]["state"] != "refused":
                actions[action].update(state=state, **({"what": what} if what else {}))
            self.status.set(actions=[dict(action) for action in actions.values()])

        def show():
            shown = {key: requests[0][key] for key in ("id", "detail", "reason", "blocked")} if requests else None
            self.status.set(request=shown)

        def request(id_, action, detail, reason, blocked=False):
            requests.append({"id": id_, "action": action, "detail": detail, "reason": one_line(reason),
                             "blocked": blocked, "until": time.monotonic() + ANSWER_WITHIN})  # fmt: skip
            show()
            speaker.say(PHRASES[lang]["allow"], lang)
            notify(f"{conversation.title} asks for permission", one_line(detail))

        def decided():
            """The first request's answer, None while there isn't one. One
            for another request, pressed too late, counts for nothing."""
            while True:
                try:
                    id_, allowed = self.controls.answers.get_nowait()
                except queue.Empty:
                    return False if time.monotonic() > requests[0]["until"] else None
                if id_ == requests[0]["id"]:
                    return allowed

        while not self.controls.stop.is_set():
            if requests and (allowed := decided()) is not None:
                first = requests.pop(0)
                show()
                silent_since = None
                log("allowed" if allowed else "refused", first["action"])
                if first["blocked"]:
                    if not allowed:
                        break
                    ended = False
                    assistant.approve(first["detail"])
                else:
                    if not allowed:
                        act(first["action"], None, "refused")
                    assistant.allow(first["id"], allowed)
            if ended and not requests:
                break
            try:
                line = lines.get(timeout=0.05)
            except queue.Empty:
                if silent_since and not requests and time.monotonic() - silent_since > STILL_WORKING:
                    speaker.say(PHRASES[lang]["working"], lang)
                    silent_since = None
                continue
            if line is None:
                break
            try:
                events = list(assistant.read(json.loads(line)))
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
            for kind, *values in events:
                if kind == "session":
                    conversation.session = values[0]
                elif kind == "text":
                    text += values[0]
                    self.status.set(answer=text)
                    for sentence in sentences.add(values[0]):
                        silent_since = None
                        say(sentence)
                elif kind == "action":
                    act(*values)
                elif kind == "request":
                    request(*values)
                elif kind == "withdrawn":
                    requests[:] = [r for r in requests if r["id"] != values[0]]
                    show()
                elif kind == "blocked":
                    blocked = values
                if kind in ("paragraph", "done"):
                    if text and not text.endswith("\n"):
                        text += "\n"
                    for sentence in sentences.flush():
                        silent_since = None
                        say(sentence)
                if kind == "done":
                    error, ended = values[0], True
                    # Asked about once: if it's stopped again, it stays so.
                    if blocked and not error and blocked[1] not in asked_about:
                        asked_about.add(blocked[1])
                        request(uuid.uuid4().hex, *blocked, blocked=True)
                    blocked = None
        self.status.set(request=None)
        if self.controls.stop.is_set():
            speaker.silence()
            assistant.interrupt()
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                try:
                    line = lines.get(timeout=0.1)
                    if line is None or any(e[0] == "done" for e in assistant.read(json.loads(line))):
                        break
                except (queue.Empty, ValueError, KeyError, TypeError, AttributeError):
                    pass
            for action in actions.values():
                if action["state"] == "running":
                    action["state"] = "stopped"
            self.status.set(actions=[dict(action) for action in actions.values()])
            return text, None, True
        if ended and not error and not text.strip():
            if any(action["state"] == "refused" for action in actions.values()):
                text = PHRASES[lang]["refused"]
                self.status.set(answer=text)
                say(text)
            else:
                error = "It gave no answer."
        speaker.finish()
        self.wait_for(speaker)
        return text, error, ended


# --- For the AI tab ---


def when(text):
    """The Unix time of "Dec 30, 3:10pm" or "Jan 6, 2027, 7am"; None if it's
    written some other way."""
    text = re.sub(r"\s*\(.*", "", text).strip()
    now = datetime.datetime.now()
    for form in ("%b %d, %Y, %I:%M%p", "%b %d, %Y, %I%p", "%Y %b %d, %I:%M%p", "%Y %b %d, %I%p"):
        try:
            time_ = datetime.datetime.strptime(f"{now.year} {text}" if form.startswith("%Y") else text, form)
        except ValueError:
            continue
        # Without a year it's the next one there is.
        if form.startswith("%Y") and time_ < now - datetime.timedelta(days=30):
            time_ = time_.replace(year=now.year + 1)
        return int(time_.timestamp())
    return None


def claude_usage(folder):
    """Claude Code's own /usage, which asks no model and uses nothing up.
    Without hooks, or each look would be remembered as a session."""
    command = ["claude", "--print", "/usage", "--output-format", "json", "--no-session-persistence"]
    command += ["--settings", '{"disableAllHooks": true}']
    answer = subprocess.run(command, capture_output=True, text=True, timeout=30, cwd=folder, stdin=subprocess.DEVNULL)
    text = json.loads(answer.stdout)["result"]
    limits = []
    # Some days there's more between the two: "4% used · day 1 of 7 · resets ...".
    for name, used, rest in re.findall(r"^Current ([^:\n]+): (\d+)(?:\.\d+)?% used(.*)$", text, re.M):
        resets = re.search(r"\bresets ([^·]+)", rest)
        name = {"session": "5 hours", "week (all models)": "Week"}.get(name, name[0].upper() + name[1:])
        limits.append({"name": name, "used": int(used), "resets": when(resets[1] if resets else "")})
    if not limits:
        raise ValueError(text.strip().splitlines()[0] if text.strip() else "no answer")
    return limits


def gemini_usage(folder):
    answer = subprocess.run(
        ["agy", "usage", "--json"], capture_output=True, text=True, timeout=30, cwd=folder, stdin=subprocess.DEVNULL
    )
    answer = json.loads(answer.stdout)
    limits = []
    for group in answer["command"]["data"]["groups"]:
        # The others are for the other companies' models it offers.
        if not group["name"].startswith("Gemini"):
            continue
        for bucket in group["buckets"]:
            resets = bucket.get("reset_time")
            limits.append({
                "name": {"5h": "5 hours", "weekly": "Week"}.get(bucket["window"], bucket["window"]),
                "used": round(100 * (1 - bucket["remaining_fraction"])),
                "resets": int(datetime.datetime.fromisoformat(resets).timestamp()) if resets else None,
            })  # fmt: skip
    return sorted(limits, key=lambda limit: limit["name"] != "5 hours")


def usage(config, folder):
    """How much of each assistant's limits is used, asked at the same time."""
    ask = {"claude": claude_usage, "gemini": gemini_usage}
    answers = {}

    def one(name):
        try:
            answers[name] = {"limits": ask[name](folder), "error": ""}
        except (OSError, ValueError, LookupError, TypeError, subprocess.SubprocessError) as error:
            log(f"{name}'s usage:", repr(error))
            answers[name] = {"limits": [], "error": "Couldn't be read. Is it logged in?"}

    threads = [threading.Thread(target=one, args=(name,)) for name in config["assistants"]]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    return {name: answers[name] for name in config["assistants"]}


def read_down(file, titles):
    """The messages of a written-down conversation: [{ who, at, text }],
    `who` being You, the assistant's name, or Action for what it did."""
    speakers = "|".join(re.escape(who) for who in ["You", "Action", *titles])
    line = re.compile(rf"^\*\*({speakers})\*\* \((\d{{4}}-\d\d-\d\d \d\d:\d\d)\): ", re.M)
    try:
        parts = line.split(file.read_text())[1:]
    except (OSError, ValueError):
        return []
    return [{"who": who, "at": at, "text": text.strip()} for who, at, text in zip(parts[::3], parts[1::3], parts[2::3])]


def history(config, folder):
    """The written-down conversations, the last one spoken in first."""
    titles = {settings["title"]: name for name, settings in config["assistants"].items()}
    conversations = []
    for file in folder.glob("*.md"):
        title = file.stem.rpartition(" ")[2]
        if title in titles and (messages := read_down(file, titles)):
            conversations.append({"file": str(file), "assistant": titles[title], "messages": messages})
    conversations.sort(key=lambda c: (c["messages"][-1]["at"], c["file"]), reverse=True)
    return conversations


def assistants(config, folder):
    """Who there is to talk to, with which model, and what Talk goes on with."""
    everyone = []
    for name, settings in config["assistants"].items():
        conversation = Conversation(name, settings, folder, state_folder())
        said = next((m["text"] for m in conversation.messages() if m["who"] == "You"), "")
        everyone.append({
            "name": name, "title": settings["title"], "model": conversation.model,
            "models": [{"name": n, "model": m} for n, m in settings["alternatives"].items()],
            "conversation": one_line(said, 100),
        })  # fmt: skip
    return {"assistants": everyone, "voice": not quiet_file().exists()}


# --- One process at a time ---


def state_folder():
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    folder = pathlib.Path(base) / "voice-assistant"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    return folder


def quiet_file():
    """There while answers aren't read out."""
    return state_folder() / "quiet"


def pass_on(path, message):
    try:
        with socket.socket(socket.AF_UNIX) as client:
            # Long: on a busy computer, or while it loads a voice, it's slow
            # to answer, and a Stop mustn't get lost.
            client.settimeout(10)
            client.connect(str(path))
            client.sendall(json.dumps(message).encode())
            client.shutdown(socket.SHUT_WR)
            return client.recv(2) == b"ok"
    except OSError:
        return False


def main():
    parser = argparse.ArgumentParser(prog="voice-assistant", description="Talk to an AI assistant and hear it answer.")
    parser.add_argument("--config", required=True, help=argparse.SUPPRESS)
    parser.add_argument("assistant", nargs="?", help="who to talk to; or list, usage or history, printed as JSON")
    parser.add_argument("--new", action="store_true", help="start a new conversation instead of going on with the last")
    parser.add_argument("--message", action="store_true", help="one message, sent with --do send and not by a pause")
    parser.add_argument("--text", help="one message, typed")
    parser.add_argument("--again", action="store_true", help="read its last answer out again")
    parser.add_argument("--model", metavar="NAME", help="the model that answers from now on")
    parser.add_argument("--open", metavar="FILE", help="go on with this written-down conversation")
    parser.add_argument(
        "--do",
        choices=["pause", "send", "stop", "allow", "deny", "mute", "unmute", "unmute-microphone"],
        help="tell the open conversation; mute and unmute also count for the next ones",
    )
    parser.add_argument("--request", metavar="ID", help="what --do allow and --do deny are about")
    options = parser.parse_args()
    config = json.loads(pathlib.Path(options.config).read_text())
    transcripts = pathlib.Path(config["transcripts"]).expanduser()

    runtime = pathlib.Path(os.environ["XDG_RUNTIME_DIR"])
    address = runtime / "voice-assistant.sock"
    status = Status(runtime / "voice-assistant.json")
    lock = open(runtime / "voice-assistant.lock", "w")

    if options.do == "unmute-microphone":
        if unmute(find_microphone(config["microphone"])[1]):
            status.set(problem="", muted=False)
        else:
            status.set(problem="Your microphone couldn't be unmuted. Try the volume mixer (Ctrl+Alt+V).")
        return
    if options.do:
        if options.do == "mute":
            quiet_file().touch()
        elif options.do == "unmute":
            quiet_file().unlink(missing_ok=True)
        if not pass_on(address, {"do": options.do, "request": options.request}):
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                status.close()  # left behind by one that was killed
            except BlockingIOError:
                sys.exit("voice-assistant: the one that's running doesn't answer")
        return
    if options.assistant == "list":
        print(json.dumps(assistants(config, transcripts)))
        return
    if options.assistant == "usage":
        print(json.dumps(usage(config, state_folder())))
        return
    if options.assistant == "history":
        print(json.dumps(history(config, transcripts)))
        return
    if options.assistant not in config["assistants"]:
        parser.error(f"no such assistant here; there's {', '.join(config['assistants'])}")

    # Either there's no conversation, and this process is it, or there's one
    # to pass the key on to; for a moment, as it ends or starts, neither.
    wanted = {"name": options.assistant, "new": options.new, "message": options.message}
    # What must not cut an open conversation off, and can't be part of it.
    apart = options.text is not None or options.again or options.model or options.open
    for _ in range(50):
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            if pass_on(address, {"open": True} if apart else {"key": wanted}):
                if apart:
                    sys.exit("voice-assistant: there's a conversation open; stop it first")
                return
            time.sleep(0.1)
    else:
        sys.exit("voice-assistant: the one that's running doesn't answer")

    if options.model or options.open:
        settings = config["assistants"][options.assistant]
        conversation = Conversation(options.assistant, settings, transcripts, state_folder())
        try:
            if options.model:
                conversation.pick(options.model)
            if options.open:
                conversation.open(options.open)
        except ValueError as error:
            sys.exit(f"voice-assistant: {error}")
        return
    if options.text is not None and not options.text.strip():
        return

    address.unlink(missing_ok=True)
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(address))
    server.listen()
    current = [options.assistant]
    app = App(config, status)

    def keys():
        while True:
            client, _ = server.accept()
            with client:
                try:
                    client.settimeout(5)
                    message = json.loads(client.makefile().read())
                    if "do" in message:
                        app.do(message["do"], message["request"])
                    elif "key" in message:
                        app.key(message["key"], current[0])
                    client.sendall(b"ok")
                except (OSError, ValueError, KeyError) as error:
                    log("a key press that made no sense:", error)

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    app.next = {**wanted, "text": options.text, "again": options.again}
    threading.Thread(target=keys, daemon=True).start()
    try:
        while app.next:
            wanted, app.next = app.next, None
            current[0] = wanted["name"]
            app.talk(**wanted)
    except Exception as error:
        log("stopped:", repr(error))
        app.problem("The voice assistant stopped", str(error))
        raise
    finally:
        address.unlink(missing_ok=True)
        status.close()
        if app.whisper:
            app.whisper.close()
    # The last beep.
    time.sleep(0.4)


if __name__ == "__main__":
    main()
