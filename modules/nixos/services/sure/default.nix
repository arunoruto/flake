{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Offered by services.tailscale.servePorts, which the host sets.
  domain = "${config.networking.hostName}.${config.services.tailscale.tailnet}.ts.net:${toString config.services.sure.port}";
in
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  config = lib.mkIf config.services.sure.enable {
    services.sure = {
      # The same build as `nix build .#sure`, which its test covers.
      package = lib.mkDefault pkgs.unstable.sure;
      port = lib.mkDefault 3011; # 3000 is yuvomi's
      environment = {
        APP_DOMAIN = domain;
        # Tailscale does the TLS. Leave RAILS_FORCE_SSL off: it sends HSTS, and
        # browsers then refuse every plain-HTTP service on this host name.
        RAILS_ASSUME_SSL = "true";
        # Pocket ID only. Its first user becomes the administrator.
        OIDC_ISSUER = "https://id.arnaut.me";
        OIDC_REDIRECT_URI = "https://${domain}/auth/openid_connect/callback";
        OIDC_BUTTON_LABEL = "Pocket ID";
        AUTH_LOCAL_LOGIN_ENABLED = "false";
        ONBOARDING_STATE = "closed"; # no sign-up with a password
      };
      environmentFiles = [ config.sops.templates."sure.env".path ];
    };

    sops = {
      secrets = {
        "services/sure/client-id" = { };
        "services/sure/client-secret" = { };
      };
      templates."sure.env" = {
        content = ''
          OIDC_CLIENT_ID=${config.sops.placeholder."services/sure/client-id"}
          OIDC_CLIENT_SECRET=${config.sops.placeholder."services/sure/client-secret"}
        '';
        restartUnits = [
          "sure-web.service"
          "sure-worker.service"
        ];
      };
    };
  };
}
