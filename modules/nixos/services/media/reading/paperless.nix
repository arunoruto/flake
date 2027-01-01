{
  lib,
  pkgs,
  config,
  inputs,
  ...
}:
let
  paperless-oidc = "pocket-id-config.env";
in
{
  disabledModules = [ "services/misc/paperless.nix" ];
  imports = [ "${inputs.nixpkgs-unstable.outPath}/nixos/modules/services/misc/paperless.nix" ];
  # imports = [ "${inputs.nixpkgs-unstable}/nixos/modules/hardware/cpu/amd-microcode.nix" ];

  options.services.paperless.openFirewall = lib.mkEnableOption "Open firewall for Paperless";

  config = lib.mkIf config.services.paperless.enable {
    services =
      let
        url = "${config.networking.hostName}.${config.services.tailscale.tailnet}.ts.net";
      in
      lib.mkMerge [
        {
          paperless =
            let
              cfg = config.services.media;
              # Every name paperless is reached by. Setting PAPERLESS_URL narrows
              # Django's ALLOWED_HOSTS to the tailnet name alone, so the tunnel
              # hostnames 400 unless they are listed here too.
              hosts = [
                "services.arnaut.me"
                url
                "${config.networking.hostName}.${config.services.cloudflared.defaultDomain}"
                config.services.cloudflared.defaultDomain
              ];
            in
            {
              # ponytail: drop the override once Hydra caches paperless again (a
              # failing wandb dependency blocked it, 2026-10-30); until then it
              # builds locally, and its ~11 min test suite (with a timing test
              # that flakes on sado's eMMC) is skipped.
              # (Python tests run as the install check; overridePythonAttrs would
              # drop the .override the paperless module applies on top.)
              package = lib.mkDefault (pkgs.unstable.paperless-ngx.overrideAttrs { doInstallCheck = false; });
              # package = lib.mkDefault pkgs.paperless-ngx;
              dataDir = lib.mkDefault "${cfg.dataDir}/paperless";
              configureTika = lib.mkDefault true;
              address = if config.services.paperless.openFirewall then "0.0.0.0" else "127.0.0.1";
              openFirewall = lib.mkDefault cfg.openFirewall;
              settings = {
                PAPERLESS_URL = "https://${url}";
                PAPERLESS_FORCE_SCRIPT_NAME = lib.mkDefault "/paperless";
                PAPERLESS_APPS = lib.mkDefault "allauth.socialaccount.providers.openid_connect";
                PAPERLESS_ALLOWED_HOSTS = lib.concatStringsSep "," hosts;
                PAPERLESS_CSRF_TRUSTED_ORIGINS = lib.concatMapStringsSep "," (h: "https://${h}") hosts;

                # AI suggestions (title, tags, correspondent, type, dates) and
                # document chat from the shared model (llm.default). What is set
                # under Administration > Configuration wins over all of this.
                PAPERLESS_AI_ENABLED = true;
                PAPERLESS_AI_LLM_BACKEND = "openai-like";
                PAPERLESS_AI_LLM_ENDPOINT = config.llm.default.url;
                PAPERLESS_AI_LLM_MODEL = config.llm.default.model;
                PAPERLESS_AI_LLM_API_KEY = "none";
                # How much of a document and of similar ones the model gets. The
                # default of 8192 cuts longer ones off.
                PAPERLESS_AI_LLM_CONTEXT_SIZE = 32768;
                # Per request. Up to 100 parts of a document are embedded in one.
                PAPERLESS_AI_LLM_REQUEST_TIMEOUT = 900;
                # Splash lets other requests, such as Home Assistant's, go first.
                # In extra_body because the OpenAI client rejects parameters it
                # does not know; toJSON because settings takes no nested attrsets.
                PAPERLESS_AI_LLM_EXTRA_PARAMS = builtins.toJSON {
                  extra_body.priority = "background";
                };
              }
              # Finds similar documents for the suggestions and the chat. Not the
              # backend "huggingface": torch generates code at runtime, which the
              # services' MemoryDenyWriteExecute forbids, so every run crashed.
              // lib.optionalAttrs config.services.llama-cpp.enable {
                PAPERLESS_AI_LLM_EMBEDDING_BACKEND = "openai-like";
                PAPERLESS_AI_LLM_EMBEDDING_ENDPOINT = "http://127.0.0.1:${toString config.services.llama-cpp.settings.port}/v1";
                PAPERLESS_AI_LLM_EMBEDDING_MODEL = config.services.llama-cpp.settings.alias;
                PAPERLESS_AI_LLM_EMBEDDING_API_KEY = "none";
              };
              environmentFile = config.sops.templates."${paperless-oidc}".path;
            };
        }
        (
          let
            path = lib.strings.substring 1 (-1) config.services.paperless.settings.PAPERLESS_FORCE_SCRIPT_NAME;
          in
          {
            # traefik.dynamicConfigOptions = lib.networking.traefikConfig {
            #   serviceName = "paperless";
            #   inherit url;
            #   inherit (config.services.paperless) port;
            #   path = config.services.paperless.settings.PAPERLESS_FORCE_SCRIPT_NAME;
            # };
            # traefik.dynamicConfigOptions = {
            #   http = {
            #     routers.paperless = {
            #       rule = "PathPrefix(`/${path}`)";
            #       # rule = "Host(`${config.services.cloudflared.defaultDomain}`)";
            #       # tls.certresolver = "cf";
            #       entrypoints = [ "websecure" ];
            #       middlewares = [ "${path}-redirect" ];
            #       service = "noop@internal";
            #     };
            #     middlewares."${path}-redirect".redirectregex = {
            #       regex = "^(http|https)://(.+?)/(.+)";
            #       replacement = "\${1}://${hostname-domain}/\${3}";
            #       permanent = true;
            #     };
            #   };
            # };
            cloudflared.tunnels."${config.networking.hostName}".ingress = [
              {
                hostname = "services.${config.services.cloudflared.defaultDomain}";
                path = "/${path}.*";
                service = "http://localhost:${builtins.toString config.services.paperless.port}";
              }
              {
                hostname = "${config.networking.hostName}.${config.services.cloudflared.defaultDomain}";
                path = "/${path}.*";
                service = "http://localhost:${builtins.toString config.services.paperless.port}";
              }
            ];
          }
        )
        {
          document-inbox.targets.paperless = {
            path = config.services.paperless.consumptionDir;
            inherit (config.services.paperless) user;
            group = config.users.users.${config.services.paperless.user}.group;
          };
        }
      ];
    networking.firewall.allowedTCPPorts = lib.mkIf config.services.paperless.openFirewall [
      config.services.paperless.port
    ];
    # users.users.paperless.extraGroups = lib.optionals (config.users.groups ? "media") [
    #   config.users.groups.media.name
    # ];

    sops = {
      secrets = {
        "services/paperless/client-id" = { };
        "services/paperless/client-secret" = { };
        "config/maileroo/server" = { };
        "config/maileroo/username" = { };
        "config/maileroo/password" = { };
      };
      # PAPERLESS_OCR_LANGUAGE lives here, not in settings: there the module also
      # rebuilds tesseract with only those languages, which takes paperless-ngx
      # off the binary cache and rebuilds it (tests and all) on every lock bump.
      # paperless-manage drops to the paperless user before sourcing this, so
      # a root-owned file leaves every var here unset in manage commands.
      # The JSON is single-quoted so that sourcing it there keeps its quotes;
      # systemd's EnvironmentFile strips the same quotes.
      templates."${paperless-oidc}" = {
        owner = config.services.paperless.user;
        content = ''
          PAPERLESS_OCR_LANGUAGE=deu+eng+bos
          PAPERLESS_EMAIL_HOST=${config.sops.placeholder."config/maileroo/server"}
          PAPERLESS_EMAIL_PORT=587
          PAPERLESS_EMAIL_USE_TLS=true
          PAPERLESS_EMAIL_USE_SSL=false
          PAPERLESS_EMAIL_HOST_USER=${config.sops.placeholder."config/maileroo/username"}
          PAPERLESS_EMAIL_HOST_PASSWORD=${config.sops.placeholder."config/maileroo/password"}
          PAPERLESS_SOCIALACCOUNT_PROVIDERS='${
            builtins.toJSON {
              openid_connect = {
                OAUTH_PKCE_ENABLED = true;
                SCOPE = [
                  "openid"
                  "profile"
                  "email"
                ];
                APPS = [
                  {
                    provider_id = "pocket-id";
                    name = "Pocket-ID";
                    client_id = config.sops.placeholder."services/paperless/client-id";
                    secret = config.sops.placeholder."services/paperless/client-secret";
                    settings.server_url = "https://id.arnaut.me";
                  }
                  {
                    provider_id = "tsidp";
                    name = "Tailscale Identity Provider";
                    client_id = "unused";
                    secret = "unused";
                    settings.server_url = "http://localhost:${builtins.toString config.services.tailscale.tsidp.localPort}";
                  }
                ];
              };
            }
          }'
        '';
      };
    };
  };
}
