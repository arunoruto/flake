{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.freereps;
  inherit (config.services.tailscale) tailnet;
in
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  config = lib.mkIf cfg.enable {
    services.freereps = {
      # The same build as `nix build .#freereps`, which its test covers.
      package = lib.mkDefault pkgs.unstable.freereps;
      settings = {
        # The usual 8080 is taken.
        server.port = lib.mkDefault 8070;
        # Offered by services.tailscale.servePorts, which the host sets. Its own
        # Tailscale machine (settings.tailscale) would need one more login.
        auth = {
          base_url = "https://${config.networking.hostName}.${tailnet}.ts.net:${toString cfg.settings.server.port}";
          methods = lib.mkDefault [ "oidc" ];
          # Nobody else gets an account (accounts.policy).
          initial_admin = config.sops.placeholder."services/freereps/admin-email";
          oidc = {
            issuer = "https://id.arnaut.me";
            client_id = config.sops.placeholder."services/freereps/client-id";
            display_name = "Pocket ID";
          };
          # tailscaled, which passes on the address of the real client.
          trusted_proxies = [ "127.0.0.1" ];
        };
      };
      configFile = config.sops.templates."freereps.yaml".path;
      environmentFile = config.sops.templates."freereps.env".path;
    };

    sops = {
      secrets = {
        "services/freereps/admin-email" = { };
        "services/freereps/client-id" = { };
        "services/freereps/client-secret" = { };
      };
      templates = {
        # JSON is YAML too.
        "freereps.yaml" = {
          content = builtins.toJSON cfg.settings;
          owner = "freereps";
          restartUnits = [ "freereps.service" ];
        };
        "freereps.env" = {
          content = "FREEREPS_OIDC_CLIENT_SECRET=${
            config.sops.placeholder."services/freereps/client-secret"
          }";
          restartUnits = [ "freereps.service" ];
        };
      };
    };

    # Dumped nightly and before every auto-upgrade (system/upgrade.nix).
    services.postgresqlBackup = lib.mkIf cfg.database.createLocally {
      enable = true;
      databases = [ cfg.settings.database.name ];
    };
  };
}
