# Desktop: RX 6700 XT, 12 GB
{inputs, ...}: {
  nixpkgs.config.allowUnfree = true;
  services.xserver.videoDrivers = ["amdgpu"];

  services.llama-cpp.modelsPreset = {
    "*" = {
      ctx-size = 65536;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };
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
      OPENAI_API_BASE_URLS = "http://127.0.0.1:8081/v1;http://192.168.1.100:8090/v1";
      OPENAI_API_KEYS = "none;none";
    };
  };

  environment.systemPackages = [
    (import inputs.nixpkgs-unstable {system = "x86_64-linux";}).tealdeer
  ];
}
