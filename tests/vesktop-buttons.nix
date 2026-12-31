# Vesktop's window buttons are icons on a circle, as on the title bar of any
# other window with overlapping windows, not the coloured dots the Midnight
# theme makes of them. And the statuses have Discord's own colours, not the
# scheme's.
#
#   nix build .#checks.x86_64-linux.vesktop-buttons -L
#
# Shows a stand-in for Discord's title bar in a real browser, with the rules
# Midnight has for the dots (it's fetched from its site when Vesktop starts,
# so there's no copy to test with) and the system's theme after them
# (modules/home/apps/vesktop-theme.nix), and looks at what each button
# became. The first time without the system's theme: there have to be dots
# then, or the stand-in shows nothing. The same for the statuses, with the
# scheme's colours first. And that `home`, a machine's
# home-manager configuration, puts that theme there.
{ pkgs, home }:

let
  inherit (pkgs) lib;
  theme = import ../modules/home/apps/vesktop-theme.nix { inherit pkgs; };
  plain = builtins.unsafeDiscardStringContext;

  midnight = pkgs.writeText "midnight.css" ''
    @property --custom-window-controls { syntax: 'off | on'; inherits: false; initial-value: on; }
    :root {
      --online: #010101; --idle: #020202; --dnd: #030303; --streaming: #040404; --offline: #050505;
      --icon-status-online: var(--online);
    }
    body {
      container-name: body;
      --custom-window-controls: on;
      --window-control-size: 14px;
      --bg-1: #101112; --text-0: #202122; --text-3: #303132; --red-1: #404142; --red-3: #505152;
    }
    @container body style(--custom-window-controls: on) {
      .winButton_3zSH5d > svg { display: none; }
      .winButton_3zSH5d { background: none !important; width: calc(var(--window-control-size) * 2); height: 32px; }
      .winButton_3zSH5d::after {
        display: block; content: ""; border-radius: 50%; background-color: red;
        width: var(--window-control-size); height: var(--window-control-size);
      }
    }
  '';
  button = kind: ''<div class="winButton_3zSH5d ${kind}_3zSH5d"><svg width="12" height="12"></svg></div>'';
  status = name: ''<i class="status" style="color: var(--${name})"></i>'';
  # What comes after the styles, which are put before it below.
  body = pkgs.writeText "body.html" ''
    <body><div style="display: flex">${button "winButtonMinMax"}${button "winButtonMinMax"}${button "winButtonClose"}</div>
    ${lib.concatMapStrings status [ "online" "idle" "dnd" "streaming" "offline" "icon-status-online" ]}
    <script>
      for (const e of document.querySelectorAll("[class*=winButton_]")) {
        const is = getComputedStyle(e), icon = getComputedStyle(e.firstElementChild), box = e.getBoundingClientRect();
        const dot = getComputedStyle(e, "::after").content != "none";
        document.body.append(["RESULT", dot ? "dot" : "no-dot", icon.display == "none" ? "no-icon" : "icon", box.width + "x" + box.height,
          is.borderRadius, is.backgroundColor.replaceAll(" ", ""), is.color.replaceAll(" ", "")].join(" ") + "\n");
      }
      document.body.append("STATUS " + [...document.querySelectorAll(".status")].map(e => getComputedStyle(e).color.replaceAll(" ", "")).join(" ") + "\n");
    </script>
  '';
in
assert lib.assertMsg (lib.hasInfix (plain "${theme}") (plain home.home.activation.enableVesktopTheme.data))
  "a deploy doesn't write the system's Vesktop theme";
pkgs.runCommand "vesktop-buttons-test" { } ''
  export HOME=$PWD
  chrome=$(find -L ${pkgs.playwright-driver.browsers-chromium} -type f -name chrome | head -1)
  # The buttons with these stylesheets, in this order.
  shown() {
    { echo '<!doctype html><style>'; cat "''${@:2}"; echo '</style>'; cat ${body}; } > "$1.html"
    timeout 60 "$chrome" --headless --no-sandbox --disable-gpu --user-data-dir="$PWD/$1" --dump-dom "file://$PWD/$1.html" 2> "$1.log" \
      | grep -o '^\(<[^R]*>\)\?RESULT.*' | sed 's/^.*RESULT //' || { cat "$1.log" >&2; exit 1; }
  }
  same() {
    [ "$2" = "$3" ] || { printf 'FAIL: %s\n--- expected\n%s\n--- got\n%s\n' "$1" "$3" "$2" >&2; exit 1; }
  }

  dots=$(shown midnight ${midnight})
  [ "$(grep -c '^dot no-icon ' <<< "$dots")" = 3 ] || { echo "FAIL: no dots to begin with: $dots" >&2; exit 1; }

  same "the buttons aren't as on the other windows" "$(shown ours ${midnight} ${theme})" "\
  no-dot icon 20x20 50% rgb(16,17,18) rgb(48,49,50)
  no-dot icon 20x20 50% rgb(16,17,18) rgb(48,49,50)
  no-dot icon 20x20 50% rgb(64,65,66) rgb(32,33,34)"

  # The statuses' colours on the page `shown` made for $1.
  statuses() {
    "$chrome" --headless --no-sandbox --disable-gpu --user-data-dir="$PWD/$1" --dump-dom "file://$PWD/$1.html" 2> "$1.log" \
      | grep -o 'STATUS rgb.*' | sed 's/^STATUS //' || { cat "$1.log" >&2; exit 1; }
  }
  same "the statuses don't start in the scheme's colours" "$(statuses midnight)" \
    "rgb(1,1,1) rgb(2,2,2) rgb(3,3,3) rgb(4,4,4) rgb(5,5,5) rgb(1,1,1)"
  same "the statuses aren't in Discord's colours" "$(statuses ours)" \
    "rgb(64,162,88) rgb(204,149,76) rgb(216,58,65) rgb(145,71,255) rgb(130,131,139) rgb(64,162,88)"
  touch $out
''
