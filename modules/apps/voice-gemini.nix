{
  # Talking to Gemini, in the dashboard's AI tab (docs/voice-assistant.md). It's the
  # Antigravity CLI, with the login `agy` has in a terminal, so apps/ai.nix
  # has to be there, and it counts towards the same usage limits.
  imports = [ ./voice-assistant ];

  succubios.voiceAssistant.assistants.gemini = {
    title = "Gemini";
    # `agy models` lists them; the last word is how long it thinks.
    model = "gemini-4-neon-medium";
    alternatives = {
      neon = "gemini-4-neon-medium";
      carbon = "gemini-4-carbon-medium";
    };
  };
}
