{
  config,
  lib,
  pkgs,
  ...
}:
{
  users.primaryUser = "mirza";

  system.tags = [ "server" ];

  networking = {
    networkmanager = {
      enable = true;
      wifi.powersave = false;
    };
  };

  services = {
    hardware.argonone.enable = true;
    tailscale.enable = true;
  };

  hardware = {
    raspberry-pi."4".apply-overlays-dtmerge.enable = true;
    deviceTree = {
      enable = true;
      # The GPU (V3D) and its display driver, instead of the firmware's
      # plain framebuffer. Full KMS rather than nixos-hardware's fkms-3d:
      # that one now needs the firmware partition (config.txt) managed by
      # NixOS and the firmware's device tree, which would drop the Argon One
      # overlays this generation's device tree carries.
      overlays = [
        {
          name = "vc4-kms-v3d-pi4";
          dtboFile = "${config.boot.kernelPackages.kernel}/dtbs/overlays/vc4-kms-v3d-pi4.dtbo";
          # The profile's filter also takes the Compute Module trees, and
          # this overlay does not apply to cm4-io (no `fb` symbol).
          filter = "bcm2711-rpi-4*.dtb";
        }
      ];
    };
  };

  # Retro games on the attached screen: no Steam here (the Pi 4's CPU lacks
  # the LSE atomics Valve's ARM64 client needs), so it boots into RetroArch.
  # The unfree cores are the fast ones on ARM.
  steamix.emulation = {
    enable = true;
    kiosk.enable = true;
    retroarch.cores = with pkgs.libretro; [
      nestopia
      snes9x
      genesis-plus-gx
      mgba
      pcsx-rearmed
    ];
  };
  # console.enable = false;
  environment.systemPackages = with pkgs; [
    # helix
    # btop
    # git
    # tmux

    libraspberrypi
    raspberrypi-eeprom
  ];
  system.stateVersion = "25.05";
}
