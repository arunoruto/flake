{
  config,
  lib,
  ...
}:
{
  imports = [
    ./ai
    ./hardware
    ./home-assistant
    ./media
    ./nas
    ./network
    ./security
    ./tuning
    ./virtualization

    ./bichon
    ./freereps
    ./gatus.nix
    ./github-runner.nix
    ./harmonia.nix
    ./mail-archiver
    ./ssh.nix
    ./sure
    ./yuvomi
  ];

  services = {
    ai.enable = lib.mkDefault false;
    flatpak.enable = lib.mkDefault config.xdg.portal.enable;
    openssh.enable = lib.mkDefault true;
  };
}
