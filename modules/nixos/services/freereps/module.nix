{
  config,
  lib,
  pkgs,
  ...
}:
let
  settingsFormat = pkgs.formats.yaml { };
  cfg = config.services.freereps;
  inherit (cfg) configFile settings;
  stateDir = "/var/lib/freereps";

  # Runs in the same way as the service, so it finds the database in every setup.
  freereps-auth = pkgs.writeShellApplication {
    name = "freereps-auth";
    runtimeInputs = [ config.systemd.package ];
    text = ''
      if [ $# -eq 0 ]; then
        echo "usage: freereps-auth create-user|create-token ..." >&2
        exit 2
      fi
      command=$1
      shift
      exec systemd-run --quiet --collect --wait --pty --pipe \
        --uid=freereps --gid=freereps ${
          lib.optionalString (
            cfg.environmentFile != null
          ) "--property=EnvironmentFile=${lib.escapeShellArg cfg.environmentFile}"
        } \
        ${lib.getExe cfg.package} auth "$command" --config ${configFile} "$@"
    '';
  };

  hardening = {
    User = "freereps";
    Group = "freereps";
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
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
    ];
  };
in
{
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  options.services.freereps = {
    enable = lib.mkEnableOption "FreeReps, a server for Apple Health and training data";

    package = lib.mkPackageOption pkgs "freereps" { };

    openFirewall = lib.mkEnableOption "opening {option}`services.freereps.settings.server.port` in the firewall";

    database.createLocally = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to create a local PostgreSQL database and connect to it through
        its socket, without a password. Otherwise, set
        {option}`services.freereps.settings.database`, and
        `FREEREPS_DB_PASSWORD` in {option}`services.freereps.environmentFile`.
      '';
    };

    backup.directory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/mnt/storage/freereps-backup";
      description = ''
        Directory for a nightly dump of the local database, `freereps.dump`. It
        replaces the one of the night before. Restore it with
        `pg_restore --clean --if-exists --dbname freereps`.
      '';
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.externalPath;
      default = null;
      example = "/run/secrets/freereps.env";
      description = ''
        File with the secrets, as environment variables. They take precedence
        over {option}`services.freereps.settings`:

        - `FREEREPS_OIDC_CLIENT_SECRET`: for the login through an OIDC provider.
        - `FREEREPS_DB_PASSWORD`: for a database on another host.
        - `TS_AUTHKEY`: lets the server join a tailnet without the login link
          that it otherwise writes to its log.
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.path;
      default = settingsFormat.generate "freereps.yaml" (
        lib.filterAttrsRecursive (_: v: v != null) settings
      );
      defaultText = lib.literalMD "generated from {option}`services.freereps.settings`";
      description = ''
        Configuration file, for a tool that fills in values which should not be
        in the Nix store. The user `freereps` has to be able to read it, and it
        has to agree with {option}`services.freereps.settings`.
      '';
    };

    settings = lib.mkOption {
      type = lib.types.submodule {
        freeformType = settingsFormat.type;

        options = {
          server = {
            host = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
              example = "0.0.0.0";
              description = "IP address to listen on. Not used with `tailscale.enabled`.";
            };

            port = lib.mkOption {
              type = lib.types.port;
              default = 8080;
              description = ''
                Port of the web interface, the API and the MCP server, for plain
                HTTP. Not used with `tailscale.enabled`.
              '';
            };
          };

          database = {
            host = lib.mkOption {
              type = lib.types.str;
              default = "/run/postgresql";
              description = "Host of the database, or the directory of its Unix socket.";
            };

            port = lib.mkOption {
              type = lib.types.port;
              default = 5432;
              description = "Port of the database.";
            };

            name = lib.mkOption {
              type = lib.types.str;
              default = "freereps";
              description = "Name of the database.";
            };

            user = lib.mkOption {
              type = lib.types.str;
              default = "freereps";
              description = "User of the database.";
            };
          };

          tailscale = {
            enabled = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether to join a tailnet as a machine of its own. The server is
                then only reachable there, at port 443, and knows its users by
                their Tailscale login.
              '';
            };

            hostname = lib.mkOption {
              type = lib.types.str;
              default = "freereps";
              description = "Name of that machine.";
            };

            state_dir = lib.mkOption {
              type = lib.types.str;
              default = "${stateDir}/tailscale";
              description = "Directory for the keys of that machine.";
            };
          };

          auth = lib.mkOption {
            type = lib.types.nullOr settingsFormat.type;
            default = null;
            example = {
              base_url = "https://health.example.com";
              methods = [ "password" ];
              trusted_proxies = [ "127.0.0.1" ];
            };
            description = ''
              Login of the server itself, through an OIDC provider, passwords or
              both. `base_url` is the address that browsers use and has to be
              HTTPS. Create users with `freereps-auth create-user`.
            '';
          };

          ingest.session_timezone = lib.mkOption {
            type = lib.types.str;
            default = if config.time.timeZone == null then "Etc/UTC" else config.time.timeZone;
            defaultText = lib.literalExpression ''if config.time.timeZone == null then "Etc/UTC" else config.time.timeZone'';
            description = ''
              Time zone that decides to which day a night belongs, and that
              imported training sessions are read in. Importing the same file
              again after a change stores its sessions twice.
            '';
          };
        };
      };
      default = { };
      example = {
        auth = {
          base_url = "https://health.example.com";
          methods = [ "oidc" ];
          initial_admin = "me@example.com";
          oidc = {
            issuer = "https://id.example.com";
            client_id = "freereps";
          };
        };
      };
      description = ''
        Settings of the server, see
        [config.example.yaml](https://github.com/meltforce/FreeReps/blob/main/server/config.example.yaml).
        They end up in the Nix store, so secrets belong into
        {option}`services.freereps.environmentFile`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = settings.tailscale.enabled || settings.auth != null;
        message = ''
          services.freereps: anyone who reaches the server could read and change
          the health data. Set `settings.auth` or `settings.tailscale.enabled`.
        '';
      }
      {
        assertion = !(settings.database ? password) && !(settings.auth.oidc.client_secret or null != null);
        message = "services.freereps: `settings` is world-readable, move the secrets to `environmentFile`.";
      }
      {
        assertion =
          cfg.database.createLocally
          -> settings.database.user == "freereps" && settings.database.name == "freereps";
        message = "services.freereps: `database.createLocally` needs the user and the database to be called freereps.";
      }
      {
        assertion = cfg.backup.directory == null || cfg.database.createLocally;
        message = "services.freereps: `backup.directory` only works together with `database.createLocally`.";
      }
    ];

    environment.systemPackages = lib.mkIf (settings.auth != null) [ freereps-auth ];

    services = {
      freereps.settings.database.port = lib.mkIf cfg.database.createLocally config.services.postgresql.settings.port;

      postgresql = lib.mkIf cfg.database.createLocally {
        enable = true;
        ensureDatabases = [ "freereps" ];
        ensureUsers = [
          {
            name = "freereps";
            ensureDBOwnership = true;
          }
        ];
      };
    };

    systemd = {
      tmpfiles.settings."10-freereps" = lib.mkIf (cfg.backup.directory != null) {
        ${cfg.backup.directory}.d = {
          user = "freereps";
          group = "freereps";
          mode = "0700";
        };
      };

      services = {
        freereps = {
          description = "FreeReps";
          documentation = [ "https://github.com/meltforce/FreeReps" ];
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          requires = lib.optional cfg.database.createLocally "postgresql.target";
          after = [
            "network-online.target"
          ]
          ++ lib.optional cfg.database.createLocally "postgresql.target";

          serviceConfig = hardening // {
            ExecStart = "${lib.getExe cfg.package} -config ${configFile}";
            EnvironmentFile = lib.optional (cfg.environmentFile != null) cfg.environmentFile;
            Restart = "on-failure";
            RestartSec = 5;
            StateDirectory = "freereps";
            StateDirectoryMode = "0700";
            WorkingDirectory = stateDir;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_NETLINK"
              "AF_UNIX"
            ];
          };
        };

        freereps-backup = lib.mkIf (cfg.backup.directory != null) {
          description = "Dump of the FreeReps database";
          startAt = "01:50";
          requires = [ "postgresql.target" ];
          after = [ "postgresql.target" ];
          unitConfig.RequiresMountsFor = [ cfg.backup.directory ];
          path = [ config.services.postgresql.package ];
          environment = {
            PGHOST = settings.database.host;
            PGPORT = toString settings.database.port;
          };
          serviceConfig = hardening // {
            Type = "oneshot";
            ReadWritePaths = [ cfg.backup.directory ];
            PrivateNetwork = true;
            RestrictAddressFamilies = [ "AF_UNIX" ];
          };
          # A dump that failed does not replace the last good one.
          script = ''
            cd ${lib.escapeShellArg cfg.backup.directory}
            pg_dump --format=custom --file=freereps.dump.tmp freereps
            pg_restore --list freereps.dump.tmp > /dev/null
            mv -f freereps.dump.tmp freereps.dump
          '';
        };
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ settings.server.port ];

    users.users.freereps = {
      isSystemUser = true;
      group = "freereps";
      home = stateDir;
    };
    users.groups.freereps = { };
  };
}
