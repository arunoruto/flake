{ lib, ... }:
{
  imports = [
    ./fingerprint.nix
    ./rssh.nix
    ./secrets.nix
    ./tpm
    ./yubikey
  ];

  secrets.enable = lib.mkDefault true;
  security = {
    yubikey = {
      enable = lib.mkOptionDefault false;
      identifiers = { };
    };

    polkit.enable = true;
  };

  # environment.systemPackages = with pkgs; [
  #   clevis
  # ];
}
