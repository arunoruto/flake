{ config, lib, ... }:
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  options.services.yuvomi.publicHost = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "family.example.com";
    description = ''
      Host name to publish Yuvomi under, through the cloudflared tunnel and with
      Pocket ID as sign-in. The client's callback URL is
      `https://<publicHost>/api/v1/auth/oidc/callback`. Create the first account
      before setting this: until then, anyone can claim it at `/setup`.
    '';
  };

  config = lib.mkIf config.services.yuvomi.enable (
    lib.mkMerge [
      {
        services.yuvomi = {
          dataDir = lib.mkIf config.services.media.enable "${config.services.media.dataDir}/yuvomi";
          # Not generated next to the database, where every snapshot and copy
          # of it would carry the key along.
          secretFiles.DB_ENCRYPTION_KEY = config.sops.secrets."services/yuvomi/db-encryption-key".path;
        };
        sops.secrets."services/yuvomi/db-encryption-key" = { };
      }

      (lib.mkIf (config.services.yuvomi.publicHost != null) {
        services.yuvomi = {
          settings = {
            BASE_URL = "https://${config.services.yuvomi.publicHost}";
            SESSION_SECURE = true;
            OIDC_ISSUER = "https://id.arnaut.me";
            OIDC_REDIRECT_URI = "https://${config.services.yuvomi.publicHost}/api/v1/auth/oidc/callback";
            # Only takes effect once an admin account is linked to Pocket ID.
            AUTH_ALLOW_PASSWORD_LOGIN = false;
          };
          secretFiles.OIDC_CLIENT_SECRET = config.sops.secrets."services/yuvomi/client-secret".path;
        };
        sops.secrets = {
          "services/yuvomi/client-id" = { };
          "services/yuvomi/client-secret".restartUnits = [ "yuvomi.service" ];
        };
        # Yuvomi has no OIDC_CLIENT_ID_FILE.
        sops.templates."yuvomi.env" = {
          content = "OIDC_CLIENT_ID=${config.sops.placeholder."services/yuvomi/client-id"}";
          restartUnits = [ "yuvomi.service" ];
        };
        systemd.services.yuvomi.serviceConfig.EnvironmentFile = config.sops.templates."yuvomi.env".path;

        services.cloudflared.tunnels.${config.networking.hostName}.ingress =
          lib.mkIf config.services.cloudflared.enable
            [
              {
                hostname = config.services.yuvomi.publicHost;
                service = "http://localhost:${toString config.services.yuvomi.settings.PORT}";
              }
            ];
      })
    ]
  );
}
