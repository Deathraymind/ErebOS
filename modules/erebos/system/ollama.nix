{inputs, ...}: let
  unstable = import inputs.nixpkgs-unstable {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };

  fetchSrc = repo: rev: sha256:
    unstable.fetchurl {
      name = "${baseNameOf repo}.tar.gz";
      url = "https://codeload.github.com/${repo}/tar.gz/${rev}";
      inherit sha256;
    };

  shadercSrc = unstable.runCommand "llama-shaderc-src" {} ''
    unpack() { mkdir -p "$2"; tar -xzf "$1" -C "$2" --strip-components=1; }
    unpack ${fetchSrc "google/shaderc" "b64fd42c4a2a9d501c47aca5d3571f7673a5e9cc" "b0f73c2f50df5f24e78fae6d04f1e95131c65ea3ea13fd8998a317a5d632a51f"} $out
    unpack ${fetchSrc "KhronosGroup/glslang" "e1b562a8bed273a02f30b59b66a5d499793cede5" "907174a24713c6202c146f164bf81783f1fbc79c8cb821a30f18f159eb980312"} $out/third_party/glslang
    unpack ${fetchSrc "KhronosGroup/SPIRV-Tools" "ef96ed763b43b59b33b31b362f09a02b729fa1c9" "82c62146083fd558735a3171cf97cfc47903ca7d368482e87f94bd44883c0f00"} $out/third_party/spirv-tools
    unpack ${fetchSrc "KhronosGroup/SPIRV-Headers" "04fd3caa1e8267e4d95c806cad901181728e1006" "392f4801409aad9c4f1b77745f179952fd6264e4c8bd0fc1bc45dfa6807bf6d0"} $out/third_party/spirv-headers
  '';

  llamaVulkan = unstable.llama-cpp-vulkan.overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [unstable.python3];
    cmakeFlags = old.cmakeFlags ++ ["-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSrc}"];
  });
in {
  nixpkgs.config.allowUnfree = true;
  services.xserver.videoDrivers = ["amdgpu"];
  hardware.graphics.enable = true; # provides the Vulkan driver (RADV)

  services.llama-cpp = {
    enable = true;
    package = llamaVulkan;
    host = "0.0.0.0";
    port = 8081;
    openFirewall = true;
    modelsPreset = {
      "*" = {
        n-gpu-layers = 99;
        ctx-size = 65536;
        parallel = 1;
        flash-attn = "on";
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
      };
      "gemma4-12b" = {
        hf-repo = "unsloth/gemma-4-12B-it-qat-GGUF:UD-Q4_K_XL";
        reasoning = "off";
        spec-type = "draft-mtp";
        spec-draft-n-max = 2;
      };
      "qwen4-35b" = {
        hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS"; # smaller than Q4_K_M
        n-cpu-moe = 27; # was 36
        ctx-size = 32768; # was 65536
        no-mmproj = true; # skips the image model, saves ~0.9GB VRAM
        threads = 6; # set to your P-core count
        batch-size = 2048;
        ubatch-size = 2048; # reads long prompts faster
        reasoning-budget = 1024;
        lazy-mode = "on";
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
      "bonsai-27b" = {
        hf-repo = "prism-ml/Ternary-Bonsai-2.5-27B-gguf:Q2_0";
        ctx-size = 49152;
        parallel = 1;
        reasoning-budget = 2048;
        temp = 1.0;
        top-p = 0.95;
        top-k = 20;
        min-p = 0;
        no-mmproj = true;
      };
    };
    extraFlags = ["--models-max" "1"];
  };

  services.open-webui = {
    enable = true;
    port = 8080;
    environment = {
      ENABLE_OLLAMA_API = "False";
      OPENAI_API_BASE_URL = "http://127.0.0.1:8081/v1";
      OPENAI_API_KEY = "none";
    };
  };
  # you have to run this sudo systemctl start gpu-high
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
    llamaVulkan
    unstable.vulkan-tools
    unstable.tealdeer
  ];
}
