{...}: {
  imports = [
    ../../../modules/ishikori/incus-host.nix
    ../../../modules/common/inference-engines/llama.nix
    ./hardware.nix
    ./llama-config.nix
  ];
  networking.hostName = "node1";
  networking.hostId = "4c27bb3b"; # must be unique per node (ZFS)

  boot.loader.grub = {
    enable = true;
    device = "/dev/disk/by-id/ata-Samsung_SSD_840_Series_S19HNSAD511826K";
  };

  ############################################################
  ## node1-only: NFS export of tank/data
  ############################################################

  boot.kernelParams = [
    "intel_iommu=on"
    "iommu=pt"
    "vfio-pci.ids=10de:1f82,10de:10fa"
  ];
  hardware.graphics.enable = true;
  hardware.enableRedistributableFirmware = true;
  # bind in initrd so nouveau never touches it
  boot.initrd.kernelModules = ["vfio_pci" "vfio" "vfio_iommu_type1"];

  boot.blacklistedKernelModules = ["nouveau"];

  # the 3TB raidz2 share — nothing to do with VM storage
  #fileSystems."/srv/share" = {
  #device = "tank/data";
  #fsType = "zfs";
  #options = ["nofail"];
  #};

  services.zfs.autoScrub.enable = true;
  services.nfs.server = {
    enable = true;
    exports = ''
      /srv/share 192.168.1.0/24(rw,sync,no_subtree_check,no_root_squash) 10.0.0.2(rw,sync,no_subtree_check,no_root_squash)
    '';
  };
}
