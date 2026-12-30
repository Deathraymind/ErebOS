# node1: Dell T420 + RX 480, 8 GB. Shared setup is in modules/erebos/system/llama.nix.
{
  ErebOS.llamaPresets = {
    "*" = {
      ctx-size = 32768;
      cache-type-k = "f16";
      cache-type-v = "f16";
      mmproj-auto = false; # skip the vision part, saves VRAM
    };

    # Main opencode helper, 5.78 GB
    "ornith-9b" = {
      hf-repo = "ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M";
      reasoning-budget = 2048;
      spec-type = "draft-mtp";
      spec-draft-n-max = 2; # guess 2 tokens at a time
      temp = "0.6";
      top-p = "0.95";
      top-k = 20;
    };
    # Lightweight research worker
    "qwen35-4b" = {
      hf-repo = "unsloth/Qwen3.5-4B-GGUF:Q4_K_M";
      ctx-size = 16384;
      reasoning = "off";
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
}
