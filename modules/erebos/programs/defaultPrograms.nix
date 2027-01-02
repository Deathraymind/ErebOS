{
  inputs,
  pkgs,
  ...
}: let
  unstable = import inputs.nixpkgs-unstable {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
in {
  programs.obs-studio = {
    enable = true;
    enableVirtualCamera = true;
  };
  environment.systemPackages = [
    pkgs.obsidian
    pkgs.git
    pkgs.kitty
    pkgs.xrdb
    pkgs.orca-slicer
    pkgs.gnome-disk-utility
    pkgs.nautilus
    pkgs.obs-studio
    pkgs.python3
    pkgs.arduino-ide
    pkgs.ryubing
    pkgs.teleport_18
    pkgs.discord
    pkgs.ansible
    pkgs.kicad
    pkgs.blender
    pkgs.godot
    pkgs.kdePackages.kdenlive
    pkgs.audacity
    unstable.tealdeer
  ];
}
