{
  config,
  lib,
  pkgs,
  ...
}:
let
  # The assistant reads the finances through Sure's MCP server.
  assistant = config.services.hermes-agent.enable;
  # Offered by services.tailscale.servePorts, which the host sets.
  domain = "${config.networking.hostName}.${config.services.tailscale.tailnet}.ts.net:${toString config.services.sure.port}";
in
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  config = lib.mkIf config.services.sure.enable {
    services.sure = {
      # The same build as `nix build .#sure`, which its test covers.
      package = lib.mkDefault pkgs.unstable.sure;
      port = lib.mkDefault 3011; # 3000 is yuvomi's
      environment = {
        APP_DOMAIN = domain;
        # Tailscale does the TLS. Leave RAILS_FORCE_SSL off: it sends HSTS, and
        # browsers then refuse every plain-HTTP service on this host name.
        RAILS_ASSUME_SSL = "true";
        # Pocket ID only. Its first user becomes the administrator.
        OIDC_ISSUER = "https://id.arnaut.me";
        OIDC_REDIRECT_URI = "https://${domain}/auth/openid_connect/callback";
        OIDC_BUTTON_LABEL = "Pocket ID";
        AUTH_LOCAL_LOGIN_ENABLED = "false";
        ONBOARDING_STATE = "closed"; # no sign-up with a password
        # Chat and categorising use the shared model (llm.default), so nothing
        # goes to a cloud service. What is set here is locked in the web UI.
        LLM_PROVIDER = "openai";
        OPENAI_URI_BASE = config.llm.default.url;
        OPENAI_MODEL = config.llm.default.model;
        OPENAI_ACCESS_TOKEN = "unused"; # no key needed, but it turns the AI on
        # The default of 2048 tokens is too small for the category list.
        LLM_CONTEXT_WINDOW = "32768";
        # Seconds, for one request and for a whole chat answer.
        OPENAI_REQUEST_TIMEOUT = "120";
        AI_RESPONSE_TIMEOUT = "600";
      };
      environmentFiles = [ config.sops.templates."sure.env".path ];
    };

    sops = {
      secrets = {
        "services/sure/client-id" = { };
        "services/sure/client-secret" = { };
      }
      // lib.optionalAttrs assistant {
        "services/sure/mcp-token" = { };
        "services/sure/mcp-user-email" = { };
      };
      templates."sure.env" = {
        content = ''
          OIDC_CLIENT_ID=${config.sops.placeholder."services/sure/client-id"}
          OIDC_CLIENT_SECRET=${config.sops.placeholder."services/sure/client-secret"}
        ''
        + lib.optionalString assistant ''
          MCP_API_TOKEN=${config.sops.placeholder."services/sure/mcp-token"}
          MCP_USER_EMAIL=${config.sops.placeholder."services/sure/mcp-user-email"}
        '';
        restartUnits = [
          "sure-web.service"
          "sure-worker.service"
        ];
      };
    };
  };
}
