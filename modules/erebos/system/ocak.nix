# Desktop: one Ocak server per GPU. Both share /var/lib/ocak/models, so every model
# can run on either card: the port you talk to decides which one.
#
#   RX 9060 XT 16 GB  ocakd.service       port 8090  (opencode: ocak/...)
#   RX 6700 XT 12 GB  ocakd-6700.service  port 8091  (opencode: ocak2/...)
#
# The 6700 XT sits in a slow PCIe slot (3.6 GB/s): models that do not fit completely
# in its VRAM are slow there. Restart both servers after adding models.
{
  config,
  inputs,
  lib,
  pkgs,
  utils,
  ...
}: let
  cfg = config.services.ocak;
  main = config.systemd.services.ocakd;

  # Same options as the first server, except for these
  settings6700 =
    cfg.settings
    // {
      gpu = "6700";
      port = 8091;
    };
  toArg = name: value: "--${name}=${
    if lib.isBool value
    then lib.boolToString value
    else toString value
  }";
in {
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
      gpu = "9060"; # part of the name in `ocak hw`; numbers can change
      host = "127.0.0.1"; # no password: "0.0.0.0" plus a firewall port opens it to the LAN
      port = 8090;
      max-ctx = 65536;
    };
  };

  # Experimental: reads prompts faster on the 9060 XT. Compare with `ocak bench` first.
  # systemd.services.ocakd.environment.OCAK_QMM_COOPMAT = "1";

  systemd.services.ocakd-6700 = {
    description = "Ocak LLM server (RX 6700 XT)";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    environment = {
      HOME = "/var/lib/ocak";
      XDG_CACHE_HOME = "/var/cache/ocak-6700";
    };
    serviceConfig =
      main.serviceConfig
      // {
        ExecStart = utils.escapeSystemdExecArgs (
          [(lib.getExe' cfg.package "ocakd")] ++ lib.mapAttrsToList toArg settings6700
        );
        CacheDirectory = "ocak-6700";
      };
  };

  # One web UI for both machines
  services.open-webui = {
    enable = true;
    port = 8080;
    environment = {
      ENABLE_OLLAMA_API = "False";
      # Ocak on the 9060 XT, Ocak on the 6700 XT, llama.cpp on node1
      OPENAI_API_BASE_URLS = "http://127.0.0.1:8090/v1;http://127.0.0.1:8091/v1;http://192.168.1.100:8081/v1";
      OPENAI_API_KEYS = "none;none;none";
    };
  };

  environment.systemPackages = [pkgs.vulkan-tools];
}
