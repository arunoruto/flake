{
  config,
  lib,
  pkgs,
  ...
}:
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  config = lib.mkIf config.services.mail-archiver.enable {
    services.mail-archiver = {
      # The same build as `nix build .#mail-archiver`, which its test covers.
      package = lib.mkDefault pkgs.unstable.mail-archiver;
      # 5000 is Harmonia's.
      port = lib.mkDefault 5050;
      dataDir = lib.mkIf config.services.media.enable "${config.services.media.dataDir}/mail-archiver";
      database.directory = lib.mkIf config.services.media.enable "${config.services.media.dataDir}/mail-archiver-database";
      environmentFile = config.sops.templates."mail-archiver.env".path;
      settings = {
        Mcp.Enabled = true;
        # Hermes files mails in Paperless through it, see ../ai/hermes.
        Api.Enabled = true;
        # Gmail blocks IMAP for a day beyond 2500 MB, which the first
        # synchronization can reach.
        BandwidthTracking = {
          Enabled = true;
          DailyLimitMb = 2400;
        };
      };
    };

    sops = {
      secrets = {
        "services/mail-archiver/admin-password" = { };
        "services/mail-archiver/encryption-key" = { };
      };
      templates."mail-archiver.env" = {
        content = ''
          Authentication__Password=${config.sops.placeholder."services/mail-archiver/admin-password"}
          Security__CredentialEncryptionKey=${config.sops.placeholder."services/mail-archiver/encryption-key"}
        '';
        restartUnits = [ "mail-archiver.service" ];
      };
    };
  };
}
