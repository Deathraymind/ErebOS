# homeStylix.nix
{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: {
  programs.steam.remotePlay.openFirewall = true;

  # Enable libvirtd daemon
  virtualisation.libvirtd.enable = true;
  #  services.expressvpn.enable = true;
  # Install virt-manager
  programs.virt-manager.enable = true;
  programs.appimage = {
    enable = true;
    binfmt = true;
  };
  xdg.portal = {
    enable = true;
    # Niri officially supports xdg-desktop-portal-gnome for screencasting
    extraPortals = [
      pkgs.xdg-desktop-portal-gnome
      pkgs.xdg-desktop-portal-gtk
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
  services.flatpak.enable = true;
  nixpkgs.config.allowUnfree = true;

  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10"
  ];
  programs.tmux.enable = true;
  ### 2. The Logic
  environment.systemPackages = [
    # pkgs.expressvpn
    pkgs.ferium
    pkgs.android-tools
    pkgs.virt-manager
    pkgs.qemu
    pkgs.libvirt
    pkgs.ffmpeg-full
    pkgs.yazi
    pkgs.devbox
    pkgs.nodejs
    pkgs.vesktop
    pkgs.vscode
    pkgs.mpvpaper
    pkgs.logseq
    pkgs.kdePackages.filelight
  ];
  nixpkgs.config.allowUnfreePredicate = pkg:
    builtins.elem (lib.getName pkg) [
    ];
}
