{ pkgs }:

# Vesktop's second theme, over caelestia's (home/apps/vesktop.nix). Its own
# file because caelestia rewrites its theme on every scheme change.
#
# The logo: the succubus symbol (system/branding/succubus.svg) as the DMs
# button's icon, in place of the caelestia logo the Midnight theme fetches
# from GitHub. Midnight draws that icon as a mask in the theme's colours,
# so the logo's one colour doesn't matter; it's embedded, so it shows
# offline too.
#
# Bigger than Midnight draws its own icon: the logo is wide and short
# (wings, 60 by 48 of its 64-pixel canvas), so its canvas is cropped
# to the symbol (viewBox 2 10 60 52), and the icon gets 90% of the
# button instead of Midnight's 65%.
#
# The window's buttons: Vesktop draws its own title bar, and Midnight turns
# the buttons on it into three coloured dots. Here they're Discord's icons
# again, on a circle, the size and colours of the title bars every other
# window has with overlapping windows (home/windows/windows.lua). Each
# takes up as much room as Midnight's dot did (28 pixels), which it counts
# on for what's next to them.
#
# The statuses (online, idle, do not disturb, streaming, offline) keep
# Discord's own colours, which Midnight takes from the scheme: online could
# be blue, and idle green. They're what Midnight gives as Discord's
# defaults. On :root too, where caelestia's theme sets them and Midnight
# derives others from them.
#
# The rules name Discord's elements loosely ([class*=childWrapper]), so an
# update that renames the hashed half of a class doesn't lose them.
pkgs.runCommand "succubios-logo.theme.css" { } ''
  logo=$(${pkgs.gnused}/bin/sed 's|viewBox="0 0 64 64"|viewBox="2 10 60 52"|' ${../../system/branding/succubus.svg} \
    | ${pkgs.coreutils}/bin/base64 -w0)
  cat > $out <<EOF
  /**
   * @name SuccubiOS
   * @description The system's logo and window buttons, and Discord's status colours, over Midnight (Caelestia).
   * @author SuccubiOS
   * @version 1.2.0
  */
  body {
    --dms-icon-svg-url: url("data:image/svg+xml;base64,$logo");
    --dms-icon-svg-size: 100%;
    --custom-window-controls: off;
  }
  :root, body {
    --online: #40a258;
    --idle: #cc954c;
    --dnd: #d83a41;
    --streaming: #9147ff;
    --offline: #82838b;
  }
  [data-list-item-id="guildsnav___home"] > [class*="childWrapper"]::before {
    width: 90% !important;
    height: 90% !important;
  }
  [class*="winButton_"] {
    display: flex !important;
    align-items: center;
    justify-content: center;
    box-sizing: border-box;
    width: 20px !important;
    height: 20px !important;
    margin: 0 4px !important;
    padding: 0 !important;
    border-radius: 50% !important;
    background: var(--bg-1) !important;
    color: var(--text-3) !important;
  }
  [class*="winButton_"] > svg {
    width: 10px;
    height: 10px;
  }
  [class*="winButton_"]:hover {
    background: color-mix(in srgb, var(--bg-1), var(--text-3) 20%) !important;
  }
  [class*="winButtonClose_"] {
    background: var(--red-1) !important;
    color: var(--text-0) !important;
  }
  [class*="winButtonClose_"]:hover {
    background: var(--red-3) !important;
  }
  EOF
''
