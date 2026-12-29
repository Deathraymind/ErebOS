# LLM server for node1 (Dell T420 + RX 480), llama.cpp on Vulkan.
{inputs, ...}: let
  unstable = import inputs.nixpkgs-unstable {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };

  # Same build as the desktop, so node1 can reuse it instead of recompiling.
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
  hardware.graphics.enable = true; # Vulkan driver (RADV)
  hardware.enableRedistributableFirmware = true;

  services.llama-cpp = {
    enable = true;
    host = "0.0.0.0"; # no password: keep this LAN-only
    port = 8081;
    openFirewall = true;

    modelsPreset = {
      "*" = {
        n-gpu-layers = 99;
        ctx-size = 32768;
        parallel = 1;
        flash-attn = "on";
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        mmproj-auto = false; # skip the vision part, saves VRAM
      };

      # Main opencode helper, 5.78 GB
      "ornith-9b" = {
        hf-repo = "ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M";
        reasoning-budget = 2048;
        temp = "0.6";
        top-p = "0.95";
        top-k = 20;
      };

      # Small and light, good for lots of context or the attack lab
      "gemma4-e4b" = {
        hf-repo = "unsloth/gemma-4-E4B-it-qat-GGUF:UD-Q4_K_XL";
        reasoning = "off";
        ctx-size = 65536;
      };
    };

    # Only one model in VRAM at a time
    extraFlags = ["--models-max" "1"];
  };

  # Only expose the AMD card to Vulkan. Otherwise llama.cpp can split a model
  # across every GPU it finds, including the GTX 1050.
  systemd.services.llama-cpp.environment.VK_DRIVER_FILES = "/run/opengl-driver/share/vulkan/icd.d/radeon_icd.x86_64.json";

  environment.systemPackages = [
    llamaVulkan
    unstable.vulkan-tools
  ];
}
