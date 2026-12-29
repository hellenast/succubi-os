# The scheme's stylesheet, put in Beeper's folder: `beeper-css FROM TO`
# copies the rendered template FROM to TO, ~/.config/BeeperTexts/custom.css.
#
# A copy, not a link: since 4.3.418 Beeper only reads files that really are
# in its own folder, wherever a link to them is, and refuses the rest
# ("fs.readFile can only read app files and files you picked", in
# ~/.config/BeeperTexts/logs/renderer), which left it in its stock colours.
#
# Written next to TO and moved over it, so Beeper never reads half a file
# and a link left there by an earlier version is replaced, not written
# through. Nothing rendered yet (a machine before its first scheme): TO is
# left as it is, and the next scheme change calls this again.
#
# tests/beeper-css.nix runs it.
{ pkgs }:

pkgs.writeShellScript "beeper-css" ''
  set -eu
  PATH=${pkgs.coreutils}/bin
  from=$1 to=$2
  [ -s "$from" ] || exit 0
  mkdir -p "''${to%/*}"
  new=$(mktemp "$to.XXXXXX")
  trap 'rm -f "$new"' EXIT
  cat "$from" > "$new"
  mv -fT "$new" "$to"
''
