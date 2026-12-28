{ config, lib, ... }:
{
  # The one place that says which language model the services use. Defined on
  # every host, so a service reads it wherever it runs; changing backend or
  # model is editing these defaults. A gateway such as LiteLLM can take over
  # later by pointing url at it, without touching the services.
  #
  # The defaults are kon's Splash (services.splash in its darwin config):
  # written out rather than read from darwinConfigurations.kon, so evaluating
  # a NixOS host does not evaluate the Mac too.
  options.llm.default = {
    url = lib.mkOption {
      type = lib.types.str;
      default = "http://kon.${config.services.tailscale.tailnet}.ts.net:8000/v1";
      description = "Base URL of the OpenAI-compatible API, up to and including /v1.";
    };
    model = lib.mkOption {
      type = lib.types.str;
      default = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M";
      description = "Model name as the API lists it under /v1/models.";
    };
  };
}
