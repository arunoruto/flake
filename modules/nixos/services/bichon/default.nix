{
  config,
  lib,
  pkgs,
  ...
}:
{
  # module.nix is meant for nixpkgs; everything about this network is here.
  imports = [ ./module.nix ];

  config = lib.mkIf config.services.bichon.enable {
    services.bichon = {
      # 2.4.5 stopped storing API tokens in plain text; stable is older.
      package = lib.mkDefault pkgs.unstable.bichon;
      environment.BICHON_ROOT_DIR = lib.mkIf config.services.media.enable "${config.services.media.dataDir}/bichon";
      encryptPasswordFile = config.sops.secrets."services/bichon/encrypt-password".path;
    };
    sops.secrets."services/bichon/encrypt-password" = { };
  };
}
