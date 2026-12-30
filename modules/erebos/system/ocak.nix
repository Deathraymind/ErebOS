# Desktop: Ocak on the RX 6700 XT, 12 GB. Runs as ocakd.service.
# Models live in /var/lib/ocak/models; restart ocakd after copying files there.
{
  inputs,
  pkgs,
  ...
}: {
  imports = [
    inputs.ocak.nixosModules.default
    ./gpu-high.nix
  ];

  services.xserver.videoDrivers = ["amdgpu"];
  hardware.enableRedistributableFirmware = true;

  services.ocak = {
    enable = true;
    # Any ocakd option, see docs/CONFIGURATION.md in the Ocak repo.
    settings = {
      host = "127.0.0.1"; # no password: "0.0.0.0" plus a firewall port opens it to the LAN
      port = 8090;
      max-ctx = 65536;
    };
  };

  # One web UI for both machines
  services.open-webui = {
    enable = true;
    port = 8080;
    environment = {
      ENABLE_OLLAMA_API = "False";
      # Ocak here, llama.cpp on node1
      OPENAI_API_BASE_URLS = "http://127.0.0.1:8090/v1;http://192.168.1.100:8081/v1";
      OPENAI_API_KEYS = "none;none";
    };
  };

  environment.systemPackages = [pkgs.vulkan-tools];
}
