{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  cfg = config.ErebOS.homeNiri;
in {
  imports = [
    inputs.niri.homeModules.niri
  ];

  options.ErebOS.homeNiri = {
    enable = lib.mkEnableOption "ErebOS Niri Compositor Configuration";
  };

  config = lib.mkIf cfg.enable {
    # ---- XDG portals --------------------------------------------------------
    # Single definition only. Two full `xdg.portal = {...}` assignments in one
    # config block collide ("attribute 'portal' already defined") and fail eval.
    #
    # Routing: gnome stays the default (better ScreenCast under niri), but
    # FileChooser is pinned to gtk. The gnome FileChooser backend expects a live
    # GNOME session and just hangs under niri, which is why upload dialogs never
    # appear. gtk's FileChooser has no such dependency.
    xdg.portal = {
      enable = true;
      extraPortals = [
        pkgs.xdg-desktop-portal-gtk
        pkgs.xdg-desktop-portal-gnome
      ];
      config = {
        common = {
          default = ["gtk"];
          "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
          "org.freedesktop.impl.portal.ScreenCast" = ["gnome"];
        };
        niri = {
          default = ["gtk"];
          "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
          "org.freedesktop.impl.portal.ScreenCast" = ["gnome"];
        };
      };
    };

    home.packages = with pkgs; [
      xwayland-satellite
      xdg-desktop-portal-gtk
      xdg-desktop-portal-gnome
    ];
    xdg.mimeApps = {
      enable = true;
      defaultApplications."inode/directory" = "org.gnome.Nautilus.desktop";
    };
    home.sessionVariables = {
      XDG_CURRENT_DESKTOP = "niri";
      XDG_SESSION_DESKTOP = "niri";
      NIXOS_OZONE_WL = "1";
      QT_QPA_PLATFORMTHEME = lib.mkForce "gnome";
    };

    # Skip niri's test suite on build.
    nixpkgs.overlays = [
      (final: prev: {
        niri = prev.niri.overrideAttrs (oldAttrs: {
          doCheck = false;
        });
      })
    ];

    programs.niri = {
      enable = true;
      package = pkgs.niri;

      settings = {
        animations = {
          window-open = {
            kind.easing = {
              curve = "linear";
              duration-ms = 500;
            };
            # Nix reads the file contents and inserts them here.
            custom-shader = builtins.readFile ./niri-animations/honeycomb-open.glsl;
          };
          window-close = {
            kind.easing = {
              curve = "linear";
              duration-ms = 400;
            };
            custom-shader = builtins.readFile ./niri-animations/honeycomb-close.glsl;
          };
        };

        prefer-no-csd = true;

        spawn-at-startup = [
          {command = ["xwayland-satellite"];}
          {command = ["kdeconnectd"];}
          {
            command = [
              "${pkgs.dbus}/bin/dbus-update-activation-environment"
              "--systemd"
              "DISPLAY"
              "WAYLAND_DISPLAY"
              "XDG_CURRENT_DESKTOP"
              "XDG_SESSION_DESKTOP"
            ];
          }
          {
            # Import the session env into D-Bus, then bounce the portal stack so
            # the backends and the router all pick it up. The original stopped
            # all three units but only restarted the two backends, never the
            # router (xdg-desktop-portal) that owns org.freedesktop.portal.Desktop
            # and dispatches Firefox's FileChooser call. Restarting the router
            # last re-activates the backends it needs on demand.
            command = [
              "sh"
              "-c"
              ''
                ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd \
                  DISPLAY WAYLAND_DISPLAY \
                  XDG_CURRENT_DESKTOP=niri XDG_SESSION_DESKTOP=niri

                systemctl --user restart \
                  xdg-desktop-portal-gnome \
                  xdg-desktop-portal-gtk \
                  xdg-desktop-portal
              ''
            ];
          }
          {command = ["noctalia"];}
        ];

        input = {
          mouse = {
            accel-profile = "flat";
          };
          keyboard.xkb.layout = "us";
          focus-follows-mouse = {
            enable = true;
            max-scroll-amount = "10%";
          };
          warp-mouse-to-focus.enable = true;
        };

        outputs = {
          "HDMI-A-1" = {
            scale = 1.5;
            mode = {
              width = 3840;
              height = 2160;
              refresh = 59.997;
            };
            transform = {
              rotation = 180;
              flipped = false;
            };
            position = {
              x = 0;
              y = 0;
            }; # top monitor
          };

          "DP-2" = {
            mode = {
              width = 2560;
              height = 1440;
              refresh = 164.998;
            };
            position = {
              x = 0;
              y = 1440;
            }; # below DP-2
          };

          "HDMI-A" = {
            mode = {
              width = 1920;
              height = 1080;
              refresh = 70.0;
            };
            transform = {
              rotation = 90;
              flipped = false;
            };
            position = {
              x = -1080;
              y = 1000;
            };
          };
        };

        layout = {
          preset-column-widths = [
            {proportion = 0.5;}
            {proportion = 1.0;}
          ];
          gaps = 12;
          struts = {
            left = 12;
            right = 12;
            top = 12;
            bottom = 12;
          };
          border = {
            enable = true;
            width = 1;
            active.color = "#${config.lib.stylix.colors.base03}";
            inactive.color = "#${config.lib.stylix.colors.base01}";
          };
          focus-ring = {
            enable = true;
            width = 1;
            active.color = "#${config.lib.stylix.colors.base03}";
            inactive.color = "#${config.lib.stylix.colors.base01}";
          };
        };

        window-rules = [
          {
            matches = []; # Empty matches applies to all windows
            draw-border-with-background = false;
          }
          {
            matches = [];
            default-column-width = {proportion = 0.4;};
          }
          {
            matches = [];
            geometry-corner-radius = {
              top-left = 12.0;
              top-right = 12.0;
              bottom-left = 12.0;
              bottom-right = 12.0;
            };
            clip-to-geometry = true;
          }
        ];

        binds = {
          "Mod+Ctrl+WheelScrollRight" = {
            cooldown-ms = 150;
            action.focus-column-or-monitor-right = [];
          };
          "Mod+Ctrl+WheelScrollLeft" = {
            cooldown-ms = 150;
            action.focus-column-or-monitor-left = [];
          };
          "Mod+Ctrl+WheelScrollDown" = {
            cooldown-ms = 150;
            action.focus-window-or-monitor-down = [];
          };
          "Mod+Ctrl+WheelScrollUp" = {
            cooldown-ms = 150;
            action.focus-window-or-monitor-up = [];
          };
          "Mod+WheelScrollDown" = {
            cooldown-ms = 250;
            action.focus-workspace-down = [];
          };
          "Mod+WheelScrollUp" = {
            cooldown-ms = 250;
            action.focus-workspace-up = [];
          };
          "Mod+WheelScrollRight" = {
            cooldown-ms = 150;
            action.focus-column-right = [];
          };
          "Mod+WheelScrollLeft" = {
            cooldown-ms = 150;
            action.focus-column-left = [];
          };
          # Move columns / windows
          "Mod+Shift+H".action.move-column-left = [];
          "Mod+Shift+L".action.move-column-right = [];
          "Mod+Minus".action.set-column-width = ["-10%"];
          "Mod+Equal".action.set-column-width = ["+10%"];
          # Move window to the workspace above / below
          "Mod+Shift+K".action.move-window-up-or-to-workspace-up = [];
          "Mod+Shift+J".action.move-window-down-or-to-workspace-down = [];

          # Consume / expel windows from a column
          "Mod+BracketLeft".action.consume-or-expel-window-left = [];
          "Mod+BracketRight".action.consume-or-expel-window-right = [];

          "Mod+O".action.toggle-overview = [];
          "Mod+T".action.spawn = ["kitty"];
          "Mod+Q".action.close-window = [];
          "Mod+A".action.spawn = ["noctalia" "msg" "panel-toggle" "launcher"];
          "Mod+P".action.spawn = ["hypersnip"];
          "Mod+W".action.toggle-window-floating = [];
          "Mod+I".action.spawn = ["wl-color-picker"];
          "Alt+Return".action.switch-preset-column-width = [];
          "Mod+Shift+F".action.fullscreen-window = [];
          "Mod+H".action.focus-column-left = [];
          "Mod+L".action.focus-column-right = [];
          "Mod+K".action.focus-window-or-workspace-up = [];
          "Mod+J".action.focus-window-or-workspace-down = [];

          "XF86AudioPlay".action.spawn = ["playerctl" "play-pause"];
          "XF86AudioNext".action.spawn = ["playerctl" "next"];
          "XF86MonBrightnessUp".action.spawn = ["brightnessctl" "set" "5%+"];
          "XF86AudioRaiseVolume".action.spawn = ["wpctl" "set-volume" "-l" "1.0" "@DEFAULT_SINK@" "5%+"];
        };
      };
    };
  };
}
