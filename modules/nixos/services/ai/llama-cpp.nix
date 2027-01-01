# Serves embeddings, which the shared model's server (llm.default) does not offer.
# They let a service find text by its meaning; docs/documents.md has the use.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Multilingual and small. Compared on sado's CPU (2027-01) without the prefixes that
  # such models expect, as paperless sends none: the best for German and the fastest.
  # EmbeddingGemma 2 and BGE-M3 find more with Bosnian questions, but take almost
  # twice as long.
  model = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF/resolve/0f741b5a6585bd53aeb15cd1372c56f2a0f65e12/embeddinggemma-300M-Q8_0.gguf";
    hash = "sha256-tc6dd6P8Szs5zLVkPDZ3eRHMTrRqZpYurfo/X2BJDWM=";
  };
in
{
  config = lib.mkIf config.services.llama-cpp.enable {
    services.llama-cpp = {
      # Uses the GPU, also an integrated one, and the CPU if there is none. On sado's
      # Intel N150 that is almost twice as fast as the CPU and leaves the cores free, for
      # about 1 GB of memory instead of 450 MB.
      package = lib.mkDefault pkgs.llama-cpp-vulkan;
      settings = {
        port = lib.mkDefault 8012;
        inherit model;
        alias = "embeddinggemma-300m";
        embedding = true;
        n-gpu-layers = 99; # all of them
        # The most the model reads at once. A text has to fit into one batch.
        ctx-size = 2048;
        batch-size = 2048;
        ubatch-size = 2048;
        parallel = 1;
      };
    };
    systemd.services.llama-cpp = {
      # Without a place to keep the compiled shaders, every start takes half a minute.
      environment.MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
      # Without a GPU, indexing takes all cores for minutes: everything else goes first.
      serviceConfig = {
        Nice = 15;
        CPUWeight = 20;
      };
    };
  };
}
