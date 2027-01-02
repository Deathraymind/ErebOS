{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./llm-config.nix
  ];
  environment.systemPackages = [
    pkgs.sbctl
    pkgs.nfs-utils
    pkgs.glib #required for niri kde connect kdeconnect plugin
    pkgs.vial
    pkgs.pipewire.jack # provides the pw-jack wrapper (replaces deprecated services.pipewire.jack.enable)
  ];
  services.udev.extraRules = ''
    KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="4653", ATTRS{idProduct}=="0004", MODE="0660", GROUP="users", TAG+="uaccess"
  '';
  hardware.keyboard.qmk.enable = true;
  services.udisks2.enable = true;
  services.gvfs.enable = true;
  services.samba-wsdd.enable = true;

  boot.supportedFilesystems = ["nfs"];

  systemd.services.NetworkManager-wait-online.enable = false;
  programs.kdeconnect.enable = true;
  # for just cause 4
  networking.extraHosts = ''
    127.0.0.1 square-enix.com
    127.0.0.1 www.square-enix.com
  '';
  virtualisation.docker.enable = true;
  boot.loader.systemd-boot.enable = true;
  boot.loader = {
    efi = {
      canTouchEfiVariables = true;
      # Optional: specify EFI mount point if non-standard
      efiSysMountPoint = "/boot";
    };
  };
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  nix.settings.experimental-features = ["nix-command" "flakes"];

  networking.hostName = "ErebOS";
  networking.networkmanager.enable = true;
  networking.networkmanager.plugins = [pkgs.networkmanager-openvpn];

  time.timeZone = "Asia/Tokyo";

  # Select internationalisation properties
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };
  programs.zsh.enable = true;
  users.mutableUsers = false;
  users.users.deathraymind = {
    shell = pkgs.zsh;
    hashedPassword = "$y$j9T$Yu6LVySFa46PsKBHC7lkI.$fCdSJMULL1L2uOMhiY1WlR5QzW84qP42ktl2CxvSkgC";
    isNormalUser = true;
    extraGroups = ["docker" "dialout" "networkmanager" "wheel" "libvirtd" "vboxusers" "disk" "kvm" "video" "render" "adbusers" "ydotool" "uinput" "amdgpu"];

    packages = with pkgs; [
    ];
  };
  # Make sure amdgpu is available from early boot and in the live system
  boot.initrd.kernelModules = ["amdgpu"];
  boot.kernelModules = ["amdgpu"];

  # You need access to /dev/kfd and /dev/dri/*

  ## Home Manager Import ##
  ErebOS.steam.enable = true;
  ErebOS.stylix = {
    enable = true;
    theme = "catppuccin-mocha-dark";
  };

  services.openssh.enable = true;
  ErebOS.cachy.enable = true;
  ErebOS.autologin.enable = true;

  hardware.bluetooth.enable = true;
  services.upower.enable = true; # Needed for battery status

  system.stateVersion = "26.11";
  services.twingate.enable = true;
  # 1. Enable dconf (Required for the GNOME portal to function)
  programs.gamemode.enable = true;
  programs.dconf.enable = true;
  fileSystems."/mnt/data" = {
    device = "192.168.1.100:/srv/share";
    fsType = "nfs";
    options = ["x-systemd.automount" "noauto" "x-systemd.idle-timeout=600"];
  };
  home-manager.backupFileExtension = "backup";
}
