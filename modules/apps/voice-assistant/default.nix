{ config, lib, pkgs, gpus, ... }:

# Talking to an AI assistant out loud (docs/voice-assistant.md): the
# `voice-assistant` command, which the dashboard's AI tab runs
# (home/caelestia-voice), and the options both assistants share. Not a
# module of its own to pick: apps/voice-claude.nix and
# apps/voice-gemini.nix each import it and add their assistant, so either
# can be left out, and with both left out none of this is installed.
#
# Nothing runs until Talk is pressed there, and nothing is left running after a
# conversation. Speech is turned into text and back on this computer.
let
  cfg = config.succubios.voiceAssistant;

  # Supertonic reads the answers out: one model, and one voice (F1, a calm
  # woman's) for all the languages. On the processor, half a second or so
  # before it starts. Free to use, short of a list of harmful uses
  # (OpenRAIL-M).
  supertonic = file: hash: pkgs.fetchurl {
    url = "https://huggingface.co/Supertone/supertonic-3/resolve/3cadd1ee6394adea1bd021217a0e650ede09a323/${file}";
    inherit hash;
  };
  speech = lib.mapAttrs (_: file: "${file}") {
    duration_predictor = supertonic "onnx/duration_predictor.onnx" "sha256-w+uRQU1f+KeiObf+njTn4r+KgUDYN1/7FHGLHGOTJds=";
    text_encoder = supertonic "onnx/text_encoder.onnx" "sha256-x779XqjDEZdp6KbBSGxO3Go7yDZcZ2IciBu7d0uZAv8=";
    vector_estimator = supertonic "onnx/vector_estimator.onnx" "sha256-iDrIaOoCde8OmRUk3GTxazwDdu/XwyCva1P1t4DXxhw=";
    vocoder = supertonic "onnx/vocoder.onnx" "sha256-CF3nbdjo1YNtbKZoJmAfYVk5IY+Q5Rn3DuijbtKkxLo=";
    tts = supertonic "onnx/tts.json" "sha256-QgeNOu8c1Dq0MCHzxU9H0tdc60519ifxGIkBKLBqDQk=";
    unicode_indexer = supertonic "onnx/unicode_indexer.json" "sha256-m/c0bkOIOoH4ZFyBIk94bUPFtX82QfbnZxp9bEk8sk8=";
    voice = supertonic "voice_styles/F1.json" "sha256-u97G7gAjHCx0KtBUg99TNMqztS/aO6OOagcFnEVj28I=";
  };

  # Whisper on the GPU through Vulkan, which AMD, Intel and NVIDIA all
  # have, with its large-v3-turbo model (1.6 GB). Without a GPU a smaller
  # one: large-v3-turbo takes longer than the speech itself on most CPUs.
  gpu = gpus != [ ];
  whisperModel =
    if gpu then pkgs.fetchurl {
      url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin";
      hash = "sha256-H8cPd0046xaZk6w5Huo1fvR8iHV+9y7llDh5t+jivGk=";
    } else pkgs.fetchurl {
      url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q8_0.bin";
      hash = "sha256-Scj7ArZeYEnV+mwE+B9TuGe17JVAQGgSxkPxdzF/d58=";
    };
  whisperCpp = pkgs.whisper-cpp.override { vulkanSupport = gpu; };

  python = pkgs.python3.withPackages (ps: [ ps.onnxruntime ps.numpy ps.pysilero-vad ]);

  settings = pkgs.writeText "voice-assistant.json" (builtins.toJSON {
    inherit (cfg) languages microphone speed transcripts;
    assistants = lib.mapAttrs (_: assistant: { inherit (assistant) title model alternatives; }) cfg.assistants;
    inherit speech;
    # Beeper Desktop's own interface, where it always is. Without Beeper, or
    # until it's connected, nothing asks there.
    beeper = "http://127.0.0.1:23373";
    whisper = {
      url = cfg.whisperUrl;
      # Not even named with a server of the machine's own, so that the
      # model isn't downloaded for nothing.
      command = lib.optionals (cfg.whisperUrl == "") [ "${whisperCpp}/bin/whisper-server" "--model" "${whisperModel}" ];
    };
  });

  # `claude`, `agy` and the tools they run come from the session's PATH.
  command = pkgs.writeShellScriptBin "voice-assistant" ''
    export PATH=${lib.makeBinPath [ pkgs.pipewire pkgs.wireplumber pkgs.libnotify pkgs.opus-tools pkgs.xdg-utils ]}:$PATH
    exec ${python}/bin/python3 ${./voice-assistant.py} --config ${settings} "$@"
  '';
in
{
  options.succubios.voiceAssistant = {
    assistants = lib.mkOption {
      default = { };
      description = "The assistants there are, each added by its own module.";
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          title = lib.mkOption {
            type = lib.types.str;
            description = "Its name, as the written-down conversations have it.";
          };
          model = lib.mkOption {
            type = lib.types.str;
            description = "The model that answers.";
          };
          alternatives = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = ''Models to pick from in the AI tab, or by saying "use NAME": the name, in small letters, and the model's ID.'';
          };
        };
      });
    };
    languages = lib.mkOption {
      type = lib.types.nonEmptyListOf (lib.types.enum [ "en-US" "pt-BR" ]);
      default = [ "en-US" ];
      example = [ "en-US" "pt-BR" ];
      description = "The languages spoken with it: American English and Brazilian Portuguese. The answers are written and read out in that country's way. With more than one, which one it hears is recognised each time.";
    };
    microphone = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "bluez_input";
      description = "Part of the PipeWire name (`wpctl inspect <id>`, node.name) of the microphone to listen to. The default input when empty, or when there's no such microphone at the moment.";
    };
    speed = lib.mkOption {
      type = lib.types.numbers.between 0.7 1.6;
      default = 1.35;
      example = 1.0;
      description = "How fast the answers are read out: 1 is the voice's own pace, 1.35 a third faster. The pitch stays the same.";
    };
    transcripts = lib.mkOption {
      type = lib.types.str;
      default = "~/Documents/Assistant";
      description = "The folder the conversations are written down in, one file each. The assistants also run in it.";
    };
    whisperUrl = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "http://127.0.0.1:8178";
      description = "A whisper.cpp server that's already running, to use instead of one started for each conversation.";
    };
  };

  config = {
    environment.systemPackages = [ command ];

    # For its tests to get at (tests/voice-assistant.nix).
    system.build.voiceAssistant = {
      inherit python;
      speech = pkgs.writeText "speech.json" (builtins.toJSON speech);
    };
  };
}
