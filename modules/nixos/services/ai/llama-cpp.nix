# Serves embeddings, which the shared model's server (llm.default) does not offer.
# They let a service find text by its meaning; docs/documents.md has the use.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Multilingual, and small enough for a CPU: about 450 MB of memory. Compared on
  # sado (2027-01) without the prefixes that such models expect, as paperless sends
  # none: the best for German and the fastest. EmbeddingGemma 2 and BGE-M3 find more
  # with Bosnian questions, but take almost twice as long.
  model = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF/resolve/0f741b5a6585bd53aeb15cd1372c56f2a0f65e12/embeddinggemma-300M-Q8_0.gguf";
    hash = "sha256-tc6dd6P8Szs5zLVkPDZ3eRHMTrRqZpYurfo/X2BJDWM=";
  };
in
{
  config = lib.mkIf config.services.llama-cpp.enable {
    services.llama-cpp.settings = {
      port = lib.mkDefault 8012;
      inherit model;
      alias = "embeddinggemma-300m";
      embedding = true;
      # The most the model reads at once. A text has to fit into one batch.
      ctx-size = 2048;
      batch-size = 2048;
      ubatch-size = 2048;
      parallel = 1;
    };
    # Indexing takes all cores for minutes, so everything else goes first.
    systemd.services.llama-cpp.serviceConfig = {
      Nice = 15;
      CPUWeight = 20;
    };
  };
}
