# GUI helpers for system services: bluetooth, pipewire, NetworkManager.
# Replaces the old per-app files whose hyprland window rules went dead
# when the workstations moved to niri. Noctalia's bar covers the tray
# widgets; these are the standalone GUIs for when you need them.
{pkgs, ...}: {
  home.packages = with pkgs; [
    blueman # bluetooth tray applet + manager
    pavucontrol # pipewire/pulseaudio GUI mixer
    networkmanagerapplet # nm-applet tray icon + nm-connection-editor
  ];
}