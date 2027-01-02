# Desktop: one engine per GPU.
#
#   RX 9060 XT 16 GB  Radiance  port 8090  Qwen
#   RX 6700 XT 12 GB  Ocak      port 8091  models that fit in 12 GB (Ornith, Gemma)
{
  imports = [
    ../../../modules/common/inference-engines/ocak.nix
    ../../../modules/common/inference-engines/radiance.nix
  ];

  services.ocak.settings = {
    gpu = "6700"; # part of the name in `ocak hw`
    port = 8091;
  };

  ErebOS.radiance = {
    gpu = "GPU-3e5101d341c72d24"; # get the exact gpu id
    settings = {
      server = {
        host = "0.0.0.0"; # inside the container
        port = 8000;
      };
      cards = [0]; # the only card it can see
      memory = {
        gpu-headroom-mib = 768; # VRAM left for the desktop
        host-mib = 21504;
        host-headroom-mib = 1536;
      };
      models.qwen4 = {
        aliases = ["qwen4-35b" "Qwen4-35B-A3B-UD-IQ4_XS"]; # names opencode uses
        model = "/models/qwen4-35b-a3b-iq4r-v4-df2-mlfix.rad";
        tp = 1;
        pin = true; # stays loaded: stop the service before gaming
        max-num-seqs = 1;
        max-model-len = 65536;
        kv-cache-dtype = "i8";
        placement = "expert_tiered"; # Qwen doesn't fit in 16 GB, the rest goes in RAM
        host-pool-mib = 9600;
        copyless-residents = false;
        weights-disk-tier = true;
        embedding-placement = "ram";
        ngram-placement = "disk";
        prefix-cache-mib = 1024;
        checkpoint-slots = 16;
        checkpoint-draft-window = true;
        num-speculative-tokens = 3;
        draft-window = "adaptive";
        mm-max-patches = 0; # text only
        temp = 1.0;
        top-p = 0.95;
        top-k = 20;
        thinking-token-budget = 6144;
      };
    };
  };

  # Web UI for both cards and node1
  services.open-webui = {
    enable = true;
    port = 8080;
    environment = {
      ENABLE_OLLAMA_API = "False";
      OPENAI_API_BASE_URLS = "http://127.0.0.1:8090/v1;http://127.0.0.1:8091/v1;http://192.168.1.100:8081/v1";
      OPENAI_API_KEYS = "none;none;none";
    };
  };
}
