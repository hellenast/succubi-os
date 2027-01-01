# The launcher entry `name`.desktop from `package`, under another name and
# icon: `from` and `to` are each a { name, icon }. What follows the name, as
# in "Vesktop (VPN)", stays. Fails to build if the entry isn't what it was,
# rather than leaving the old name.
{ pkgs, package, name, from, to }:

pkgs.runCommand "${name}.desktop" { } ''
  sed -e 's/^Name=${from.name}/Name=${to.name}/' -e 's/^Icon=${from.icon}$/Icon=${to.icon}/' \
    ${package}/share/applications/${name}.desktop > $out
  grep -q '^Name=${to.name}' $out
  grep -qx 'Icon=${to.icon}' $out
''
