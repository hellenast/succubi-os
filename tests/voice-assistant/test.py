"""The voice assistant's tests: see tests/voice-assistant.nix."""

import array
import base64
import concurrent.futures
import hashlib
import http.server
import importlib.util
import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.parse
import urllib.request

SCRIPT = os.environ["VOICE_ASSISTANT"]
SPEECH_FILES = json.loads(pathlib.Path(os.environ["SPEECH"]).read_text())
spec = importlib.util.spec_from_file_location("voice_assistant", SCRIPT)
va = importlib.util.module_from_spec(spec)
spec.loader.exec_module(va)

# Speech to say to it, at the microphone's rate.
VOICES = va.Voices(SPEECH_FILES, ["en-US", "pt-BR"])


def speech(text):
    samples = array.array("h", b"".join(VOICES.speak(text, "en")))
    rate = VOICES.rate
    return array.array("h", (samples[int(i * rate / 16000)] for i in range(int(len(samples) * 16000 / rate)))).tobytes()


SPEECH = speech("Please open the browser for me.")

# Plays turn N of $T/turns/N, then a silence that isn't all zeros, in real time.
PW_RECORD = """
import os, pathlib, sys, time
t = pathlib.Path(os.environ["T"])
with open(t / "record.log", "a") as f: f.write(" ".join(sys.argv[1:]) + "\\n")
n = len((t / "record.log").read_text().splitlines())
turn = t / "turns" / str(n)
data = turn.read_bytes() if turn.exists() else b""
quiet = b"\\0\\0" * 512 if (t / "dead").exists() else b"\\1\\0" * 512
data = quiet * 10 + data
while True:
    chunk, data = data[:1024], data[1024:]
    sys.stdout.buffer.write(chunk.ljust(1024, quiet[:1]) if chunk else quiet)
    sys.stdout.buffer.flush()
    time.sleep(0.032)
"""
# Beeps come at 16000 Hz, speech at the voice's rate.
PW_PLAY = """
import os, pathlib, sys, time
data = sys.stdin.buffer.read()
rate = int(sys.argv[sys.argv.index("--rate") + 1])
if rate != 16000:
    with open(pathlib.Path(os.environ["T"]) / "played.log", "a") as f: f.write(f"{len(data)}\\n")
    time.sleep(float(os.environ.get("PLAY_SECONDS", "0")))
"""
CLAUDE = """
import json, os, pathlib, sys, time
t = pathlib.Path(os.environ["T"])
def note(**what):
    with open(t / "claude.log", "a") as f: f.write(json.dumps({"args": sys.argv[1:], "cwd": os.getcwd(), **what}) + "\\n")
if "/usage" in sys.argv:
    note()
    extra = " · day 1 of 7" if (t / "day").exists() else ""
    text = f"You are using your subscription\\n\\nCurrent session: 30% used{extra} · resets Dec 30, 3:10pm (America/Sao_Paulo)\\nCurrent week (all models): 3% used{extra} · resets Jan 6, 2027, 7am (America/Sao_Paulo)\\n\\n  74%  Start fresh"
    print(json.dumps({"result": text}))
    sys.exit()
def out(**event): print(json.dumps({"session_id": "s1", **event}), flush=True)
def said(): return json.loads(sys.stdin.readline())
def delta(text, parent=None):
    out(type="stream_event", parent_tool_use_id=parent, event={"type": "content_block_delta", "delta": {"type": "text_delta", "text": text}})
def use(id, tool, **values):
    out(type="assistant", parent_tool_use_id=None, message={"content": [{"type": "tool_use", "id": id, "name": tool, "input": values}]})
def used(id, error=False):
    out(type="user", message={"content": [{"type": "tool_result", "tool_use_id": id, "is_error": error}]})
def done(): out(type="result", is_error=False, result="")
note(said=said()["message"]["content"])
if "--resume" in sys.argv and (t / "session-gone").exists():
    sys.exit("No conversation found with session ID")
if (t / "limit").exists():
    out(type="result", is_error=True, result="You've hit your limit")
    sys.exit(1)
out(type="system", subtype="init")
if "--resume" in sys.argv:  # about a command its last process left behind
    out(type="result", is_error=False, result="", origin={"kind": "task-notification"})
if (t / "asks").exists():
    use("t1", "ToolSearch", query="x")
    use("t2", "Bash", command="rm -r  'old files'", description="Clean up")
    out(type="control_request", request_id="r1", request={"subtype": "can_use_tool", "tool_name": "Bash", "tool_use_id": "t2",
        "input": {"command": "rm -r  'old files'", "description": "Clean up"}, "decision_reason": "a rule"})
    answer = said()["response"]
    note(answer=answer)
    yes = answer["response"]["behavior"] == "allow"
    used("t2", not yes)
    delta("Removed." if yes else "I left them.")
    done()
elif (t / "blocks").exists():
    for turn in range(2):
        use(f"t{turn}", "Bash", command="git push --force")
        if turn == 0 or (t / "blocks-always").exists():
            out(type="system", subtype="permission_denied", tool_use_id=f"t{turn}", decision_reason_type="classifier", decision_reason="[Force push]")
            used(f"t{turn}", True)
            delta("It was blocked. ")
        else:
            used(f"t{turn}")
            delta("Pushed.")
        done()
        line = sys.stdin.readline()
        if not line: break
        note(said=json.loads(line)["message"]["content"])
elif (t / "busy").exists():  # it reads what comes in the middle, or right after
    use("t1", "Bash", command="sleep 60")
    message = said()
    if (t / "late").exists(): done()
    note(said=message["message"]["content"])
    out(type="user", uuid=message["uuid"], isReplay=True, message=message["message"])
    if not (t / "late").exists(): used("t1")
    delta("Did both.")
    done()
else:
    delta("Opening ")
    delta("a subagent's words. ", parent="tool1")
    delta("it. Your browser is on its way.")
    if (t / "slow").exists():
        while not (t / "enough").exists(): time.sleep(0.05)
    done()
sys.stdin.read()
"""
AGY = """
import json, os, pathlib, sys
t = pathlib.Path(os.environ["T"])
def note(**what):
    with open(t / "agy.log", "a") as f: f.write(json.dumps({"args": sys.argv[1:], **what}) + "\\n")
if sys.argv[1] == "usage":
    bucket = lambda window, left, **more: {"window": window, "remaining_fraction": left, **more}
    groups = [{"name": "Gemini Models", "buckets": [bucket("weekly", 0.75, reset_time="2027-01-06T17:12:51Z"), bucket("5h", 0.99)]},
              {"name": "Claude and GPT models", "buckets": [bucket("5h", 1)]}]
    print(json.dumps({"command": {"data": {"groups": groups}}}))
    sys.exit()
def out(**message): print(json.dumps({"jsonrpc": "2.0", **message}), flush=True)
def update(**what): out(method="session/update", params={"sessionId": "g1", "update": what})
def words(text, id): update(sessionUpdate="agent_message_chunk", messageId=id, content={"type": "text", "text": text})
asked = []
for line in sys.stdin:
    message = json.loads(line)
    method, values = message["method"], message["params"]
    asked.append([method, values])
    if method == "session/resume" and (t / "session-gone").exists():
        out(id=message["id"], error={"code": -32602, "message": "no such session"})
        continue
    if method != "session/prompt":
        # What was said before is told again: not an answer.
        if method == "session/resume": words("Old words.", "m0")
        out(id=message["id"], result={"sessionId": "g1"} if method == "session/new" else {})
        continue
    note(asked=asked, said=values["prompt"][0]["text"])
    asked = []
    update(sessionUpdate="agent_thought_chunk", content={"type": "text", "text": "Thinking."})
    if (t / "asks").exists():
        call = {"toolCallId": "c1", "name": "run_command", "title": "rm old", "rawInput": {"CommandLine": "rm old"}}
        update(sessionUpdate="tool_call", status="in_progress", **call)
        out(id="1", method="session/request_permission", params={"toolCall": call, "options": [
            {"optionId": "always", "kind": "allow_always"}, {"optionId": "yes", "kind": "allow_once"}, {"optionId": "no", "kind": "reject_once"}]})
        answer = json.loads(sys.stdin.readline())
        note(answer=answer)
        yes = answer["result"]["outcome"].get("optionId") == "yes"
        update(sessionUpdate="tool_call_update", toolCallId="c1", status="completed" if yes else "failed")
        if not yes:
            out(id=message["id"], result={"stopReason": "end_turn"})
            continue
    if (t / "fails").exists():
        for number, output in enumerate(({"output": "Command failed to run: no sandbox"}, {"output": "", "exit_code": 1}, {"output": "", "exit_code": 0})):
            update(sessionUpdate="tool_call", toolCallId=f"f{number}", status="in_progress", title="ls")
            update(sessionUpdate="tool_call_update", toolCallId=f"f{number}", status="completed", title="ls", rawOutput=output)
    import time
    while (t / "slow").exists() and not (t / "enough").exists(): time.sleep(0.05)
    words("Hello from Gemini.", "m1")
    out(id=message["id"], result={"stopReason": "end_turn"})
"""
WPCTL = """
import os, pathlib, sys
muted = pathlib.Path(os.environ["T"]) / "muted"
if sys.argv[1] != "get-volume":
    with open(muted.parent / "wpctl.log", "a") as f: f.write(" ".join(sys.argv[1:]) + "\\n")
if sys.argv[1] == "set-mute": muted.unlink(missing_ok=True)
print("Volume: 0.00 [MUTED]" if muted.exists() else "Volume: 0.80")
"""
PW_DUMP = """
import json
node = lambda id, name, kind: {"id": id, "info": {"props": {"node.name": name, "media.class": kind}}}
print(json.dumps([node(1, "bluez_output.headset", "Audio/Sink"), node(2, "bluez_input.headset", "Audio/Source")]))
"""
NOTIFY = """
import os, pathlib, sys
with open(pathlib.Path(os.environ["T"]) / "notify.log", "a") as f: f.write(" ".join(sys.argv[1:]) + "\\n")
"""
# The person's browser, and that they agree on the page.
XDG_OPEN = """
import sys, urllib.request
urllib.request.urlopen(sys.argv[1]).read()
"""


class Beeper(http.server.BaseHTTPRequestHandler):
    def answer(self, value, code=200):
        self.send_response(code)
        self.end_headers()
        self.wfile.write(json.dumps(value).encode())

    def values(self):
        return self.rfile.read(int(self.headers["Content-Length"])).decode()

    def known(self):
        if self.headers["Authorization"] == "Bearer secret":
            return True
        self.answer({"message": "Unauthorized"}, 401)

    def do_GET(self):
        path, _, query = self.path.partition("?")
        query = dict(urllib.parse.parse_qsl(query))
        if path == "/oauth/authorize":
            self.server.challenge = query["code_challenge"]
            self.send_response(302)
            back = urllib.parse.urlencode({"code": "agreed", "state": query["state"]})
            self.send_header("Location", f"{query['redirect_uri']}?{back}")
            self.end_headers()
        elif self.known():
            chat = {"id": "!a:x", "title": "Ana", "network": "WhatsApp", "type": "single", "lastActivity": "2026-12-01"}
            if path == "/v1/chats/search":
                found = [chat, {**chat, "id": "!b:x", "title": "Ana B", "lastActivity": "2026-12-02"}]
                closed = {**chat, "id": "!c:x", "isReadOnly": True}
                self.answer({"items": found if query["scope"] == "titles" else [found[0], closed]})
            elif path == "/v1/chats/%21a%3Ax":
                self.answer(chat)
            elif path == "/v1/chats/%21a%3Ax/messages/p1":
                self.server.looks += 1
                status = "PENDING" if self.server.looks < 2 else self.server.status
                self.answer({"sendStatus": {"status": status, "message": "Not on WhatsApp"}})
            else:
                self.answer({"message": "No such chat"}, 404)

    def do_POST(self):
        body = self.values()
        if self.path == "/oauth/register":
            self.answer({"client_id": "me"}, 201)
        elif self.path == "/oauth/token":
            values = dict(urllib.parse.parse_qsl(body))
            digest = hashlib.sha256(values["code_verifier"].encode()).digest()
            right = base64.urlsafe_b64encode(digest).decode().rstrip("=") == self.server.challenge
            self.answer({"access_token": "secret"} if right and values["code"] == "agreed" else {}, 200 if right else 400)
        elif self.path == "/oauth/revoke":
            self.server.posted.append((self.path, body))
            self.answer({})
        elif self.known():
            self.server.posted.append((self.path, json.loads(body)))
            sent = {"chatID": "!a:x", "pendingMessageID": "p1"}
            self.answer({"uploadID": "u1"} if self.path.startswith("/v1/assets") else sent)

    def log_message(self, *_):
        pass


class Whisper(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        self.server.asked.append(body)
        # What's said in turn N, however often it's asked: the words are
        # also read while they're being said.
        turn = max(1, len(self.server.desk.lines("record")))
        text, language = self.server.hears[min(turn, len(self.server.hears)) - 1]
        if isinstance(text, dict):
            text, language = text[b"\r\n\r\nauto\r\n" in body], language if b"\r\n\r\nauto\r\n" in body else "english"
        answer = json.dumps({"text": text, "language": language}).encode()
        self.send_response(200)
        self.end_headers()
        self.wfile.write(answer)

    def log_message(self, *_):
        pass


class Desk:
    """A made-up desktop: its folders, stand-ins and Whisper."""

    def __init__(self, turns, hears, languages=("en-US", "pt-BR"), microphone=""):
        self.path = pathlib.Path(tempfile.mkdtemp())
        for folder in ("bin", "turns", "run", "home"):
            (self.path / folder).mkdir()
        tools = {"pw-record": PW_RECORD, "pw-play": PW_PLAY, "claude": CLAUDE, "agy": AGY, "wpctl": WPCTL,
                 "pw-dump": PW_DUMP, "notify-send": NOTIFY, "xdg-open": XDG_OPEN}  # fmt: skip
        for name, code in tools.items():
            tool = self.path / "bin" / name
            tool.write_text(f"#!{sys.executable} -S\n{code}")
            tool.chmod(0o755)
        for number in range(1, turns + 1):
            (self.path / "turns" / str(number)).write_bytes(SPEECH)
        self.whisper = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Whisper)
        self.whisper.hears, self.whisper.asked, self.whisper.desk = list(hears), [], self
        threading.Thread(target=self.whisper.serve_forever, daemon=True).start()
        self.beeper = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Beeper)
        self.beeper.posted, self.beeper.looks, self.beeper.status = [], 0, "SUCCESS"
        threading.Thread(target=self.beeper.serve_forever, daemon=True).start()
        models = {"opus": "big", "sonnet": "middle"}
        (self.path / "config.json").write_text(json.dumps({
            "languages": languages, "speed": 1.2, "microphone": microphone, "transcripts": "~/Assistant", "speech": SPEECH_FILES,
            "beeper": f"http://127.0.0.1:{self.beeper.server_port}",
            "assistants": {"claude": {"title": "Claude", "model": "big", "alternatives": models},
                           "gemini": {"title": "Gemini", "model": "neon", "alternatives": {}}},
            "whisper": {"url": f"http://127.0.0.1:{self.whisper.server_port}", "command": []},
        }))  # fmt: skip

    def start(self, *args, stdout=None, **env):
        return subprocess.Popen(
            [sys.executable, SCRIPT, "--config", self.path / "config.json", *args],
            env={**os.environ, "T": str(self.path), "HOME": str(self.path / "home"), **env,
                 "XDG_RUNTIME_DIR": str(self.path / "run"), "XDG_STATE_HOME": str(self.path / "state"),
                 "PATH": f"{self.path}/bin:{os.environ['PATH']}"},
            stdout=stdout, stderr=subprocess.PIPE, text=True,
        )  # fmt: skip

    def run(self, *args, **env):
        process = self.start(*args, **env)
        _, errors = process.communicate(timeout=100)
        if process.returncode:
            raise AssertionError(errors)
        return errors

    def output(self, *args):
        process = self.start(*args, stdout=subprocess.PIPE)
        return process.communicate(timeout=60)[0]

    def lines(self, name):
        file = self.path / f"{name}.log"
        return file.read_text().splitlines() if file.exists() else []

    def status(self):
        file = self.path / "run/voice-assistant.json"
        return json.loads(file.read_text()) if file.exists() else {"phase": ""}

    def calls(self, name):
        return [json.loads(line) for line in self.lines(name)]

    def until(self, condition):
        deadline = time.monotonic() + 25
        while not condition():
            if time.monotonic() > deadline:
                raise AssertionError("timed out")
            time.sleep(0.05)

    def notes(self):
        return [file.read_text() for file in sorted((self.path / "home/Assistant").glob("*.md"))]


class Conversations(unittest.TestCase):
    def test_a_conversation_goes_on_and_is_written_down(self):
        desk = Desk(2, [("Open the browser.", "english"), ("And now?", "english")])
        desk.run("claude")
        first, second = desk.calls("claude")
        self.assertEqual(first["said"], "Open the browser.")
        self.assertNotIn("--resume", first["args"])
        self.assertEqual(second["args"][second["args"].index("--resume") + 1], "s1")
        self.assertIn("auto", first["args"])
        self.assertFalse([a for a in first["args"] if "dangerously" in a])
        # Two sentences for each answer.
        self.assertEqual(len(desk.lines("played")), 4)
        (note,) = desk.notes()
        self.assertEqual(note.count("**You**"), 2)
        self.assertIn("Opening it. Your browser is on its way.", note)
        self.assertNotIn("subagent", note)
        self.assertEqual(stat.S_IMODE((desk.path / "home/Assistant").stat().st_mode), 0o700)
        # The next key press goes on with it, in the same file; --new doesn't.
        for args, resumed, files in ((["claude"], True, 1), (["claude", "--new"], False, 2)):
            (desk.path / "record.log").unlink()
            (desk.path / "turns/2").unlink(missing_ok=True)
            desk.whisper.hears[:] = [("Hello again.", "english")]
            desk.run(*args)
            self.assertEqual("--resume" in desk.calls("claude")[-1]["args"], resumed)
            self.assertEqual(len(desk.notes()), files)

    def test_gemini(self):
        desk = Desk(2, [("Hello.", "english"), ("--help me", "english")])
        desk.run("gemini")
        first, second = desk.calls("agy")
        asked = dict(first["asked"])
        self.assertEqual(list(asked), ["initialize", "session/new", "session/set_mode", "session/set_model", "session/prompt"])
        told = asked["session/new"]["_meta"]["antigravity"]["systemPrompt"]["append"]
        self.assertTrue(told.startswith("You are a voice assistant"))
        self.assertEqual((asked["session/set_mode"]["modeId"], asked["session/set_model"]["modelId"]), ("auto", "neon"))
        self.assertEqual((first["said"], second["said"]), ("Hello.", "help me"))
        self.assertEqual(dict(second["asked"])["session/resume"]["sessionId"], "g1")
        (note,) = desk.notes()
        self.assertEqual(note.count("Hello from Gemini."), 2)
        self.assertNotIn("Old words", note)
        self.assertNotIn("Thinking", note)

    def allowed(self, name, what, setup="asks", wrong_first=False):
        """A typed message whose action waits, and what's answered: (desk,
        the request, everything the assistant was told after it)."""
        desk = Desk(0, [])
        for file in setup.split():
            (desk.path / file).touch()
        talking = desk.start(name, "--text=Clean up.")
        desk.until(lambda: desk.status().get("request"))
        request = desk.status()["request"]
        desk.until(lambda: desk.lines("notify"))
        self.assertIn("asks for permission", desk.lines("notify")[0])
        if wrong_first:  # pressed for one that's gone
            desk.run("--do", "allow", "--request", "another")
            time.sleep(1)
            self.assertEqual(desk.status()["request"], request)
        self.assertEqual(len(desk.calls("claude" if name == "claude" else "agy")), 1)
        desk.run("--do", what, "--request", request["id"])
        talking.communicate(timeout=20)
        self.assertEqual(talking.returncode, 0)
        self.assertIsNone(desk.status()["request"])
        return desk, request, desk.calls("claude" if name == "claude" else "agy")[1:]

    def test_claude_asks_and_is_allowed(self):
        desk, request, (told,) = self.allowed("claude", "allow", wrong_first=True)
        # All of it, as it is, to decide on.
        self.assertEqual((request["detail"], request["reason"], request["blocked"]), ("rm -r  'old files'", "a rule", False))
        self.assertEqual(told["answer"]["request_id"], "r1")
        self.assertEqual(told["answer"]["response"]["updatedInput"]["command"], "rm -r  'old files'")
        self.assertEqual([(a["what"], a["state"]) for a in desk.status()["actions"]], [("rm -r 'old files'", "done")])
        self.assertIn("**Action**", desk.notes()[0])
        (conversation,) = json.loads(desk.output("history"))
        self.assertEqual([(m["who"], m["text"]) for m in conversation["messages"]],
                         [("You", "Clean up."), ("Action", "rm -r 'old files' (done)"), ("Claude", "Removed.")])  # fmt: skip

    def test_claude_asks_and_is_refused(self):
        desk, _, (told,) = self.allowed("claude", "deny")
        self.assertEqual(told["answer"]["response"]["behavior"], "deny")
        self.assertEqual(desk.status()["actions"][0]["state"], "refused")
        self.assertIn("I left them.", desk.notes()[0])

    def test_gemini_asks(self):
        desk, request, (told,) = self.allowed("gemini", "allow")
        self.assertEqual((request["detail"], told["answer"]["result"]["outcome"]["optionId"]), ("rm old", "yes"))
        self.assertEqual(desk.status()["actions"][0]["state"], "done")
        # It ends its turn without a word when it's refused: no failure.
        desk, _, (told,) = self.allowed("gemini", "deny")
        self.assertEqual(told["answer"]["result"]["outcome"]["optionId"], "no")
        self.assertEqual((desk.status()["actions"][0]["state"], desk.status()["problem"]), ("refused", ""))
        self.assertIn("Okay, I won't.", desk.status()["answer"])

    def test_what_failed_is_told_apart(self):
        desk = Desk(0, [])
        (desk.path / "fails").touch()
        desk.run("gemini", "--text=List it.")
        self.assertEqual([a["state"] for a in desk.status()["actions"]], ["failed", "failed", "done"])

    def test_what_the_safety_check_stopped_can_be_allowed_once(self):
        desk, request, told = self.allowed("claude", "allow", "blocks")
        self.assertEqual((request["blocked"], request["reason"]), (True, "[Force push]"))
        self.assertEqual(len(told), 1)
        self.assertIn("git push --force", told[0]["said"])
        self.assertEqual([a["state"] for a in desk.status()["actions"]], ["refused", "done"])
        self.assertIn("Pushed.", desk.notes()[0])
        # Refused, it isn't told anything; and stopped again, it stays so.
        self.assertEqual(self.allowed("claude", "deny", "blocks")[2], [])
        desk, _, told = self.allowed("claude", "allow", "blocks blocks-always")
        self.assertEqual(len(told), 1)
        self.assertEqual([a["state"] for a in desk.status()["actions"]], ["refused", "refused"])

    def test_stop_while_it_asks_allows_nothing(self):
        for name in ("claude", "gemini"):
            desk = Desk(0, [])
            (desk.path / "asks").touch()
            talking = desk.start(name, "--text=Clean up.")
            desk.until(lambda: desk.status().get("request"))
            desk.run("--do", "stop")
            talking.communicate(timeout=20)
            self.assertEqual(talking.returncode, 0)
            self.assertNotIn("allow", json.dumps(desk.calls("claude")[1:]) + json.dumps(desk.calls("agy")[1:]))
            self.assertEqual((desk.status()["request"], desk.status()["actions"][0]["state"]), (None, "stopped"))

    def test_a_typed_message(self):
        desk = Desk(0, [])
        desk.run("claude", "--text=Open ~/a_b.txt")
        self.assertEqual(desk.calls("claude")[0]["said"], "Open ~/a_b.txt")
        self.assertFalse(desk.lines("record") or desk.whisper.asked)
        self.assertEqual(len(desk.lines("played")), 2)
        self.assertEqual((desk.status()["phase"], desk.status()["said"]), ("", "Open ~/a_b.txt"))
        # One that's typed, or an answer again, doesn't cut off a recording,
        # which has nothing it could be added to yet.
        (desk.path / "record.log").unlink(missing_ok=True)
        talking = desk.start("claude", "--message")
        desk.until(lambda: desk.lines("record"))
        for args in (["gemini", "--text=Hi"], ["claude", "--text=Hi"], ["claude", "--again"], ["claude", "--model", "sonnet"]):
            with self.assertRaisesRegex(AssertionError, "conversation open"):
                desk.run(*args)
        self.assertIsNone(talking.poll())
        desk.run("--do", "stop")
        talking.communicate(timeout=10)

    def test_a_message_while_claude_works_is_part_of_the_turn(self):
        for late in (False, True):  # in the middle, or read once it was done
            desk = Desk(0, [])
            (desk.path / "busy").touch()
            if late:
                (desk.path / "late").touch()
            talking = desk.start("claude", "--text=Clean up.")
            desk.until(lambda: desk.status().get("actions"))
            desk.run("claude", "--text=And the photos.")
            talking.communicate(timeout=30)
            self.assertEqual(talking.returncode, 0)
            # The same process, which is told once.
            self.assertEqual([call["said"] for call in desk.calls("claude")], ["Clean up.", "And the photos."])
            status = desk.status()
            self.assertEqual((status["said"], status["queued"]), ("Clean up.\n\nAnd the photos.", ""))
            self.assertEqual((status["answer"].strip(), status["problem"]), ("Did both.", ""))
            (note,) = desk.notes()
            self.assertEqual((note.count("**You**"), note.count("**Claude**")), (2, 1))

    def test_a_message_while_gemini_works_waits_for_the_end(self):
        desk = Desk(0, [])
        (desk.path / "slow").touch()
        talking = desk.start("gemini", "--text=One.")
        desk.until(lambda: desk.calls("agy"))
        desk.run("gemini", "--text=Two.")
        self.assertEqual(desk.status()["queued"], "Two.")
        with self.assertRaisesRegex(AssertionError, "conversation open"):
            desk.run("claude", "--text=Not for you.")
        time.sleep(1)
        self.assertEqual(len(desk.calls("agy")), 1)  # it would start over
        (desk.path / "enough").touch()
        talking.communicate(timeout=30)
        self.assertEqual([call["said"] for call in desk.calls("agy")], ["One.", "Two."])
        self.assertEqual((desk.status()["said"], desk.status()["queued"]), ("Two.", ""))
        self.assertEqual(desk.notes()[0].count("Hello from Gemini."), 2)

    def test_a_message_is_recorded_while_it_works(self):
        for what in ("send", "discard", "stop"):
            desk = Desk(1, [("And the photos.", "english")])
            (desk.path / "slow").touch()
            talking = desk.start("claude", "--text=Clean up.", PLAY_SECONDS="20")
            desk.until(lambda: desk.lines("played"))
            desk.run("claude", "--message")
            # It's quiet at once, and goes on working.
            desk.until(lambda: desk.status()["adding"] == "And the photos.")
            status = desk.status()
            self.assertEqual((status["recording"], status["phase"], status["said"]), ("listening", "thinking", "Clean up."))
            desk.run("claude", "--message")  # not twice
            self.assertEqual(len(desk.lines("record")), 1)
            if what == "send":  # its turn ends first: the message isn't lost
                (desk.path / "enough").touch()
                desk.until(lambda: desk.status()["phase"] == "waiting")
                self.assertEqual(desk.status()["recording"], "listening")
            played = len(desk.lines("played"))
            desk.run("--do", what)
            desk.until(lambda: desk.status()["recording"] == "")
            if what == "discard":
                self.assertIsNone(talking.poll())
                self.assertEqual((desk.status()["phase"], desk.status()["adding"]), ("thinking", ""))
                (desk.path / "enough").touch()
            if what == "send":
                desk.until(lambda: len(desk.lines("played")) > played)  # heard again
                desk.run("--do", "stop")
            talking.communicate(timeout=30)
            self.assertEqual(talking.returncode, 0)
            said = [call["said"] for call in desk.calls("claude")]
            self.assertEqual(said, ["Clean up.", *(["And the photos."] if what == "send" else [])])
            self.assertEqual((desk.status()["phase"], desk.status()["recording"]), ("", ""))

    def test_a_voice_message_is_sent_once_it_is_allowed(self):
        desk = Desk(0, [])
        with self.assertRaisesRegex(AssertionError, "isn't connected"):
            desk.run("beeper", "chats", "Ana")
        desk.run("claude", "--text=Hello.")
        self.assertNotIn("beeper", " ".join(desk.calls("claude")[0]["args"]))
        desk.run("beeper", "connect")
        token = desk.path / "state/voice-assistant/beeper.json"
        self.assertEqual(stat.S_IMODE(token.stat().st_mode), 0o600)
        chats = json.loads(desk.output("beeper", "chats", "Ana"))
        self.assertEqual([chat["id"] for chat in chats], ["!b:x", "!a:x"])  # none that can't be written in
        with self.assertRaisesRegex(AssertionError, "no conversation open"):
            desk.run("beeper", "send", "!a:x", "Oi!")
        (desk.path / "slow").touch()
        talking = desk.start("claude", "--text=Tell Ana.")
        desk.until(lambda: len(desk.calls("claude")) == 2)
        self.assertIn("beeper send", " ".join(desk.calls("claude")[1]["args"]))
        with self.assertRaisesRegex(AssertionError, "No such chat"):
            desk.run("beeper", "send", "!z:x", "Oi!")
        for what, status, wanted in (("deny", "", "didn't allow"), ("allow", "SUCCESS", ""), ("allow", "FAIL_PERMANENT", "Not on WhatsApp")):
            desk.beeper.status, desk.beeper.looks = status, 0
            sending = desk.start("beeper", "send", "!a:x", "Oi, Ana! Eu *não* vou hoje.", stdout=subprocess.PIPE)
            desk.until(lambda: desk.status()["request"])
            request = desk.status()["request"]
            self.assertEqual(request["detail"], "Send this voice message to Ana (WhatsApp):\n\nOi, Ana! Eu não vou hoje.")
            self.assertFalse(desk.beeper.posted)  # not before the yes
            desk.run("--do", what, "--request", request["id"])
            said, errors = sending.communicate(timeout=30)
            if wanted:
                self.assertIn(wanted, errors)
                self.assertNotIn("Sent", said)
            else:
                self.assertEqual(said.strip(), "Sent to Ana (WhatsApp).")
            if what == "allow":
                (_, file), (where, message) = desk.beeper.posted
                self.assertEqual(base64.b64decode(file["content"])[:4], b"OggS")
                self.assertEqual((where, message["attachment"]["type"]), ("/v1/chats/%21a%3Ax/messages", "voice-note"))
                self.assertGreater(message["attachment"]["duration"], 1)
                desk.beeper.posted.clear()
            desk.until(lambda: not desk.status()["request"])
        # Stopped while it's asked: a no.
        sending = desk.start("beeper", "send", "!a:x", "Oi!")
        desk.until(lambda: desk.status()["request"])
        desk.run("--do", "stop")
        self.assertIn("didn't allow", sending.communicate(timeout=30)[1])
        talking.communicate(timeout=30)
        self.assertFalse(desk.beeper.posted)
        desk.run("beeper", "disconnect")
        self.assertFalse(token.exists())
        self.assertEqual(desk.beeper.posted, [("/oauth/revoke", "token=secret")])

    def test_the_voice_can_be_off_and_an_answer_read_again(self):
        desk = Desk(0, [])
        self.assertTrue(json.loads(desk.output("list"))["voice"])
        desk.run("--do", "mute")
        self.assertFalse(json.loads(desk.output("list"))["voice"])
        desk.run("claude", "--text=Hello.")
        self.assertFalse(desk.lines("played"))
        self.assertIn("on its way", desk.status()["answer"])
        desk.run("claude", "--again")
        self.assertEqual((len(desk.lines("played")), len(desk.calls("claude"))), (2, 1))
        desk.run("--do", "unmute")
        # Switched off in the middle of an answer: cut off there.
        talking = desk.start("claude", "--text=Hello.", PLAY_SECONDS="20")
        desk.until(lambda: len(desk.lines("played")) == 3)
        desk.run("--do", "mute")
        talking.communicate(timeout=10)
        self.assertEqual((talking.returncode, len(desk.lines("played"))), (0, 3))
        self.assertNotIn("[interrupted]", desk.notes()[0])

    def test_the_model_and_the_conversation_can_be_picked(self):
        desk = Desk(0, [])
        desk.run("claude", "--text=First one.")
        time.sleep(1)  # the files are named by the second
        desk.run("claude", "--new", "--text=Second one.")
        desk.run("claude", "--model", "sonnet")
        claude, gemini = json.loads(desk.output("list"))["assistants"]
        self.assertEqual((claude["model"], claude["conversation"]), ("middle", "Second one."))
        self.assertEqual(claude["models"], [{"name": "opus", "model": "big"}, {"name": "sonnet", "model": "middle"}])
        self.assertEqual((gemini["model"], gemini["conversation"]), ("neon", ""))
        first = json.loads(desk.output("history"))[1]["file"]
        desk.run("claude", "--open", first)
        self.assertEqual(json.loads(desk.output("list"))["assistants"][0]["conversation"], "First one.")
        desk.run("claude", "--text=Third.")
        call = desk.calls("claude")[-1]
        self.assertIn("--resume", call["args"])
        self.assertEqual(call["args"][call["args"].index("--model") + 1], "middle")
        self.assertIn("Third.", pathlib.Path(first).read_text())
        for args in (["gemini", "--open", first], ["claude", "--open", "/etc/passwd"], ["claude", "--model", "gpt"]):
            with self.assertRaises(AssertionError):
                desk.run(*args)
        # Without the assistant's own session it's told where to read it.
        (desk.path / "state/voice-assistant/claude.json").unlink()
        desk.run("claude", "--open", first)
        desk.run("claude", "--text=Fourth.")
        call = desk.calls("claude")[-1]
        self.assertNotIn("--resume", call["args"])
        self.assertIn(f"written down in {first}: read it", " ".join(call["args"]))

    def test_the_key_stops_an_answer_and_the_conversation(self):
        desk = Desk(1, [("Tell me a story.", "english")])
        (desk.path / "slow").touch()
        talking = desk.start("claude", PLAY_SECONDS="20")
        desk.until(lambda: desk.lines("played"))
        desk.run("claude")
        talking.communicate(timeout=10)
        self.assertEqual(talking.returncode, 0)
        self.assertEqual(len(desk.lines("record")), 1)  # it didn't listen again
        self.assertIn("[interrupted]", desk.notes()[0])
        # The next press goes on with the same conversation.
        (desk.path / "slow").unlink()
        (desk.path / "turns/2").write_bytes(SPEECH)
        (desk.path / "record.log").write_text("")
        (desk.path / "turns/2").rename(desk.path / "turns/1")
        desk.whisper.hears[:] = [("Go on.", "english")]
        desk.run("claude")
        self.assertIn("--resume", desk.calls("claude")[-1]["args"])

    def test_the_key_stops_it_while_it_listens(self):
        desk = Desk(0, [])
        talking = desk.start("claude")
        desk.until(lambda: desk.lines("record"))
        time.sleep(0.5)
        pressed = time.monotonic()
        desk.run("claude")
        talking.communicate(timeout=10)
        self.assertEqual(talking.returncode, 0)
        self.assertLess(time.monotonic() - pressed, 8)  # not the 15 s of silence

    def test_goodbye_is_only_a_word(self):
        desk = Desk(1, [("Goodbye.", "english")])
        desk.run("claude")
        self.assertEqual(desk.calls("claude")[0]["said"], "Goodbye.")

    def test_the_other_key_changes_assistant(self):
        desk = Desk(0, [("Hello.", "english")])
        (desk.path / "turns/2").write_bytes(SPEECH)
        talking = desk.start("claude")
        desk.until(lambda: desk.lines("record"))
        time.sleep(0.5)
        desk.run("gemini")
        talking.communicate(timeout=60)
        self.assertEqual((len(desk.calls("claude")), len(desk.calls("agy"))), (0, 1))

    def test_another_model_by_voice(self):
        desk = Desk(2, [("Use Sonnet.", "english"), ("Hello.", "english")])
        desk.run("claude")
        (call,) = desk.calls("claude")
        self.assertEqual(call["args"][call["args"].index("--model") + 1], "middle")

    def test_a_language_nobody_speaks_is_heard_again(self):
        desk = Desk(1, [({True: "Olá", False: "Hello."}, "galician")])
        desk.run("claude")
        self.assertIn(b"\r\n\r\nauto\r\n", desk.whisper.asked[-2])
        self.assertIn(b"\r\n\r\nen\r\n", desk.whisper.asked[-1])
        self.assertEqual(desk.calls("claude")[0]["said"], "Hello.")

    def test_a_session_that_is_gone_starts_over(self):
        for name in ("claude", "agy"):
            desk = Desk(2, [("One.", "english"), ("Two.", "english")])
            (desk.path / "session-gone").touch()
            desk.run("claude" if name == "claude" else "gemini")
            calls = desk.calls(name)
            if name == "claude":
                self.assertEqual(["--resume" in c["args"] for c in calls], [False, True, False])
            self.assertEqual(calls[-1]["said"], "Two.")
            self.assertNotIn("read it first", json.dumps(calls[0]))
            self.assertIn("read it first", json.dumps(calls[-1]))
            self.assertFalse(desk.lines("notify"))

    def test_an_error_is_said_and_shown(self):
        desk = Desk(1, [("Hello.", "english")])
        (desk.path / "limit").touch()
        desk.run("claude")
        self.assertIn("You've hit your limit", desk.lines("notify")[0])
        # It's still there for the tab once it's over.
        self.assertEqual((desk.status()["phase"], desk.status()["problem"]), ("", "Claude couldn't answer. You've hit your limit"))
        self.assertTrue(desk.lines("played"))

    def test_a_muted_microphone_is_said(self):
        desk = Desk(1, [])
        (desk.path / "muted").touch()
        desk.run("claude")
        self.assertIn("microphone is muted", desk.lines("notify")[0])
        self.assertFalse(desk.lines("record"))
        self.assertTrue(desk.status()["muted"] and desk.status()["problem"])
        self.assertFalse(desk.lines("wpctl"))  # only the person opens it
        desk.run("--do", "unmute-microphone")
        self.assertEqual(desk.lines("wpctl"), ["set-mute @DEFAULT_AUDIO_SOURCE@ 0"])
        self.assertEqual((desk.status()["muted"], desk.status()["problem"]), (False, ""))

    def test_silence_ends_it_and_a_dead_microphone_is_said(self):
        quiet, dead = Desk(0, []), Desk(0, [], microphone="bluez_input")
        (dead.path / "dead").touch()
        with concurrent.futures.ThreadPoolExecutor() as both:
            list(both.map(lambda desk: desk.run("claude"), (quiet, dead)))
        self.assertFalse(quiet.lines("notify"))
        self.assertIn("microphone is silent", dead.lines("notify")[0])
        self.assertIn("--target bluez_input.headset", dead.lines("record")[0])

    def test_a_message_waits_to_be_sent_and_can_be_paused(self):
        desk = Desk(2, [("Open the", "english"), ("Open the browser.", "english")])
        talking = desk.start("claude", "--message", PLAY_SECONDS="1")
        # The words are there while it's recording.
        desk.until(lambda: desk.status().get("said") == "Open the")
        self.assertEqual((desk.status()["assistant"], desk.status()["phase"]), ("claude", "listening"))
        time.sleep(3.5)  # said, and a silence that would send it otherwise
        self.assertEqual(desk.status()["phase"], "listening")
        desk.run("--do", "pause")
        desk.until(lambda: desk.status()["phase"] == "paused")
        recorded, asked = desk.status()["seconds"], len(desk.lines("record"))
        time.sleep(1.5)
        self.assertEqual((desk.status()["seconds"], len(desk.lines("record"))), (recorded, asked))
        self.assertFalse(desk.calls("claude"))
        desk.run("--do", "pause")  # goes on
        desk.until(lambda: desk.status()["said"] == "Open the browser.")
        desk.until(lambda: desk.status()["seconds"] > recorded)
        desk.run("--do", "send")
        desk.until(lambda: desk.status()["phase"] == "speaking")
        self.assertIn("Your browser is on its way.", desk.status()["answer"])
        talking.communicate(timeout=15)
        self.assertEqual(talking.returncode, 0)
        # One message: it didn't listen again, and it's over.
        self.assertEqual(len(desk.lines("record")), 2)
        self.assertEqual(desk.status()["phase"], "")
        (call,) = desk.calls("claude")
        self.assertEqual(call["said"], "Open the browser.")

    def test_a_paused_message_can_be_sent_or_dropped(self):
        for what, calls in (("send", 1), ("stop", 0)):
            desk = Desk(1, [("Hello.", "english")])
            talking = desk.start("claude", "--message")
            desk.until(lambda: desk.status().get("seconds", 0) >= 1)
            desk.run("--do", "pause")
            desk.until(lambda: desk.status()["phase"] == "paused")
            desk.run("--do", what)
            talking.communicate(timeout=15)
            self.assertEqual((talking.returncode, len(desk.calls("claude"))), (0, calls))

    def test_a_message_can_be_edited_before_it_is_sent(self):
        for pause, ending, sent in (
            (True, ["send", "--text=Abre o navegador para mim, por favor."], ["Abre o navegador para mim, por favor."]),
            (False, ["send"], ["Open the browser."]),
            (False, ["discard"], []),
        ):
            desk = Desk(1, [("Open the browser.", "english")])
            talking = desk.start("claude", "--message")
            desk.until(lambda: desk.status().get("seconds", 0) >= 1)
            if pause:
                desk.run("--do", "pause")
                desk.until(lambda: desk.status()["phase"] == "paused")
            desk.run("--do", "edit")
            desk.until(lambda: desk.status()["phase"] == "editing")
            self.assertEqual(desk.status()["said"], "Open the browser.")
            time.sleep(0.5)
            self.assertFalse(desk.calls("claude"))  # it waits
            read = len(desk.whisper.asked)
            desk.run("--do", *ending)
            talking.communicate(timeout=30)
            self.assertEqual(talking.returncode, 0)
            self.assertEqual([call["said"] for call in desk.calls("claude")], sent)
            self.assertEqual(len(desk.whisper.asked), read)  # not read over the edit
            for words in sent:
                self.assertIn(words, desk.notes()[0])

    def test_a_message_beside_can_be_edited(self):
        for what in ("send", "discard"):
            desk = Desk(1, [("And the photos.", "english")])
            (desk.path / "slow").touch()
            talking = desk.start("claude", "--text=Clean up.", PLAY_SECONDS="1")
            desk.until(lambda: desk.lines("played"))
            desk.run("claude", "--message")
            desk.until(lambda: desk.status()["adding"] == "And the photos.")
            desk.run("--do", "edit")
            desk.until(lambda: desk.status()["recording"] == "editing")
            self.assertEqual((desk.status()["adding"], desk.status()["said"]), ("And the photos.", "Clean up."))
            (desk.path / "enough").touch()  # the turn ends; the edit is waited for
            desk.until(lambda: desk.status()["phase"] == "waiting")
            desk.run("--do", what, *(["--text=And the videos."] if what == "send" else []))
            talking.communicate(timeout=30)
            self.assertEqual(talking.returncode, 0)
            said = [call["said"] for call in desk.calls("claude")]
            self.assertEqual(said, ["Clean up.", *(["And the videos."] if what == "send" else [])])

    def test_a_button_with_nothing_open_clears_up(self):
        desk = Desk(0, [])
        (desk.path / "run/voice-assistant.json").write_text('{"phase": "speaking"}')
        desk.run("--do", "stop")
        self.assertEqual(desk.status()["phase"], "")

    def test_usage(self):
        desk = Desk(0, [])
        claude, gemini = json.loads(desk.output("usage")).values()
        self.assertEqual([(x["name"], x["used"]) for x in claude["limits"]], [("5 hours", 30), ("Week", 3)])
        self.assertTrue(all(x["resets"] for x in claude["limits"]))
        self.assertEqual([(x["name"], x["used"]) for x in gemini["limits"]], [("5 hours", 1), ("Week", 25)])
        self.assertEqual(gemini["limits"][1]["resets"], 1799255571)
        self.assertIsNone(gemini["limits"][0]["resets"])
        (call,) = desk.calls("claude")
        self.assertIn("/usage", call["args"])
        self.assertIn("disableAllHooks", " ".join(call["args"]))
        (desk.path / "day").touch()  # as it's written on some days
        self.assertEqual(json.loads(desk.output("usage"))["claude"], claude)
        (desk.path / "bin/agy").write_text("#!/bin/sh\necho not logged in\n")
        claude, gemini = json.loads(desk.output("usage")).values()
        self.assertTrue(claude["limits"] and gemini["error"] and not gemini["limits"])

    def test_history(self):
        desk = Desk(0, [])
        folder = desk.path / "home/Assistant"
        self.assertEqual(json.loads(desk.output("history")), [])
        folder.mkdir()
        (folder / "2026-12-01 10.00.00 Claude.md").write_text(
            "# Claude, 2026-12-01 10:00\n\n**You** (2026-12-01 10:00): Hi\n\n**Claude** (2026-12-01 10:01): Two\n\n**lines**\n"
        )
        (folder / "2026-12-02 10.00.00 Gemini.md").write_text("# Gemini\n\n**You** (2026-12-02 10:00): Hey\n")
        (folder / "notes.md").write_text("not a conversation")
        gemini, claude = json.loads(desk.output("history"))
        self.assertEqual((gemini["assistant"], claude["assistant"]), ("gemini", "claude"))
        self.assertEqual([(m["who"], m["text"]) for m in claude["messages"]], [("You", "Hi"), ("Claude", "Two\n\n**lines**")])


class Speech(unittest.TestCase):
    def test_both_languages_have_a_woman_s_voice(self):
        import numpy

        for lang, text in (("en", "I opened the document you asked for."), ("pt", "Abri o documento que você pediu.")):
            sound = numpy.frombuffer(b"".join(VOICES.speak(text, lang)), dtype="<i2").astype(float)
            self.assertGreater(len(sound) / VOICES.rate, 1)
            self.assertGreater(sound.std(), 300)
            # The pitch, from how the loud pieces repeat themselves: a
            # man's is around 120 Hz, a woman's around 200.
            pitches, size = [], int(VOICES.rate * 0.085)
            for start in range(0, len(sound) - size, size // 2):
                piece = sound[start : start + size] - sound[start : start + size].mean()
                if piece.std() < sound.std():
                    continue
                same = numpy.correlate(piece, piece, "full")[size - 1 :]
                low, high = VOICES.rate // 350, VOICES.rate // 70
                pitches.append(VOICES.rate / (low + same[low:high].argmax()))
            print(lang, "pitch", round(float(numpy.median(pitches))), "Hz")
            self.assertGreater(numpy.median(pitches), 150)

    def test_it_can_talk_faster(self):
        fast = va.Voices(SPEECH_FILES, ["en-US", "pt-BR"], 1.25)
        for lang, text in (("en", "I opened the document you asked for."), ("pt", "Abri o documento que você pediu.")):
            usual, less = (len(b"".join(voices.speak(text, lang))) for voices in (VOICES, fast))
            self.assertAlmostEqual(usual / less, 1.25, places=2)

    def test_brazilian_goes_on_from_a_brazilian_sentence(self):
        # One short sentence in five had Portugal's accent without it. That
        # sentence itself is cut off: what's left is as long as its own words.
        self.assertEqual(list(VOICES.leads), ["pt"])
        self.assertEqual(VOICES.leads["pt"][0], va.LEAD_INS["pt-BR"])
        text = "Está tudo pronto."
        sound = b"".join(VOICES.speak(text, "pt"))
        seconds = float(VOICES._seconds(VOICES.models, text, "pt"))
        self.assertAlmostEqual(len(sound) / 2 / VOICES.rate, seconds, places=2)
        self.assertLess(seconds, 2.5)
        # The same one each time: with chance in it, its accent would be too.
        again = VOICES._lead_in(VOICES.models, va.LEAD_INS["pt-BR"], "pt")[1]
        self.assertLess(abs(again - VOICES.leads["pt"][1]).max(), 0.1)

    def test_the_assistants_are_told_which_country_s(self):
        desk = Desk(0, [])
        desk.run("claude", "--text=Hello.")
        self.assertIn("American English or Brazilian Portuguese", " ".join(desk.calls("claude")[0]["args"]))

    def test_a_long_sentence_is_said_in_pieces(self):
        text = "and then we went on to the next one " * 25
        pieces = list(VOICES.pieces(text))
        self.assertTrue(len(pieces) > 1 and all(len(piece) <= VOICES.LONGEST for piece in pieces))
        self.assertEqual(" ".join(pieces), text.strip())
        self.assertEqual([len(piece) for piece in VOICES.pieces("a" * 700)], [300, 300, 100])
        self.assertEqual(list(VOICES.speak(" ... ", "en")), [])

    def test_a_letter_it_doesn_t_know_is_left_out(self):
        self.assertTrue(b"".join(VOICES.speak("Hello \U0001f600 \u4e00 there", "en")))


class Text(unittest.TestCase):
    def test_sentences(self):
        cut = va.Sentences()
        pieces = ["Hi the", "re. It has 3.5 GB", ".\n```sh\nrm -rf. x\n", "```\n**Done**, see [the page](http://x.y).", " 1. One"]
        said = [s for piece in pieces for s in cut.add(piece)] + list(cut.flush())
        self.assertEqual(said, ["Hi there.", "It has 3.5 GB.", "Done, see the page.", "1. One"])

    def test_speakable(self):
        self.assertEqual(va.speakable("# Title 🎉 `snake_case` _yes_"), "Title snake_case yes")
        self.assertEqual(va.speakable("---"), "")

    def test_spelled_out(self):
        for lang, text, said in (
            ("en", "It's $12.50, not $1,250 or €1.", "It's 12 dollars and 50 cents, not 1250 dollars or 1 euro."),
            ("pt", "Custa R$ 12,50 ou R$1.250,00.", "Custa 12 reais e 50 centavos ou 1250 reais."),
            ("en", "It's in notes.txt. Version 3.5 is out.", "It's in notes dot txt. Version 3.5 is out."),
            ("pt", "Abri example.com às 15:45.", "Abri example ponto com às 15:45."),
        ):
            self.assertEqual(va.spelled_out(text, lang), said)

    def test_language(self):
        both = ["en", "pt"]
        self.assertEqual(va.language_of("O navegador está aberto para você.", both, "en"), "pt")
        self.assertEqual(va.language_of("The browser is open.", both, "pt"), "en")
        self.assertEqual(va.language_of("Spotify!", both, "pt"), "pt")


if __name__ == "__main__":
    # Each test waits for speech in real time, so several at once. Each has
    # voices of its own to load and speak with, though: on GitHub's four
    # cores six of them kept one another from hearing anything in time.
    tests = [t for group in unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__]) for t in group]
    with concurrent.futures.ThreadPoolExecutor(max(2, min(6, (os.cpu_count() or 1) // 2))) as pool:
        results = list(pool.map(lambda test: (test, test.run()), tests))
    failed = False
    for test, result in results:
        problems = result.failures + result.errors
        failed = failed or bool(problems)
        print("not ok" if problems else "ok", test.id())
        for _, trace in problems:
            print(trace)
    sys.exit(failed)
