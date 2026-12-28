{ lib, pkgs, ocrLanguages, ... }:

# Text from the screen, by OCR: Super+Shift+T, and tesseract itself, for
# text out of images and scans. A module of its own because of its size:
# it knows every language, half a GiB of them.
{
  home.packages = [ pkgs.tesseract ];

  # Bound to Super+Shift+T below. tesseract reads the languages in
  # ocrLanguages (variables.nix; `tesseract --list-langs` lists the ones it
  # has). With more than one, the language with accents goes first: the
  # other way round, English wins every word they share letters for and the
  # accents are dropped (ç as g, ã as a), while English text comes out the
  # same either way. Screen
  # text is small for OCR, which is tuned for scans at about 300 dpi, so
  # the region is enlarged to three times its size first: that's the
  # difference between most words coming out right and most coming out
  # garbled. The region isn't kept anywhere.
  home.file.".local/bin/screenshot-ocr.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      # Escape while selecting exits non-zero, which ends the script here.
      img=$(mktemp --suffix=.png)
      trap 'rm -f "$img"' EXIT
      grimblast --freeze save area "$img" >/dev/null

      text=$(${pkgs.imagemagick}/bin/magick "$img" -resize 300% png:- \
        | ${pkgs.tesseract}/bin/tesseract stdin stdout -l ${lib.escapeShellArg ocrLanguages} 2>/dev/null \
        | sed -e 's/[[:space:]]*$//')

      if [ -z "''${text//[[:space:]]/}" ]; then
        notify-send -a OCR "No text found" "Nothing in that region could be read as text."
        exit 0
      fi
      printf '%s' "$text" | wl-copy
      # The first 200 characters, not bytes: a cut inside an accented
      # letter isn't valid text, and the notification is refused. The
      # text is copied by now either way.
      notify-send -a OCR "Text copied" "''${text:0:200}" || true
    '';
  };

  # Appended to home/hyprland.nix's hypr-user.lua (`text` merges as lines).
  xdg.configFile."caelestia/hypr-user.lua".text = lib.mkAfter ''

    -- Text from the screen: freeze it, select a region, and the text in it
    -- (read by OCR, so from images, videos and anything else that can't be
    -- selected) goes to the clipboard. Super+Shift+T, free in the dots.
    hl.bind("SUPER + SHIFT + T", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/screenshot-ocr.sh"))
  '';
}
