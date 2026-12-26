{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    # Claude Code, Anthropic's CLI coding agent. The nixpkgs package disables
    # its self-updater (the store is read-only), so it updates with nixpkgs.
    #
    # It has `claude rc` (remote control) too: it runs a session on this
    # machine, with local files and tools, that can be driven from the Claude
    # phone app or claude.ai/code. Needs a claude.ai subscription login
    # (`claude` → `/login`), not an API key.
    claude-code

    # Antigravity CLI (`agy`), Google's Gemini agent. It
    # replaced Gemini CLI for free and Google AI Pro/Ultra accounts (nixpkgs
    # marks gemini-cli for removal). It has no VSCodium extension: it runs in
    # the editor's terminal. Login with the Google account on first start.
    antigravity-cli
  ];
}
