{
  inputs,
  lib,
  ...
}: {
  flake-file.inputs = {
    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      # The overlay hands over the flake's own build, made with this nixpkgs:
      # unstable, like vermilion, the only NixOS host that has helium
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.utils.follows = "flake-utils";
    };
  };

  den.aspects.helium = let
    # Chromium enterprise policies, the same on nixos and darwin
    policies = {
      # Delete everything when the last window of a profile closes. Helium's
      # own "delete on exit" settings tab (imputnet/helium#3006) feeds the
      # same list; the policy pins every type and greys the tab out.
      ClearBrowsingDataOnExitList = [
        "browsing_history"
        "download_history"
        "cookies_and_other_site_data"
        "cached_images_and_files"
        "password_signin"
        "autofill"
        "site_settings"
        "hosted_app_data"
      ];
      # Chromium ignores ClearBrowsingDataOnExitList unless sync is off
      SyncDisabled = true;

      # Never offer to save passwords, addresses or cards, nor to translate
      PasswordManagerEnabled = false;
      AutofillAddressEnabled = false;
      AutofillCreditCardEnabled = false;
      TranslateEnabled = false;

      # The search engines of steve's Firefox profile (steve/firefox-settings.nix).
      # Chromium only searches with GET, so DuckDuckGo Lite and SearXNG take
      # the query in the URL where Firefox POSTs it.
      DefaultSearchProviderEnabled = true;
      DefaultSearchProviderName = "Brave Search";
      DefaultSearchProviderSearchURL = "https://search.brave.com/search?q={searchTerms}";
      DefaultSearchProviderSuggestURL = "https://search.brave.com/api/suggest?q={searchTerms}";
      # Each runs as its shortcut or @shortcut then Space in the address bar;
      # the Nix ones keep Firefox's @np, @no, @nw
      SiteSearchSettings = [
        {
          name = "DuckDuckGo Lite";
          shortcut = "ddg";
          url = "https://lite.duckduckgo.com/lite/?q={searchTerms}";
        }
        {
          name = "StartPage";
          shortcut = "sp";
          url = "https://www.startpage.com/sp/search?query={searchTerms}";
        }
        {
          name = "SearXNG";
          shortcut = "searx";
          url = "https://searx.be/search?q={searchTerms}&categories=general&language=en-US";
        }
        {
          name = "MetaGer";
          shortcut = "mg";
          url = "https://metager.org/meta/meta.ger3?eingabe={searchTerms}";
        }
        {
          name = "Nix Packages";
          shortcut = "np";
          url = "https://search.nixos.org/packages?channel=unstable&query={searchTerms}";
        }
        {
          name = "Nix Options";
          shortcut = "no";
          url = "https://search.nixos.org/options?channel=unstable&query={searchTerms}";
        }
        {
          name = "NixOS Wiki";
          shortcut = "nw";
          url = "https://wiki.nixos.org/w/index.php?search={searchTerms}";
        }
      ];
    };
  in {
    nixos = {pkgs, ...}: {
      nixpkgs.overlays = [inputs.helium.overlays.default];

      environment.systemPackages = with pkgs; [
        helium
      ];

      # Helium on Linux keeps Chromium's policy folder
      environment.etc."chromium/policies/managed/helium.json".text = builtins.toJSON policies;

      environment.sessionVariables = {
        NIXOS_OZONE_WL = 1;
        ELECTRON_OZONE_PLATFORM_HINT = "auto";
      };
    };

    darwin = {
      homebrew.casks = [
        "helium-browser"
      ];

      # On macOS Chromium takes a policy as mandatory only when it's forced:
      # from /Library/Managed Preferences, not ~/Library/Preferences, where
      # it would be "recommended" and ClearBrowsingDataOnExitList refuses that.
      # Without MDM nothing else writes this folder, so each switch rewrites it.
      system.activationScripts.postActivation.text = let
        plist = builtins.toFile "net.imput.helium.plist" (lib.generators.toPlist {escape = true;} policies);
      in ''
        install -D -m 644 -o root -g wheel ${plist} "/Library/Managed Preferences/net.imput.helium.plist"
      '';
    };

    persistHome = {
      directories = [
        ".config/net.imput.helium"
      ];
    };
  };
}
