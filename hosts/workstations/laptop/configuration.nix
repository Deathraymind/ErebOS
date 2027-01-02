{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
  ];
  environment.systemPackages = [
    inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default
    pkgs.pipewire.jack # provides the pw-jack wrapper (replaces deprecated services.pipewire.jack.enable)
  ];
  services.udisks2.enable = true;
  services.gvfs.enable = true;
  # for ollamprograms.adb.enable = true;a

  systemd.services.NetworkManager-wait-online.enable = false;

  boot.loader = {
    systemd-boot.enable = true;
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
  # Use the systemd-boot EFI boot loader.

  networking.hostName = "ErebOS";
  networking.networkmanager.enable = true;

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
    extraGroups = ["dialout" "networkmanager" "wheel" "libvirtd" "vboxusers" "disk" "kvm" "video" "render" "docker" "adbusers" "ydotool" "uinput" "amdgpu"];

    packages = with pkgs; [
    ];
  };
  # Make sure amdgpu is available from early boot and in the live system
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [intel-media-driver];
    package = inputs.nixpkgs.legacyPackages.x86_64-linux.mesa;
    package32 = inputs.nixpkgs.legacyPackages.x86_64-linux.pkgsi686Linux.mesa;
  };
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

  system.stateVersion = "25.05";

  # 1. Enable dconf (Required for the GNOME portal to function)
  programs.dconf.enable = true;
  home-manager.backupFileExtension = "backup";
}
