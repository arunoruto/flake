{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.sure;
  app = "${cfg.package}/share/sure";
  stateDir = "/var/lib/sure"; # baked into the package's tmp/log/storage links

  environment = {
    RAILS_ENV = "production";
    SELF_HOSTED = "true";
    BINDING = cfg.host;
    PORT = toString cfg.port;
    # Plain HTTP by default; behind a TLS-terminating proxy set
    # RAILS_ASSUME_SSL = "true" so cookies are marked secure.
    RAILS_FORCE_SSL = "false";
    RAILS_ASSUME_SSL = "false";
    # Otherwise it reports its use to upstream's analytics (PostHog) every day,
    # with the IP address of the browser.
    POSTHOG_FEEDBACK_ENABLED = "false";
    # Prices of shares and currencies. Upstream's default needs an API key.
    EXCHANGE_RATE_PROVIDER = "yahoo_finance";
    SECURITIES_PROVIDER = "yahoo_finance";
    LD_PRELOAD = "${pkgs.jemalloc}/lib/libjemalloc.so"; # as upstream's image
  }
  // lib.optionalAttrs cfg.database.createLocally {
    DB_HOST = "/run/postgresql";
    POSTGRES_USER = "sure";
    POSTGRES_DB = "sure";
  }
  // lib.optionalAttrs cfg.redis.createLocally {
    REDIS_URL = "unix://${config.services.redis.servers.sure.unixSocket}";
  }
  // cfg.environment;

  # Shared by all units: same user, env, state dir and working directory.
  common = {
    inherit environment;
    path = [ pkgs.poppler-utils ]; # pdftoppm, for PDF statement imports
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      User = "sure";
      Group = "sure";
      WorkingDirectory = app;
      StateDirectory = [
        "sure"
        "sure/log"
        "sure/storage"
        "sure/tmp"
      ];
      StateDirectoryMode = "0700";
      # Generated secrets first so the user's files can override them.
      EnvironmentFile = [ "-${stateDir}/secrets.env" ] ++ cfg.environmentFiles;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
    };
  };

  # SECRET_KEY_BASE plus explicit Active Record encryption keys: without the
  # latter Sure stores provider credentials (Trade Republic session, Enable
  # Banking certificate, ...) unencrypted. Losing this file makes those
  # credentials unreadable, so back it up with the database.
  generateSecrets = pkgs.writeShellScript "sure-generate-secrets" ''
    set -eu
    f=${stateDir}/secrets.env
    [ -e "$f" ] && exit 0
    umask 077
    rand() { ${lib.getExe pkgs.openssl} rand -hex "$1"; }
    cat > "$f.tmp" <<EOF
    SECRET_KEY_BASE=$(rand 64)
    ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=$(rand 32)
    ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=$(rand 32)
    ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=$(rand 32)
    EOF
    mv "$f.tmp" "$f"
  '';

  dbUnits =
    lib.optional cfg.database.createLocally "postgresql.target"
    ++ lib.optional cfg.redis.createLocally "redis-sure.service";
in
{
  options.services.sure = {
    enable = lib.mkEnableOption "Sure, a self-hosted personal finance app";

    package = lib.mkPackageOption pkgs "sure" { };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "::";
      description = "Address the web server binds to (`BINDING`).";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Port the web server listens on.";
    };

    openFirewall = lib.mkEnableOption "opening {option}`services.sure.port` in the firewall";

    database.createLocally = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Create a local PostgreSQL database and role `sure`, reached over the
        Unix socket with peer authentication. Disable to point
        `DB_HOST`/`POSTGRES_*` at another server via
        {option}`services.sure.environment`.
      '';
    };

    redis.createLocally = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run a dedicated Redis instance on a Unix socket. Disable to set
        `REDIS_URL` yourself.
      '';
    };

    backup.directory = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/mnt/backup/sure";
      description = ''
        Where to keep a nightly copy of the database, the uploaded files and the
        generated keys. Each run replaces the last one, so let something else
        keep older versions, such as file system snapshots. Whoever can read it
        can read the finances and use the bank connections.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        APP_DOMAIN = "finance.example.org";
        RAILS_ASSUME_SSL = "true";
        OPENAI_URI_BASE = "http://127.0.0.1:11434/v1";
        OPENAI_MODEL = "qwen3:8b";
      };
      description = ''
        Environment variables for all Sure services, overriding the module's
        defaults. Ends up world-readable in the Nix store; put secrets in
        {option}`services.sure.environmentFiles`. See upstream's
        `.env.example` for the available settings.
      '';
    };

    environmentFiles = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = [ "/run/secrets/sure.env" ];
      description = ''
        Environment files with secrets (SMTP password, API keys). They are
        read after the generated `${stateDir}/secrets.env`, so they may also
        supply `SECRET_KEY_BASE` and the `ACTIVE_RECORD_ENCRYPTION_*` keys.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      postgresql = lib.mkIf cfg.database.createLocally {
        enable = true;
        ensureDatabases = [ "sure" ];
        ensureUsers = [
          {
            name = "sure";
            ensureDBOwnership = true;
          }
        ];
      };

      # Also dumped before every automatic upgrade (system/upgrade.nix), as a new
      # version changes the database.
      postgresqlBackup = lib.mkIf cfg.database.createLocally {
        enable = true;
        databases = [ "sure" ];
      };

      redis.servers.sure = lib.mkIf cfg.redis.createLocally {
        enable = true;
        user = "sure";
        port = 0;
      };
    };

    systemd.services = {
      # Secrets and migrations; web and worker wait for it, and a package
      # update restarts it (and migrates) before them.
      sure-init = lib.recursiveUpdate common {
        description = "Sure secrets and database migrations";
        requires = dbUnits;
        after = common.after ++ dbUnits;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStartPre = generateSecrets;
          ExecStart = "${app}/bin/rails db:prepare";
        };
      };

      sure-web = lib.recursiveUpdate common {
        description = "Sure web server";
        wantedBy = [ "multi-user.target" ];
        requires = [ "sure-init.service" ] ++ dbUnits;
        after = common.after ++ [ "sure-init.service" ] ++ dbUnits;
        serviceConfig = {
          ExecStart = "${app}/bin/rails server";
          Restart = "on-failure";
        };
      };

      sure-worker = lib.recursiveUpdate common {
        description = "Sure background worker (syncs, imports, AI jobs)";
        wantedBy = [ "multi-user.target" ];
        requires = [ "sure-init.service" ] ++ dbUnits;
        after = common.after ++ [ "sure-init.service" ] ++ dbUnits;
        serviceConfig = {
          ExecStart = "${cfg.package.gems}/bin/sidekiq";
          Restart = "on-failure";
        };
      };

      sure-backup = lib.mkIf (cfg.backup.directory != null) {
        description = "Copy Sure's database, files and keys";
        startAt = "*-*-* 01:45:00";
        requires = dbUnits;
        after = dbUnits;
        unitConfig.RequiresMountsFor = [ cfg.backup.directory ];
        path = [
          config.services.postgresql.package
          pkgs.rsync
        ];
        inherit environment;
        serviceConfig = {
          Type = "oneshot";
          User = "sure";
          Group = "sure";
          UMask = "0077";
          # As for the other units, for a database with a password.
          EnvironmentFile = [ "-${stateDir}/secrets.env" ] ++ cfg.environmentFiles;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          ReadWritePaths = [ cfg.backup.directory ];
        };
        script = ''
          cd ${lib.escapeShellArg cfg.backup.directory}
          PGPASSWORD=''${POSTGRES_PASSWORD:-} pg_dump --format=custom --no-owner \
            --host="''${DB_HOST:-127.0.0.1}" --port="''${DB_PORT:-5432}" \
            --username="$POSTGRES_USER" --file=sure.dump.tmp "$POSTGRES_DB"
          mv sure.dump.tmp sure.dump
          rsync --archive --delete ${stateDir}/storage/ storage/
          install -m 0600 ${stateDir}/secrets.env secrets.env
        '';
      };
    };

    systemd.tmpfiles.settings = lib.mkIf (cfg.backup.directory != null) {
      sure-backup.${cfg.backup.directory}.d = {
        user = "sure";
        group = "sure";
        mode = "0700";
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];

    users.users.sure = {
      isSystemUser = true;
      group = "sure";
      home = stateDir;
    };
    users.groups.sure = { };
  };
}
