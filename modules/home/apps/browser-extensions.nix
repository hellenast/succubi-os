{ lib, osConfig ? { }, ... }:

# The extensions the browsers start with and uBlock Origin's filter lists,
# said once for both: Zen (zen.nix) takes each one's Firefox add-on, Helium
# (helium.nix) its Chrome Web Store one. Not a module of its own in
# home/default.nix: the two browsers import it, so it's there with either.
#
# A config repo's module adds to both lists (docs/theming.md has an
# example):
#
#   succubios.browser.extensions.bitwarden.firefox = {
#     id = "{446900e4-71c2-419f-a6a7-df9c091e268b}";
#     slug = "bitwarden-password-manager";
#   };
#   succubios.browser.ublockLists = [ "spa-1" ];
let
  # Sober's Flatpak (gaming/roblox.nix) among the machine's: Roblox is
  # played on it, so its site gets its extension.
  soberInstalled = lib.any (package: (package.appId or package) == "org.vinegarhq.Sober")
    (((osConfig.services or { }).flatpak or { }).packages or [ ]);
in
{
  options.succubios.browser = {
    extensions = lib.mkOption {
      description = ''
        Extensions the browsers install by themselves, by any name. Each
        browser takes the ones that have an entry for it.
      '';
      default = { };
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          firefox = lib.mkOption {
            description = ''
              For Zen: the add-on's ID (about:support lists them, under
              Add-ons) and the last part of its addons.mozilla.org address.
            '';
            default = null;
            type = lib.types.nullOr (lib.types.submodule {
              options.id = lib.mkOption { type = lib.types.str; };
              options.slug = lib.mkOption { type = lib.types.str; };
            });
          };
          chromium = lib.mkOption {
            description = ''
              For Helium: the extension's ID, the last part of its Chrome
              Web Store address.
            '';
            default = null;
            type = lib.types.nullOr lib.types.str;
          };
        };
      });
    };

    ublockLists = lib.mkOption {
      description = ''
        The filter lists switched on in uBlock Origin, by the names its
        own list of lists gives them (assets.json in its repository; a
        list from elsewhere goes by its address).
      '';
      default = [ ];
      type = lib.types.listOf lib.types.str;
    };
  };

  config.succubios.browser = {
    extensions = {
      # Ad and tracker blocker. Helium has it built in.
      ublock-origin.firefox = { id = "uBlock0@raymondhill.net"; slug = "ublock-origin"; };
      # Userscripts.
      violentmonkey = {
        firefox = { id = "{aecec67f-0d10-4fa7-b7c7-609a2db280cf}"; slug = "violentmonkey"; };
        chromium = "jinjaccalgkegednnccohejagnlnfdag";
      };
      # Saves videos from pages.
      video-downloadhelper = {
        firefox = { id = "{b9db16a4-6edc-47ec-a1f4-b86292ed211d}"; slug = "video-downloadhelper"; };
        chromium = "lmjnegcaeklhafolokijcfjliaokphfk";
      };

      # YouTube
      enhancer-for-youtube = {
        firefox = { id = "enhancerforyoutube@maximerf.addons.mozilla.org"; slug = "enhancer-for-youtube"; };
        chromium = "ponfpcnoihfmfllpaingbgckeeldkhle";
      };
      # Improve YouTube!
      improve-youtube = {
        firefox = { id = "{3c6bf0cc-3ae2-42fb-9993-0d33104fdcaf}"; slug = "youtube-addon"; };
        chromium = "bnomihfieiccainjcjblhegjgglakjdd";
      };
      return-youtube-dislike = {
        firefox = { id = "{762f9885-5a13-4abd-9c77-433dcd38b8fd}"; slug = "return-youtube-dislikes"; };
        chromium = "gebbhagfogifgggkldgodflihgfeippi";
      };

      # Games' sites: prices, history and more on the Steam store.
      augmented-steam = {
        firefox = { id = "{1be309c5-3e4f-4b99-927d-bb500eb4fa88}"; slug = "augmented-steam"; };
        chromium = "dnhpnfgdlenaccegplpojghhmaamnnfp";
      };
    } // lib.optionalAttrs soberInstalled {
      # The same for roblox.com, on a machine with Roblox.
      btroblox = {
        firefox = { id = "btroblox@nrmu.eu"; slug = "rebtroblox"; };
        chromium = "hbkpclpemjeibhioopcebchdmohaieln";
      };
    };

    # uBlock's own defaults, and with them the lists against cookie
    # notices, social widgets and other annoyances, which it leaves off.
    # No regional list: uBlock picks one by the browser's language only
    # when nothing is set, and a list set here is.
    ublockLists = [
      "user-filters"

      # Ads, privacy, malware: uBlock's and the built-in ones
      "ublock-filters"
      "ublock-badware"
      "ublock-privacy"
      "ublock-quick-fixes"
      "ublock-unbreak"
      "easylist"
      "adguard-generic"
      "adguard-mobile"
      "easyprivacy"
      "adguard-spyware-url"
      "block-lan"
      "urlhaus-1"
      "curben-phishing"
      "plowe-0"
      "dpollock-0"

      # Cookie notices
      "fanboy-cookiemonster"
      "ublock-cookies-easylist"
      "adguard-cookies"
      "ublock-cookies-adguard"

      # Social widgets
      "fanboy-social"
      "adguard-social"
      "fanboy-thirdparty_social"

      # Annoyances
      "fanboy-ai-suggestions"
      "easylist-chat"
      "easylist-newsletters"
      "easylist-notifications"
      "easylist-annoyances"
      "adguard-mobile-app-banners"
      "adguard-other-annoyances"
      "adguard-popup-overlays"
      "adguard-widgets"
      "ublock-annoyances"
    ];
  };
}
