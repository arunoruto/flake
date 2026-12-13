{ lib, config, ... }:
{
  imports = [
    ./kanata.nix
    ./keyboard.nix
    ./keyd.nix
    ./mouse.nix
  ];

  services.kanata.enable = lib.mkDefault false;
  # Remaps physical keyboards; servers are reached over SSH.
  services.keyd.enable = lib.mkDefault (!config.lib.tags.hasTag "server");
}
