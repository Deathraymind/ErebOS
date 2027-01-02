# Ocak, an LLM server. Each host sets its GPU and port in services.ocak.settings.
# Models go in /var/lib/ocak/models.
{inputs, ...}: {
  imports = [
    inputs.ocak.nixosModules.default
    ./gpu-high.nix
  ];

  services.ocak = {
    enable = true;
    settings = {
      host = "127.0.0.1"; # no password, so only this PC can use it
      max-ctx = 65536;
      sleep-idle-seconds = 1800; # free the GPU after 30 idle minutes
    };
  };
}
