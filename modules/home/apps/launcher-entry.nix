# The launcher entry `name`.desktop from `package`, under another name and
# icon: `from` and `to` are each a { name, icon }, or a { name } alone to
# keep the icon. What follows the name, as in "Vesktop (VPN)", stays. The
# name's translations go, or a machine in another language would show the
# old one. Fails to build if the entry isn't what it was, rather than
# leaving the old name.
{ pkgs, package, name, from, to }:

pkgs.runCommand "${name}.desktop" { } ''
  entry=${package}/share/applications/${name}.desktop
  grep -q '^Name=${from.name}' $entry
  sed -e '/^\[Desktop Entry\]/,/^\[Desktop Action/{/^Name\[/d}' \
    -e 's/^Name=${from.name}/Name=${to.name}/' $entry > $out
  ${pkgs.lib.optionalString (to ? icon) ''
    grep -qx 'Icon=${from.icon}' $entry
    sed -i 's/^Icon=${from.icon}$/Icon=${to.icon}/' $out
  ''}
''
