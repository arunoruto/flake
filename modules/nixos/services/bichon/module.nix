{
  config,
  lib,
  pkgs,
  ...
}:
{
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  options.services.bichon = {
    enable = lib.mkEnableOption "Bichon, a self-hosted email archive";

    package = lib.mkPackageOption pkgs "bichon" { };

    encryptPasswordFile = lib.mkOption {
      type = lib.types.externalPath;
      example = "/run/secrets/bichon/encrypt-password";
      description = ''
        File with the password that the credentials of the mail accounts are
        encrypted with. It is passed on as a systemd credential, so only root
        needs to be able to read it. The archived mail itself is not encrypted.

        Keep a copy of it, and do not change it later: the stored credentials
        cannot be read with another password.
      '';
    };

    openFirewall = lib.mkEnableOption "opening {option}`services.bichon.environment.BICHON_HTTP_PORT` in the firewall";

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
          BICHON_BIND_IP = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1";
            example = "0.0.0.0";
            description = ''
              IP address to listen on. The account `admin` starts out with a
              password that is publicly known, so change it before listening on
              more than loopback.
            '';
          };

          BICHON_HTTP_PORT = lib.mkOption {
            type = lib.types.port;
            default = 15630;
            description = "Port of the web interface and the API.";
          };

          BICHON_PUBLIC_URL = lib.mkOption {
            type = lib.types.str;
            default = "http://localhost:${toString config.services.bichon.environment.BICHON_HTTP_PORT}";
            defaultText = lib.literalExpression ''"http://localhost:''${toString config.services.bichon.environment.BICHON_HTTP_PORT}"'';
            example = "https://mail.example.com";
            description = "Address under which Bichon is opened in the browser.";
          };

          BICHON_ROOT_DIR = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/bichon";
            description = "Directory of the archive, its search index and the database.";
          };

          BICHON_ANSI_LOGS = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether to color the log.";
          };

          BICHON_DATA_DIR = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "/mnt/archive/bichon";
            description = "Directory of the archived mail, if it should not be in `BICHON_ROOT_DIR`.";
          };

          BICHON_INDEX_DIR = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "/mnt/fast/bichon";
            description = "Directory of the search index, if it should not be in `BICHON_ROOT_DIR`.";
          };

          BICHON_BASE_URL = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "/bichon";
            description = "Path under which the web interface is served. Bichon uses `/` if this is `null`.";
          };

          BICHON_TRUSTED_PROXIES = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "127.0.0.1,10.0.0.0/8";
            description = ''
              Reverse proxies whose forwarding headers, such as `X-Forwarded-For`,
              are trusted, as a comma-separated list of IP addresses and networks.
              If this is `null`, the headers are ignored.
            '';
          };

          BICHON_CORS_ORIGINS = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "https://app.example.com";
            description = "Comma-separated origins that may use the API from a browser; none if this is `null`.";
          };

          BICHON_WEBUI_TOKEN_EXPIRATION_HOURS = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.positive;
            default = null;
            description = "Hours until a sign-in to the web interface expires. Bichon uses 168 if this is `null`.";
          };

          BICHON_LOG_LEVEL = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "debug";
            description = "Log level. Bichon uses `info` if this is `null`.";
          };

          BICHON_SYNC_CONCURRENCY = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.positive;
            default = null;
            example = 2;
            description = "Number of mailboxes synced at once. Bichon uses twice the number of CPU cores if this is `null`.";
          };

          BICHON_IMAP_TIMEOUT_SECONDS = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.unsigned;
            default = null;
            description = ''
              Seconds to wait for an answer of an IMAP server; 0 waits forever. Bichon
              uses 90 if this is `null`.
            '';
          };

          BICHON_ENABLE_SMTP = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = "Whether to run an SMTP server that archives the mail sent to it. Off if this is `null`.";
          };

          BICHON_SMTP_PORT = lib.mkOption {
            type = lib.types.nullOr lib.types.port;
            default = null;
            description = "Port of the SMTP server. Bichon uses 2525 if this is `null`.";
          };

          BICHON_SMTP_ENCRYPTION = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.enum [
                "none"
                "starttls"
                "tls"
              ]
            );
            default = null;
            description = "Encryption of the SMTP server. Bichon uses `starttls` if this is `null`.";
          };

          BICHON_SMTP_AUTH_REQUIRED = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = "Whether the SMTP server requires signing in. It does if this is `null`.";
          };

          BICHON_ENABLE_REST_HTTPS = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = "Whether to serve the web interface and the API over HTTPS. Off if this is `null`.";
          };

          BICHON_TLS_CERT_PATH = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Certificate chain for TLS. The user `bichon` must be able to read it.";
          };

          BICHON_TLS_KEY_PATH = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Private key for TLS. The user `bichon` must be able to read it.";
          };
        };
      };
      default = { };
      example = {
        BICHON_PUBLIC_URL = "https://mail.example.com";
        BICHON_TRUSTED_PROXIES = "127.0.0.1";
      };
      description = ''
        Environment variables that configure Bichon. Variables without an
        option of their own can be set as well, see `bichon-server --help`.
        Those that are `null` are not set. A variable that is set takes
        precedence over the web interface.

        These values are world-readable in the Nix store. Use
        {option}`services.bichon.environmentFile` for secrets.
      '';
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.externalPath;
      default = null;
      example = "/run/secrets/bichon.env";
      description = ''
        File with further environment variables, one `NAME=value` per line, for
        values that must not be in the Nix store. It takes precedence over
        {option}`services.bichon.environment`. Only root needs to be able to
        read it. The encryption password belongs in
        {option}`services.bichon.encryptPasswordFile`.
      '';
    };
  };

  config = lib.mkIf config.services.bichon.enable {
    assertions = [
      {
        assertion = !(config.services.bichon.environment ? BICHON_ENCRYPT_PASSWORD);
        message = "services.bichon: use `encryptPasswordFile` instead of `environment.BICHON_ENCRYPT_PASSWORD`, which would end up in the Nix store.";
      }
    ];

    systemd.tmpfiles.settings."10-bichon" =
      lib.genAttrs config.systemd.services.bichon.serviceConfig.ReadWritePaths
        (_: {
          d = {
            user = "bichon";
            group = "bichon";
            mode = "0700";
          };
        });

    systemd.services.bichon = {
      description = "Bichon email archive";
      documentation = [ "https://bichon.rustmailer.com/docs" ];
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      unitConfig.RequiresMountsFor = config.systemd.services.bichon.serviceConfig.ReadWritePaths;

      environment =
        lib.mapAttrs (
          _: value: if lib.isBool value then lib.boolToString value else lib.mapNullable toString value
        ) config.services.bichon.environment
        // {
          BICHON_ENCRYPT_PASSWORD_FILE = "%d/encrypt-password";
        };

      serviceConfig = {
        ExecStart = lib.getExe config.services.bichon.package;
        EnvironmentFile = lib.mkIf (
          config.services.bichon.environmentFile != null
        ) config.services.bichon.environmentFile;
        LoadCredential = "encrypt-password:${config.services.bichon.encryptPasswordFile}";
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStopSec = 30;

        User = "bichon";
        Group = "bichon";
        WorkingDirectory = config.services.bichon.environment.BICHON_ROOT_DIR;
        ReadWritePaths = [
          config.services.bichon.environment.BICHON_ROOT_DIR
        ]
        ++ lib.filter (path: path != null) [
          config.services.bichon.environment.BICHON_DATA_DIR
          config.services.bichon.environment.BICHON_INDEX_DIR
        ];
        LimitNOFILE = 65536;
        UMask = "0077";

        CapabilityBoundingSet = "";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        PrivateUsers = true;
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

    networking.firewall.allowedTCPPorts = lib.mkIf config.services.bichon.openFirewall [
      config.services.bichon.environment.BICHON_HTTP_PORT
    ];

    users.users.bichon = {
      isSystemUser = true;
      group = "bichon";
      home = config.services.bichon.environment.BICHON_ROOT_DIR;
    };
    users.groups.bichon = { };
  };
}
