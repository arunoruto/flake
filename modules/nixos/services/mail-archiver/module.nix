{
  config,
  lib,
  pkgs,
  ...
}:
let
  settingsFormat = pkgs.formats.json { };
  inherit (config.services.mail-archiver) dataDir database settings;
in
{
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  options.services.mail-archiver = {
    enable = lib.mkEnableOption "Mail-Archiver, a web application for archiving and searching email";

    package = lib.mkPackageOption pkgs "mail-archiver" { };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "0.0.0.0";
      description = "IP address to listen on.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 5000;
      description = "Port of the web interface, the API and the MCP server.";
    };

    openFirewall = lib.mkEnableOption "opening {option}`services.mail-archiver.port` in the firewall";

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/mail-archiver";
      description = ''
        Directory for uploads, exports and the keys that protect the sessions.
        The mail itself is stored in the database.
      '';
    };

    database.createLocally = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to create a local PostgreSQL database and connect to it through
        its socket. Otherwise, set `ConnectionStrings__DefaultConnection` in
        {option}`services.mail-archiver.environmentFile`.
      '';
    };

    database.directory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/mnt/storage/mail-archiver-database";
      description = ''
        Directory for the local database, as a PostgreSQL tablespace, if it
        should not be stored with the other databases. It holds all archived
        mail and attachments.
      '';
    };

    environmentFile = lib.mkOption {
      type = lib.types.externalPath;
      example = "/run/secrets/mail-archiver.env";
      description = ''
        File with the secrets, as environment variables. They take precedence
        over {option}`services.mail-archiver.settings`, with `__` between the
        levels. Two of them are needed:

        - `Authentication__Password`: password that the administrator account is
          created with. Without it, a publicly known one is used.
        - `Security__CredentialEncryptionKey`: encrypts the credentials of the
          mail accounts in the database, which are stored in plain text without
          it. Create it with `openssl rand -base64 32`, and keep a copy.
      '';
    };

    settings = lib.mkOption {
      type = lib.types.submodule {
        freeformType = settingsFormat.type;

        options = {
          Authentication.Username = lib.mkOption {
            type = lib.types.str;
            default = "admin";
            description = "Name of the administrator account that is created on the first start.";
          };

          DeletionPolicy.DeletionAllowed = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether archived mail can be deleted from the archive.";
          };

          Mcp = {
            Enabled = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether to offer the archive to AI agents, read-only, through an
                MCP server at `/mcp`. It takes the API key of a user and shows
                the mail accounts that this user may see.
              '';
            };

            AllowAttachmentDownloads = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether the MCP server hands out attachments.";
            };

            AllowMessageDownloads = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether the MCP server hands out complete original messages.";
            };
          };

          MailSync.IntervalMinutes = lib.mkOption {
            type = lib.types.ints.positive;
            default = 15;
            description = "Minutes between two synchronizations of a mail account.";
          };

          ReleaseNotes.UpdateHintEnabled = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether to ask GitHub for new versions and show a hint.";
          };

          TimeZone.DisplayTimeZoneId = lib.mkOption {
            type = lib.types.str;
            default = if config.time.timeZone == null then "Etc/UTC" else config.time.timeZone;
            defaultText = lib.literalExpression ''if config.time.timeZone == null then "Etc/UTC" else config.time.timeZone'';
            description = "Time zone that dates are shown in.";
          };
        };
      };
      default = { };
      example = {
        Mcp.Enabled = true;
        BandwidthTracking = {
          Enabled = true;
          DailyLimitMb = 2500;
        };
      };
      description = ''
        Settings that differ from
        [appsettings.json](https://github.com/s1t5/mail-archiver/blob/main/appsettings.json),
        described in the
        [setup guide](https://github.com/s1t5/mail-archiver/blob/main/doc/Setup.md).
        They end up in the Nix store, so secrets belong into
        {option}`services.mail-archiver.environmentFile`.
      '';
    };
  };

  config = lib.mkIf config.services.mail-archiver.enable {
    assertions = [
      {
        assertion = database.directory == null || database.createLocally;
        message = "services.mail-archiver: `database.directory` only works together with `database.createLocally`.";
      }
    ];

    services.mail-archiver.settings = {
      Urls = "http://${config.services.mail-archiver.host}:${toString config.services.mail-archiver.port}";
      DataProtection.KeyPath = "${dataDir}/keys";
      ConnectionStrings = lib.mkIf database.createLocally {
        DefaultConnection = "Host=/run/postgresql;Database=mail-archiver;Username=mail-archiver";
      };
    };

    services.postgresql = lib.mkIf database.createLocally {
      enable = true;
      ensureDatabases = [ "mail-archiver" ];
      ensureUsers = [
        {
          name = "mail-archiver";
          ensureDBOwnership = true;
        }
      ];
    };

    systemd = {
      tmpfiles.settings."10-mail-archiver" = {
        ${dataDir}.d = {
          user = "mail-archiver";
          group = "mail-archiver";
          mode = "0700";
        };
      }
      // lib.optionalAttrs (database.directory != null) {
        ${database.directory}.d = {
          user = "postgres";
          group = "postgres";
          mode = "0700";
        };
      };

      services = {
        postgresql = lib.mkIf (database.directory != null) {
          unitConfig.RequiresMountsFor = [ database.directory ];
          # The dash keeps the other databases working if the directory is missing.
          serviceConfig.ReadWritePaths = [ "-${database.directory}" ];
        };

        mail-archiver-tablespace = lib.mkIf (database.directory != null) {
          description = "Tablespace of the Mail-Archiver database";
          requires = [ "postgresql.target" ];
          after = [ "postgresql.target" ];
          requiredBy = [ "mail-archiver.service" ];
          before = [ "mail-archiver.service" ];
          path = [ config.services.postgresql.package ];
          environment.PGPORT = toString config.services.postgresql.settings.port;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
          };
          script = ''
            query() { psql --no-psqlrc --set ON_ERROR_STOP=1 --tuples-only --no-align --command "$1"; }

            if [ -z "$(query "SELECT 1 FROM pg_tablespace WHERE spcname = 'mail-archiver'")" ]; then
              query "CREATE TABLESPACE \"mail-archiver\" LOCATION '${database.directory}'"
            fi
            if [ -z "$(query "SELECT 1 FROM pg_database d JOIN pg_tablespace t ON t.oid = d.dattablespace WHERE d.datname = 'mail-archiver' AND t.spcname = 'mail-archiver'")" ]; then
              query 'ALTER DATABASE "mail-archiver" SET TABLESPACE "mail-archiver"'
            fi
          '';
        };

        mail-archiver = {
          description = "Mail-Archiver";
          documentation = [ "https://github.com/s1t5/mail-archiver/tree/main/doc" ];
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          # It keeps running without its tables if the database is not there yet.
          requires = lib.optional database.createLocally "postgresql.target";
          after = [
            "network-online.target"
          ]
          ++ lib.optional database.createLocally "postgresql.target";
          unitConfig.RequiresMountsFor = [ dataDir ];

          # The working directory is where it looks for its settings and web assets,
          # and also where it writes to.
          preStart = ''
            ln -sfn ${config.services.mail-archiver.package}/lib/mail-archiver/{appsettings.json,wwwroot} .
            ln -sfn ${settingsFormat.generate "appsettings.Production.json" settings} appsettings.Production.json
          '';

          serviceConfig = {
            ExecStart = lib.getExe config.services.mail-archiver.package;
            EnvironmentFile = config.services.mail-archiver.environmentFile;
            Restart = "on-failure";
            RestartSec = 5;

            User = "mail-archiver";
            Group = "mail-archiver";
            WorkingDirectory = dataDir;
            ReadWritePaths = [ dataDir ];
            UMask = "0077";

            # No MemoryDenyWriteExecute: .NET compiles at run time.
            CapabilityBoundingSet = "";
            LockPersonality = true;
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
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf config.services.mail-archiver.openFirewall [
      config.services.mail-archiver.port
    ];

    users.users.mail-archiver = {
      isSystemUser = true;
      group = "mail-archiver";
      home = dataDir;
    };
    users.groups.mail-archiver = { };
  };
}
