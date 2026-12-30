# The voice assistant (modules/apps/voice-assistant), whole conversations
# of it: the real command with its real voices and speech detection, and
# stand-ins for the microphone, the speakers, Whisper, `claude` and `agy`
# (tests/voice-assistant/test.py). What's said to it is its own voice.
#
#   nix build .#checks.x86_64-linux.voice-assistant -L
{ pkgs, build }:

pkgs.runCommand "voice-assistant-test" {
  nativeBuildInputs = [ build.python pkgs.opus-tools ];
  VOICE_ASSISTANT = ../modules/apps/voice-assistant/voice-assistant.py;
  SPEECH = build.speech;
} ''
  export HOME=$PWD
  python3 ${./voice-assistant/test.py} -v
  touch $out
''
