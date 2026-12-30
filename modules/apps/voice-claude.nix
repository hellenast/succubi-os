{
  # Talking to Claude, in the dashboard's AI tab (docs/voice-assistant.md). It's Claude Code,
  # with the login `claude` has in a terminal, so apps/ai.nix has to be
  # there, and it counts towards the same usage limits.
  imports = [ ./voice-assistant ];

  succubios.voiceAssistant.assistants.claude = {
    title = "Claude";
    # Not the default of `claude` itself: changing that one in a terminal
    # shouldn't change who answers here.
    model = "claude-opus-5-6";
    alternatives = {
      opus = "claude-opus-5-6";
      sonnet = "claude-sonnet-5-6";
      haiku = "claude-haiku-5-5";
    };
  };
}
