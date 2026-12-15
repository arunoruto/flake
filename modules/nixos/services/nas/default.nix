{
  config,
  lib,
  ...
}:
{
  imports = [
    ./document-inbox.nix
    ./drives.nix
    ./hd-idle.nix
    ./homepage.nix
    ./nfs.nix
    ./photo-backup.nix
    ./samba.nix

    ./scrutiny
  ];

  # NAS config follows the `nas` tag rather than a separate enable option.
  config = lib.mkIf (config.lib.tags.hasTag "nas") {
    services.samba.enable = lib.mkDefault true;
  };
}
