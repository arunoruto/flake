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

    openFirewall = lib.mkEnableOption "opening {option}`services.yuvomi.settings.PORT` in the firewall";

    settings = lib.mkOption {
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
        };
      };
      default = { };
      example = {
        BASE_URL = "https://yuvomi.example.com";
        SESSION_SECURE = true;
        BACKUP_KEEP = 14;
      };
      description = ''
        Configuration of Yuvomi, passed as environment variables. See
        <https://github.com/ulsklyc/yuvomi/blob/main/.env.example> for the
        available settings.

        Behind a reverse proxy with HTTPS, set `BASE_URL` to the public address
        and `SESSION_SECURE` to `true`.

        These values are world-readable in the Nix store. Use
        {option}`services.yuvomi.secretFiles` for secrets.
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
        Files with the values of secret settings, by the name of the setting.
        They are passed on as systemd credentials, so only root needs to be able
        to read them. This works for the settings that support the `_FILE`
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
          lib.intersectAttrs config.services.yuvomi.secretFiles config.services.yuvomi.settings == { };
        message = "services.yuvomi: a setting must not be in both `settings` and `secretFiles`.";
      }
    ];

    services.yuvomi.settings.DB_PATH = "${config.services.yuvomi.dataDir}/yuvomi.db";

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
        ) config.services.yuvomi.settings
        // lib.mapAttrs' (
          name: _: lib.nameValuePair "${name}_FILE" "%d/${name}"
        ) config.services.yuvomi.secretFiles;

      serviceConfig = {
        ExecStart = lib.getExe config.services.yuvomi.package;
        LoadCredential = lib.mapAttrsToList (
          name: path: "${name}:${path}"
        ) config.services.yuvomi.secretFiles;
        Restart = "on-failure";

        User = "yuvomi";
        Group = "yuvomi";
        WorkingDirectory = config.services.yuvomi.dataDir;
        ReadWritePaths = [
          config.services.yuvomi.dataDir
          config.services.yuvomi.settings.BACKUP_DIR
          config.services.yuvomi.settings.DOCUMENT_STORAGE_LOCAL_PATH
          config.services.yuvomi.settings.MODULES_DIR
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
      config.services.yuvomi.settings.PORT
    ];

    users.users.yuvomi = {
      isSystemUser = true;
      group = "yuvomi";
      home = config.services.yuvomi.dataDir;
    };
    users.groups.yuvomi = { };
  };
}
