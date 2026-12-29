# Desktop: RX 6700 XT, 12 GB
{inputs, ...}: {
  imports = [./common.nix];

  nixpkgs.config.allowUnfree = true;
  services.xserver.videoDrivers = ["amdgpu"];

  services.llama-cpp.modelsPreset = {
    "*".ctx-size = 65536;

    "gemma4-12b" = {
      hf-repo = "unsloth/gemma-4-12B-it-qat-GGUF:UD-Q4_K_XL";
      reasoning = "off";
      spec-type = "draft-mtp";
      spec-draft-n-max = 2;
    };

    "ornith-9b" = {
      hf-repo = "ornith-ai/Ornith-1.5-9B-GGUF:Q6_K";
      parallel = 2;
      kv-unified = true;
      reasoning-budget = 2048;
      temp = "0.6";
      top-p = "0.95";
      top-k = 20;
    };
  };

  # One web UI for both machines
  services.open-webui = {
    enable = true;
    port = 8080;
    environment = {
      ENABLE_OLLAMA_API = "False";
      # Replace NODE1_IP with node1's address
      OPENAI_API_BASE_URLS = "http://127.0.0.1:8081/v1;http://NODE1_IP:8081/v1";
      OPENAI_API_KEYS = "none;none";
    };
  };

  # Start by hand when needed: sudo systemctl start gpu-high
  systemd.services.gpu-high = {
    description = "Hold AMD GPU clocks high for LLM work";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo high > "$f"
      done
    '';
    preStop = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo auto > "$f"
      done
    '';
  };

  environment.systemPackages = [
    (import inputs.nixpkgs-unstable {system = "x86_64-linux";}).tealdeer
  ];
}
