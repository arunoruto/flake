# Hermes Agent, limited to reading Yuvomi and messaging one person on Telegram.
# docs/hermes.md has the setup and the reasons for the limits.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = [ inputs.hermes-agent.nixosModules.default ];

  config = lib.mkIf config.services.hermes-agent.enable {
    services.hermes-agent = {
      # The default one adds speech, Matrix and cloud services, which nothing
      # here uses and sado's small system disk has no room for.
      package = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.messaging;
      # Not in services.media.dataDir: the module fills this directory during
      # activation, which at boot is before the data disks are mounted.
      stateDir = "/var/lib/hermes";

      settings = {
        model = {
          provider = "custom";
          base_url = "http://kon.sparrow-yo.ts.net:8000/v1";
          default = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M";
          # Splash offers a million tokens, more than kon has memory for.
          context_length = 131072;
        };
        # Without thinking, the model gets dates wrong.
        agent.reasoning_effort = "low";

        # What Hermes reads can contain instructions, so it gets no shell, files,
        # browser or web. A platform without a list would get all of them.
        platform_toolsets = {
          telegram = [
            "yuvomi"
            "cronjob"
            "clarify"
          ];
          cron = [ "yuvomi" ];
          cli = [ "yuvomi" ];
        };
        approvals = {
          mode = "manual";
          cron_mode = "deny";
          unattended_mode = "deny";
        };
      };

      mcpServers.yuvomi = lib.mkIf config.services.yuvomi.enable {
        url = "http://127.0.0.1:${toString config.services.yuvomi.environment.PORT}/mcp";
        headers.Authorization = "Bearer \${YUVOMI_TOKEN}";
        # The last three reach the rest of the API, such as waste collection.
        # They could also write; that the token is read-only prevents it.
        tools.include = [
          "list_tasks"
          "list_shopping_items"
          "list_upcoming_events"
          "list_api_operations"
          "get_api_operation"
          "call_api_operation"
        ];
      };

      environmentFiles = [ config.sops.templates."hermes.env".path ];
    };

    sops = {
      secrets = lib.genAttrs [
        "services/hermes/telegram-token"
        "services/hermes/telegram-user-id"
        "services/hermes/yuvomi-token"
      ] (_: { });
      templates."hermes.env" = {
        owner = config.services.hermes-agent.user;
        content = ''
          TELEGRAM_BOT_TOKEN=${config.sops.placeholder."services/hermes/telegram-token"}
          TELEGRAM_ALLOWED_USERS=${config.sops.placeholder."services/hermes/telegram-user-id"}
          TELEGRAM_HOME_CHANNEL=${config.sops.placeholder."services/hermes/telegram-user-id"}
          YUVOMI_TOKEN=${config.sops.placeholder."services/hermes/yuvomi-token"}
        '';
        restartUnits = [ "hermes-agent.service" ];
      };
    };

    systemd.services.hermes-agent.serviceConfig = {
      MemoryHigh = "1G";
      MemoryMax = "1536M";
      CapabilityBoundingSet = "";
      # Not ProtectHome: it hides /run/user, which scheduled jobs start through.
      InaccessiblePaths = [
        "/home"
        "/root"
      ];
      LockPersonality = true;
      PrivateDevices = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
    };
  };
}
