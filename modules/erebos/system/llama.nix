# Shared llama.cpp setup. Import this through desktop.nix or node1.nix.
{inputs, ...}: let
  unstable = import inputs.nixpkgs-unstable {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };

  # One build for every host, so each machine doesn't recompile it.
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
    package = llamaVulkan;
    host = "0.0.0.0"; # no password: keep this LAN-only
    port = 8081;
    openFirewall = true;

    # Defaults for every model on every host. Each host sets its own ctx-size.
    modelsPreset."*" = {
      n-gpu-layers = 99;
      parallel = 1;
      flash-attn = "on";
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
    };

    extraFlags = ["--models-max" "1"]; # one model in VRAM at a time
  };
  systemd.services.gpu-high = {
    description = "Keep the AMD GPU awake with high clocks for LLM work";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo on > "$(dirname "$f")/power/control"
        echo high > "$f"
      done
    '';
    preStop = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo auto > "$f"
        echo auto > "$(dirname "$f")/power/control"
      done
    '';
  }; # Only expose AMD cards to Vulkan, so llama.cpp ignores the desktop's Intel
  # iGPU and any Nvidia card in node1.
  systemd.services.llama-cpp.environment.VK_DRIVER_FILES = "/run/opengl-driver/share/vulkan/icd.d/radeon_icd.x86_64.json";

  environment.systemPackages = [
    llamaVulkan
    unstable.vulkan-tools
  ];
}
