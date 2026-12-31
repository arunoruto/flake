{
  config,
  lib,
  pkgs,
  ...
}:
{
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  options.services.yuvomi = {
    enable = lib.mkEnableOption "Yuvomi, a self-hosted family planner";

    package = lib.mkPackageOption pkgs "yuvomi" { };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/yuvomi";
      description = "Directory of the database and, by default, of all other state.";
    };

    openFirewall = lib.mkEnableOption "opening {option}`services.yuvomi.environment.PORT` in the firewall";

    environment = lib.mkOption {
      type = lib.types.submodule {
        freeformType = lib.types.attrsOf (
          lib.types.nullOr (
            lib.types.oneOf [
              lib.types.bool
              lib.types.int
              lib.types.str
            ]
          )
        );

        options = {
          BIND_ADDRESS = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1";
            example = "0.0.0.0";
            description = "IP address to listen on. Host names are not accepted.";
          };

          PORT = lib.mkOption {
            type = lib.types.port;
            default = 3000;
            description = "Port to listen on.";
          };

          TRUST_PROXY = lib.mkOption {
            type = lib.types.str;
            default = "loopback";
            example = "172.16.0.0/12,10.0.0.0/8";
            description = ''
              Reverse proxies whose `X-Forwarded-For` header is trusted. The
              default covers a proxy on the same host.
            '';
          };

          TZ = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = config.time.timeZone;
            defaultText = lib.literalExpression "config.time.timeZone";
            example = "Europe/Berlin";
            description = ''
              Time zone of the backup schedule, and default for the time zone
              of the household. Yuvomi uses UTC if this is `null`.
            '';
          };

          BACKUP_DIR = lib.mkOption {
            type = lib.types.str;
            default = "${config.services.yuvomi.dataDir}/backups";
            defaultText = lib.literalExpression ''"''${config.services.yuvomi.dataDir}/backups"'';
            description = "Directory for scheduled database backups.";
          };

          DOCUMENT_STORAGE_LOCAL_PATH = lib.mkOption {
            type = lib.types.str;
            default = "${config.services.yuvomi.dataDir}/documents";
            defaultText = lib.literalExpression ''"''${config.services.yuvomi.dataDir}/documents"'';
            description = ''
              Directory for uploaded documents, used if
              `DOCUMENT_STORAGE_LOCAL_ENABLED` is `true`; otherwise they are
              stored in the database.
            '';
          };

          MODULES_DIR = lib.mkOption {
            type = lib.types.str;
            default = "${config.services.yuvomi.dataDir}/modules";
            defaultText = lib.literalExpression ''"''${config.services.yuvomi.dataDir}/modules"'';
            description = "Directory for third-party modules.";
          };

          MODULES_ALLOW_WEB_INSTALL = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Whether admins can install third-party modules from GitHub or a
              ZIP file, and delete them, in the web interface. A module is
              JavaScript that runs with the session of everyone who opens it.
            '';
          };

          BASE_URL = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "https://yuvomi.example.com";
            description = ''
              Public address of Yuvomi, without a path. Needed for passkeys and for
              the links in password reset and invitation mails.
            '';
          };

          MCP_INTERNAL_BASE_URL = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "http://127.0.0.1:3000";
            description = ''
              Address under which the MCP endpoint reaches the API. Yuvomi uses
              `BASE_URL` if this is `null`.
            '';
          };

          SESSION_SECURE = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Whether Yuvomi is only reached over HTTPS. Marks the session cookie as
              secure, so signing in over plain HTTP no longer works.
            '';
          };

          LOG_LEVEL = lib.mkOption {
            type = lib.types.enum [
              "debug"
              "info"
              "warn"
              "error"
            ];
            default = "info";
            description = "Least severe messages to log.";
          };

          MAX_UPLOAD_MB = lib.mkOption {
            type = lib.types.ints.between 1 100;
            default = 5;
            description = ''
              Largest upload in megabytes. Uploads are held in memory, and a reverse
              proxy has to allow 1.4 times this size.
            '';
          };

          SYNC_INTERVAL_MINUTES = lib.mkOption {
            type = lib.types.ints.positive;
            default = 15;
            description = "Minutes between two syncs of calendars and contacts.";
          };

          PASSKEYS_ENABLED = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether members can sign in with passkeys. Requires `BASE_URL`.";
          };

          AUTH_ALLOW_PASSWORD_LOGIN = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = ''
              Whether members can sign in with a password. Turning it off has no
              effect until an admin account is linked to the OIDC provider.
            '';
          };

          OIDC_ISSUER = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "https://id.example.com";
            description = ''
              Address of the OIDC provider. OIDC also needs `OIDC_CLIENT_ID`,
              `OIDC_REDIRECT_URI` and the secret `OIDC_CLIENT_SECRET`.
            '';
          };

          OIDC_CLIENT_ID = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Client ID at the OIDC provider.";
          };

          OIDC_REDIRECT_URI = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "https://yuvomi.example.com/api/v1/auth/oidc/callback";
            description = "Callback address, exactly as registered at the OIDC provider.";
          };

          OIDC_ALLOW_SIGNUP = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether the first sign-in through OIDC creates an account for unknown users.";
          };

          BACKUP_ENABLED = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether to back up the database on a schedule.";
          };

          BACKUP_SCHEDULE = lib.mkOption {
            type = lib.types.str;
            default = "0 2 * * *";
            description = "Time of the backups, as a cron expression in the time zone `TZ`.";
          };

          BACKUP_KEEP = lib.mkOption {
            type = lib.types.ints.positive;
            default = 7;
            description = "Number of scheduled backups to keep.";
          };

          DOCUMENT_STORAGE_LOCAL_ENABLED = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = ''
              Whether to store new documents in `DOCUMENT_STORAGE_LOCAL_PATH` instead
              of the database. Existing documents are not moved.
            '';
          };

          EMAIL_SMTP_HOST = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "smtp.example.com";
            description = ''
              SMTP server for password resets, invitations and notifications. The
              `EMAIL_*` variables take precedence over the web interface; if they are
              `null`, mail is configured there.
            '';
          };

          EMAIL_SMTP_PORT = lib.mkOption {
            type = lib.types.nullOr lib.types.port;
            default = null;
            example = 587;
            description = "Port of the SMTP server.";
          };

          EMAIL_SMTP_SECURE = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.enum [
                "ssl"
                "starttls"
                "none"
              ]
            );
            default = null;
            description = "Encryption of the connection to the SMTP server.";
          };

          EMAIL_SMTP_USER = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "User name at the SMTP server. The password is the secret `EMAIL_SMTP_PASS`.";
          };

          EMAIL_FROM_ADDRESS = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "yuvomi@example.com";
            description = "Sender address of mails.";
          };

          WEATHER_LAT = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "52.52";
            description = "Latitude for the weather widget, which uses Open-Meteo.";
          };

          WEATHER_LON = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "13.41";
            description = "Longitude for the weather widget.";
          };

          WEATHER_CITY = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "Berlin";
            description = "Name of the place shown in the weather widget.";
          };

          IMMICH_URL = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "https://immich.example.com";
            description = "Immich server for the photo screensaver. Its API key is the secret `IMMICH_API_KEY`.";
          };

          ICS_SUBSCRIPTION_ALLOW_PRIVATE_NETWORK = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether calendar subscriptions may be on a private network.";
          };

          NOTIFICATION_ALLOW_PRIVATE_NETWORK = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether notification services may be on a private network.";
          };

          RECIPE_PROVIDER_ALLOW_PRIVATE_NETWORK = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether Mealie and Tandoor servers may be on a private network.";
          };

          WASTE_SOURCE_ALLOW_PRIVATE_NETWORK = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether waste collection calendars may be on a private network.";
          };
        };
      };
      default = { };
      example = {
        BASE_URL = "https://yuvomi.example.com";
        SESSION_SECURE = true;
        BACKUP_KEEP = 14;
      };
      description = ''
        Environment variables that configure Yuvomi. Variables without an
        option of their own can be set as well, see
        <https://github.com/ulsklyc/yuvomi/blob/main/.env.example>. Those that
        are `null` are not set.

        Behind a reverse proxy with HTTPS, set `BASE_URL` to the public address
        and `SESSION_SECURE` to `true`.

        These values are world-readable in the Nix store. Use
        {option}`services.yuvomi.secretFiles` or
        {option}`services.yuvomi.environmentFile` for secrets.
      '';
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.externalPath;
      default = null;
      example = "/run/secrets/yuvomi.env";
      description = ''
        File with further environment variables, one `NAME=value` per line, for
        values that must not be in the Nix store. It takes precedence over
        {option}`services.yuvomi.environment`. Only root needs to be able to
        read it. A variable must not also be in
        {option}`services.yuvomi.secretFiles`, or Yuvomi refuses to start.
      '';
    };

    secretFiles = lib.mkOption {
      type = lib.types.attrsOf lib.types.externalPath;
      default = { };
      example = {
        DB_ENCRYPTION_KEY = "/run/secrets/yuvomi/db-encryption-key";
        OIDC_CLIENT_SECRET = "/run/secrets/yuvomi/oidc-client-secret";
      };
      description = ''
        Files with the values of secret variables, by the name of the variable.
        They are passed on as systemd credentials, so only root needs to be able
        to read them. This works for the variables that support the `_FILE`
        suffix upstream; other names are ignored by Yuvomi.

        `SESSION_SECRET` and `DB_ENCRYPTION_KEY` are generated in
        `.secrets` in the data directory on the first start if they are not set here.
        The database and its backups cannot be read without the latter, so
        keep a copy of it. It cannot be changed later by setting another key.
      '';
    };
  };

  config = lib.mkIf config.services.yuvomi.enable {
    assertions = [
      {
        assertion =
          lib.intersectAttrs config.services.yuvomi.secretFiles config.services.yuvomi.environment == { };
        message = "services.yuvomi: a variable must not be in both `environment` and `secretFiles`.";
      }
    ];

    services.yuvomi.environment.DB_PATH = "${config.services.yuvomi.dataDir}/yuvomi.db";

    systemd.tmpfiles.settings."10-yuvomi" =
      lib.genAttrs config.systemd.services.yuvomi.serviceConfig.ReadWritePaths
        (_: {
          d = {
            user = "yuvomi";
            group = "yuvomi";
            mode = "0700";
          };
        });

    systemd.services.yuvomi = {
      description = "Yuvomi family planner";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      unitConfig.RequiresMountsFor = config.systemd.services.yuvomi.serviceConfig.ReadWritePaths;

      environment =
        lib.mapAttrs (
          _: value: if lib.isBool value then lib.boolToString value else lib.mapNullable toString value
        ) config.services.yuvomi.environment
        // lib.mapAttrs' (
          name: _: lib.nameValuePair "${name}_FILE" "%d/${name}"
        ) config.services.yuvomi.secretFiles;

      serviceConfig = {
        ExecStart = lib.getExe config.services.yuvomi.package;
        EnvironmentFile = lib.mkIf (
          config.services.yuvomi.environmentFile != null
        ) config.services.yuvomi.environmentFile;
        LoadCredential = lib.mapAttrsToList (
          name: path: "${name}:${path}"
        ) config.services.yuvomi.secretFiles;
        Restart = "on-failure";

        User = "yuvomi";
        Group = "yuvomi";
        WorkingDirectory = config.services.yuvomi.dataDir;
        ReadWritePaths = [
          config.services.yuvomi.dataDir
          config.services.yuvomi.environment.BACKUP_DIR
          config.services.yuvomi.environment.DOCUMENT_STORAGE_LOCAL_PATH
          config.services.yuvomi.environment.MODULES_DIR
        ];
        UMask = "0077";

        # No MemoryDenyWriteExecute: the JIT compiler of Node.js needs it off.
        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        PrivateUsers = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf config.services.yuvomi.openFirewall [
      config.services.yuvomi.environment.PORT
    ];

    users.users.yuvomi = {
      isSystemUser = true;
      group = "yuvomi";
      home = config.services.yuvomi.dataDir;
    };
    users.groups.yuvomi = { };
  };
}
