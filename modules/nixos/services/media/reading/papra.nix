{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.services.papra;
  # Its own hostname: Papra cannot live under a path like paperless's
  # services.<domain>/paperless. The client is built with a fixed base of /
  # (papra-hq/papra#1129, open as of 26.7.1).
  host = "papra.${config.services.cloudflared.defaultDomain}";
  dataDir = "${config.services.media.dataDir}/papra";
  # The organization whose ingestion folder the document inbox feeds. Its id
  # (org_...) is in the URL once it exists; until then nothing is fed.
  inherit (cfg) inboxOrganization;

  # nixpkgs' tsx 4.23 leaves out its package.json, whose "imports" its loader
  # now needs, so papra-migrate-up (the unit's ExecStartPre) dies with
  # ERR_PACKAGE_IMPORT_NOT_DEFINED "#cjs-loader". Fixed on master by
  # NixOS/nixpkgs#604914; until that reaches nixos-unstable, swap in a
  # migrate-up run by a tsx that has it. Drops out by itself once it does.
  papraPackage =
    let
      inherit (pkgs.unstable) papra tsx;
      tsxFixed = (tsx.override { nodejs-slim_24 = pkgs.unstable.nodejs-slim_26; }).overrideAttrs (old: {
        postInstall = (old.postInstall or "") + "cp package.json $out/lib/tsx/\n";
      });
    in
    if lib.hasInfix "package.json}" tsx.installPhase then
      papra
    else
      pkgs.symlinkJoin {
        inherit (papra) name meta;
        paths = [ papra ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          rm $out/bin/papra-migrate-up
          makeWrapper ${lib.getExe tsxFixed} $out/bin/papra-migrate-up \
            --add-flags ${papra}/lib/src/scripts/migrate-up.script.ts
        '';
      };
in
{
  options.services.papra.databaseBackup = {
    directory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Where a consistent copy of Papra's SQLite database (db.sqlite) is
        written nightly. Together with the document storage it is all a
        restore needs. Null disables it.
      '';
    };
    onCalendar = lib.mkOption {
      type = lib.types.str;
      default = "01:45";
      description = "When to copy it; see systemd.time(7).";
    };
  };

  options.services.papra.inboxOrganization = lib.mkOption {
    type = lib.types.nullOr (lib.types.strMatching "org_[A-Za-z0-9]+");
    default = null;
    example = "org_a1b2c3d4e5f6g7h8i9j0k1l2";
    description = ''
      Papra organization that receives what lands in services.document-inbox.
      Papra watches one folder per organization, named after its id, below
      INGESTION_FOLDER_ROOT_PATH.
    '';
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        services = {
          papra = {
            package = lib.mkDefault papraPackage;
            environment = {
              APP_BASE_URL = "https://${host}";
              # Reached only through the tunnel below.
              SERVER_HOSTNAME = "127.0.0.1";
              AUTH_IP_ADDRESS_HEADERS = "cf-connecting-ip";
              # SQLite on the appdata dataset, snapshotted before each upgrade; the
              # module adds its directory to ReadWritePaths.
              DATABASE_URL = "file:${dataDir}/db.sqlite";

              # Sign-in is Pocket ID's alone (as for mealie), so nobody can sign up
              # with an email address on the public host. Registration stays on:
              # it is what creates the account on a first Pocket ID login, and
              # Pocket ID decides who that can be. The first account is the admin.
              AUTH_PROVIDERS_EMAIL_IS_ENABLED = false;
              AUTH_IS_REGISTRATION_ENABLED = true;

              INGESTION_FOLDER_IS_ENABLED = true;
              # Same languages as paperless. The tesseract CLI on the unit's PATH
              # is used over tesseract.js, which would fetch them from a CDN.
              DOCUMENTS_OCR_LANGUAGES = "deu,eng,bos";
              # Cloudflare's own cap on request bodies; the default is 25 MiB.
              DOCUMENT_STORAGE_MAX_UPLOAD_SIZE = 100 * 1024 * 1024;

              # Auto-tagging through the shared model (llm.default). Papra's
              # OpenAI-compatible adapters only differ in their env prefix, so
              # "openai" serves any such endpoint. Splash wants no key, but the
              # client sends one, so any non-empty string does. Each organization
              # still opts in under its settings.
              AI_IS_ENABLED = true;
              OPENAI_BASE_URL = config.llm.default.url;
              OPENAI_API_KEY = "none";
              AI_DEFAULT_MODEL = "openai://${config.llm.default.model}";
            };
            environmentFiles = [ config.sops.templates."papra.env".path ];
          };

          document-inbox.targets.papra = {
            enable = inboxOrganization != null;
            path = "${cfg.environment.INGESTION_FOLDER_ROOT_PATH}/${toString inboxOrganization}";
            inherit (cfg) user group;
          };

          cloudflared.tunnels.${config.networking.hostName}.ingress =
            lib.mkIf config.services.cloudflared.enable
              [
                {
                  hostname = host;
                  service = "http://localhost:${toString cfg.environment.PORT}";
                }
              ];
        };

        systemd.services.papra = {
          # paperless's build, so this costs nothing extra in the closure.
          path = [ pkgs.unstable.tesseract ];
          unitConfig.RequiresMountsFor = [
            dataDir
            cfg.environment.DOCUMENT_STORAGE_FILESYSTEM_ROOT
            cfg.environment.INGESTION_FOLDER_ROOT_PATH
          ];
        };
        # The database's directory; the module creates the document and
        # ingestion roots itself.
        systemd.tmpfiles.settings."10-papra-data".${dataDir}.d = {
          inherit (cfg) user group;
          mode = "0700";
        };

        sops = {
          secrets = {
            "services/papra/auth-secret" = { };
            "services/papra/client-id" = { };
            "services/papra/client-secret" = { };
          };
          # Single quotes: systemd's EnvironmentFile would otherwise treat the
          # JSON's double quotes as quoting and drop them.
          templates."papra.env" = {
            restartUnits = [ "papra.service" ];
            content = ''
              AUTH_SECRET=${config.sops.placeholder."services/papra/auth-secret"}
              AUTH_PROVIDERS_CUSTOMS='${
                builtins.toJSON [
                  {
                    # The client's callback URL in Pocket ID is
                    # https://<host>/api/auth/oauth2/callback/pocket-id
                    providerId = "pocket-id";
                    providerName = "Pocket ID";
                    type = "oidc";
                    discoveryUrl = "https://id.arnaut.me/.well-known/openid-configuration";
                    clientId = config.sops.placeholder."services/papra/client-id";
                    clientSecret = config.sops.placeholder."services/papra/client-secret";
                    scopes = [
                      "openid"
                      "profile"
                      "email"
                    ];
                    pkce = true;
                  }
                ]
              }'
            '';
          };
        };
      }

      # `sudo paperless-to-papra --help`: copies documents from paperless's
      # nightly export into the inbox organization, keeping their metadata.
      (lib.mkIf (inboxOrganization != null && config.services.paperless.exporter.enable) (
        let
          script = pkgs.writers.writePython3Bin "paperless-to-papra-unwrapped" {
            flakeIgnore = [
              "E501"
              "W503"
            ];
          } (builtins.readFile ./paperless-to-papra.py);
        in
        {
          environment.systemPackages = [
            (pkgs.writeShellScriptBin "paperless-to-papra" ''
              : "''${PAPERLESS_EXPORT_DIR:=${config.services.paperless.exporter.directory}}"
              : "''${PAPRA_URL:=http://127.0.0.1:${toString cfg.environment.PORT}}"
              : "''${PAPRA_ORGANIZATION:=${inboxOrganization}}"
              export PAPERLESS_EXPORT_DIR PAPRA_URL PAPRA_ORGANIZATION
              exec ${lib.getExe script} "$@"
            '')
          ];
        }
      ))

      (lib.mkIf (cfg.databaseBackup.directory != null) (
        let
          inherit (cfg.databaseBackup) directory;
          db = lib.removePrefix "file:" cfg.environment.DATABASE_URL;
        in
        {
          assertions = [
            {
              assertion = lib.hasPrefix "file:/" cfg.environment.DATABASE_URL;
              message = "services.papra.databaseBackup needs a local SQLite DATABASE_URL (file:/...).";
            }
          ];

          systemd.tmpfiles.settings."10-papra-backup".${directory}.d = {
            inherit (cfg) user group;
            mode = "0700";
          };

          # SQLite's online backup, safe while papra writes; a copy that fails its
          # integrity check never replaces the last good one.
          systemd.services.papra-db-backup = {
            description = "Copy Papra's database to ${directory}";
            startAt = cfg.databaseBackup.onCalendar;
            path = [ pkgs.sqlite ];
            unitConfig.RequiresMountsFor = [
              (dirOf db)
              directory
            ];
            serviceConfig = {
              Type = "oneshot";
              User = cfg.user;
              Group = cfg.group;
              UMask = "0077";
              ProtectSystem = "strict";
              # The source's directory too: reading a WAL database touches -shm.
              ReadWritePaths = [
                (dirOf db)
                directory
              ];
              ProtectHome = true;
              PrivateTmp = true;
              PrivateNetwork = true;
              NoNewPrivileges = true;
            };
            script = ''
              tmp=${directory}/db.sqlite.tmp
              rm -f "$tmp"
              sqlite3 ${db} ".backup '$tmp'"
              [ "$(sqlite3 "$tmp" 'PRAGMA integrity_check')" = ok ]
              mv -f "$tmp" ${directory}/db.sqlite
            '';
          };
        }
      ))
    ]
  );
}
