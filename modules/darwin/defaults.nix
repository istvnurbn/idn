{inputs, ...}: {
  flake-file.inputs.nix-plist-manager = {
    url = "github:sushydev/nix-plist-manager";
    inputs.nixpkgs.follows = "nixpkgs-unstable";
  };

  den.aspects.darwin-defaults = {
    darwin = {
      imports = [inputs.nix-plist-manager.darwinModules.default];

      programs.nix-plist-manager = {
        enable = true;
        options.applications.systemSettings = {
          battery = {
            options = {
              preventAutomaticSleepingOnPowerAdapterWhenTheDisplayIsOff = false;
              slightlyDimTheDisplayOnBattery = true;
              wakeForNetworkAccess = "Only on Power Adapter";
            };
          };
          general = {
            dateAndTime = {
              # source below only applies while this is true.
              setTimeAndDateAutomatically = true;

              # Explicit timeZone below is only in effect while this is false
              setTimeZoneAutomaticallyUsingYourCurrentLocation = false;
              source = "time.apple.com";
              timeZone = "Europe/Budapest";
            };
            sharing = {
              contentCaching = false;
              fileSharing = false;
              fileSharingOptions = {
                sharedFolders = {
                  "/Users/steve/Public" = "István Urbán’s Public Folder";
                };
              };
              printerSharing = false;
              remoteApplicationScripting = false;
              remoteApplicationScriptingOptions = {
                allowAccessFor = "Only these users";
              };
              remoteManagement = false;
              screenSharing = false;
              screenSharingOptions = {
                allowAccessFor = "Only these users";
              };
            };
            softwareUpdate = {
              automaticallyDownloadNewUpdatesWhenAvailable = true;
              automaticallyInstallApplicationUpdatesFromTheAppStore = true;
              automaticallyInstallMacOSUpdates = false;
              automaticallyInstallSystemDataFilesAndSecurityUpdates = true;
            };
          };
          lockScreen = {
            turnDisplayOffOnBatteryWhenInactive = "For 2 minutes";
            turnDisplayOffOnPowerAdapterWhenInactive = "For 10 minutes";
          };
          # The firewall lives in the networking aspect (networking.applicationFirewall).
          privacyAndSecurity = {
            analyticsAndImprovements = {
              shareMacAnalytics = false;
              shareWithAppDevelopers = false;
            };
          };
        };
      };

      system.defaults = {
        ActivityMonitor = {
          # Change the icon in the Dock to CPU Usage
          IconType = 5;

          # Sort the main activity page based on descending CPU usage
          SortColumn = "CPUUsage";
          SortDirection = 0;
        };

        dock = {
          enable-spring-load-actions-on-all-items = true;

          appswitcher-all-displays = true;

          mineffect = "genie";

          show-process-indicators = true;

          # Make icons of hidden applications tranclucent
          showhidden = true;
        };

        finder = {
          # List view as the default Finder view
          FXPreferredViewStyle = "Nlsv";

          NewWindowTarget = "Home";

          QuitMenuItem = true;

          _FXEnableColumnAutoSizing = true;
        };

        NSGlobalDomain = {
          AppleICUForce24HourTime = true;

          AppleIconAppearanceTheme = "RegularAutomatic";

          AppleInterfaceStyleSwitchesAutomatically = true;

          AppleMeasurementUnits = "Centimeters";
          AppleMetricUnits = 1;
          AppleTemperatureUnit = "Celsius";

          NSAutomaticWindowAnimationsEnabled = false;

          NSDocumentSaveNewDocumentsToCloud = false;

          NSNavPanelExpandedStateForSaveMode = true;

          # Move a window by Ctrl+Cmd-dragging anywhere on it
          NSWindowShouldDragOnGesture = true;

          # Use the expanded print panel by default (only Preview and ColorSync
          # Utility still read this)
          PMPrintingExpandedStateForPrint = true;
        };

        screencapture = {
          disable-shadow = true;

          location = "~/Pictures/Screenshots";
        };

        loginwindow = {
          DisableConsoleAccess = true;

          GuestEnabled = false;
        };

        # macOS no longer reads the screen saver password keys (askForPassword,
        # askForPasswordDelay). Set the lock delay once with
        # `sysadminctl -screenLock immediate -password -`.

        # Runs `defaults write` as root, so a bare domain lands in
        # /var/root/Library/Preferences: system-wide domains need their full path.
        # Per-user prefs go through home-manager (provides.to-users below, or the
        # user's own aspect).
        CustomSystemPreferences = {
          # Security: check for software updates daily
          "/Library/Preferences/com.apple.SoftwareUpdate" = {
            AutomaticCheckEnabled = true;
            ScheduleFrequency = 1;
          };

          "/Library/Preferences/com.apple.TimeMachine" = {
            DoNotOfferNewDisksForBackup = true;
          };
        };
      };
    };

    # Every user on a Mac gets the module and these privacy/hygiene prefs;
    # personal preferences live in each user's aspect (<user>._.darwin-settings).
    provides.to-users.homeManager = {
      imports = [inputs.nix-plist-manager.homeManagerModules.default];

      programs.nix-plist-manager = {
        enable = true;
        options.applications.systemSettings.privacyAndSecurity = {
          appleAdvertising = {
            personalizedAds = false;
          };
        };
      };

      targets.darwin.defaults = {
        "com.apple.desktopservices" = {
          DSDontWriteNetworkStores = true;
        };

        "com.apple.AdLib" = {
          "allowIdentifierForAdvertising" = false;
          "forceLimitAdTracking" = true;
        };

        "com.microsoft.office" = {"DiagnosticDataTypePreference" = "ZeroDiagnosticData";};
      };
    };
  };
}
