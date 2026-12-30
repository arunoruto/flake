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

    openFirewall = lib.mkEnableOption "opening {option}`services.bichon.settings.BICHON_HTTP_PORT` in the firewall";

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
            default = "http://localhost:${toString config.services.bichon.settings.BICHON_HTTP_PORT}";
            defaultText = lib.literalExpression ''"http://localhost:''${toString config.services.bichon.settings.BICHON_HTTP_PORT}"'';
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
        };
      };
      default = { };
      example = {
        BICHON_PUBLIC_URL = "https://mail.example.com";
        BICHON_TRUSTED_PROXIES = "127.0.0.1";
      };
      description = ''
        Configuration of Bichon, passed as environment variables. See
        `bichon-server --help` for the available settings.

        These values are world-readable in the Nix store.
      '';
    };
  };

  config = lib.mkIf config.services.bichon.enable {
    assertions = [
      {
        assertion = !(config.services.bichon.settings ? BICHON_ENCRYPT_PASSWORD);
        message = "services.bichon: use `encryptPasswordFile` instead of `settings.BICHON_ENCRYPT_PASSWORD`, which would end up in the Nix store.";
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
        ) config.services.bichon.settings
        // {
          BICHON_ENCRYPT_PASSWORD_FILE = "%d/encrypt-password";
        };

      serviceConfig = {
        ExecStart = lib.getExe config.services.bichon.package;
        LoadCredential = "encrypt-password:${config.services.bichon.encryptPasswordFile}";
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStopSec = 30;

        User = "bichon";
        Group = "bichon";
        WorkingDirectory = config.services.bichon.settings.BICHON_ROOT_DIR;
        ReadWritePaths = [
          config.services.bichon.settings.BICHON_ROOT_DIR
        ]
        ++ lib.filter (path: path != null) [
          (config.services.bichon.settings.BICHON_DATA_DIR or null)
          (config.services.bichon.settings.BICHON_INDEX_DIR or null)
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
      config.services.bichon.settings.BICHON_HTTP_PORT
    ];

    users.users.bichon = {
      isSystemUser = true;
      group = "bichon";
      home = config.services.bichon.settings.BICHON_ROOT_DIR;
    };
    users.groups.bichon = { };
  };
}
