# Beeper's stylesheet (modules/home/apps/beeper.nix) is a real file in
# Beeper's own folder, not a link out of it: Beeper 4.3.418 stopped reading
# links that lead elsewhere, and showed its stock colours.
#
#   nix build .#checks.x86_64-linux.beeper-css -L
#
# Runs the script that puts it there (modules/home/apps/beeper-css.nix) in a
# stand-in for the home folder, and checks that `home`, a machine's
# home-manager configuration, runs it on both occasions the colours change
# and doesn't link the file itself.
{ pkgs, home }:

let
  inherit (pkgs) lib;
  script = import ../modules/home/apps/beeper-css.nix { inherit pkgs; };
  runs = text: lib.hasInfix "-beeper-css " (builtins.unsafeDiscardStringContext text);
  linked = lib.any (file: lib.hasSuffix "BeeperTexts/custom.css" file.target) (builtins.attrValues home.home.file);
in
assert lib.assertMsg (!linked) "home-manager links Beeper's custom.css, which Beeper refuses to read";
assert lib.assertMsg (lib.any runs home.caelestia.postHooks) "a scheme change doesn't copy Beeper's stylesheet";
assert lib.assertMsg (runs home.home.activation.beeperCss.data) "a deploy doesn't copy Beeper's stylesheet";
pkgs.runCommand "beeper-css-test" { } ''
  fail() { echo "FAIL: $*" >&2; exit 1; }
  from=$PWD/state/beeper.css
  dir=$PWD/config/BeeperTexts
  to=$dir/custom.css
  copy() { ${script} "$from" "$to" || fail "it failed"; }
  # A real file with what was rendered, and nothing else left in the folder.
  copied() {
    [ ! -L "$to" ] || fail "$1: it's a link"
    [ "$(cat "$to")" = "$2" ] || fail "$1: it has: $(cat "$to")"
    [ "$(ls -A "$dir")" = custom.css ] || fail "$1: the folder has: $(ls -A "$dir")"
  }

  # Nothing rendered yet: nothing is made.
  mkdir state
  copy
  [ ! -e config ] || fail "with nothing rendered, it made: $(find config)"

  # Beeper never started, so its folder isn't there.
  echo one > "$from"
  copy
  copied "the first time" one

  # A new scheme.
  echo two > "$from"
  copy
  copied "a new scheme" two

  # The link from before: replaced, and what it led to left alone.
  ln -sf "$from" "$to"
  copy
  copied "over a link" two
  [ "$(cat "$from")" = two ] || fail "the rendered file was changed: $(cat "$from")"

  # Rendered empty: the last colours stay.
  : > "$from"
  copy
  copied "with an empty one rendered" two

  touch $out
''
