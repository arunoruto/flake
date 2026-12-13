# DRAFT for the reinstall, not imported anywhere. See ./MIGRATION.md.
#
# disko owns only the eMMC: ESP plus btrfs with zstd, like mayuri. The NVMe
# raidz2 pool `flash` stays outside disko, because disko's format step would
# `zpool create` over it. Here the pool is only imported and mounted. Its
# datasets have mountpoint=legacy, so NixOS mounts them as systemd units and
# `RequiresMountsFor` orders the services behind them.
{ inputs, lib, ... }:
let
  datasets = [
    "appdata"
    "books"
    "documents"
    "downloads"
    "games"
    "homeassistant"
    "music"
    "photos"
  ];
in
{
  imports = [ inputs.disko.nixosModules.disko ];

  disko.devices.disk.emmc = {
    # by-id, so a USB stick in the box during install cannot be mistaken for it.
    device = lib.mkDefault "/dev/disk/by-id/mmc-DV4064_0xd2826932";
    type = "disk";
    content = {
      type = "gpt";
      partitions = {
        esp = {
          size = "512M";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [
              "fmask=0022"
              "dmask=0022"
            ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            subvolumes = {
              "@root" = {
                mountpoint = "/";
                mountOptions = [ "compress=zstd" ];
              };
              "@nix" = {
                mountpoint = "/nix";
                mountOptions = [
                  "compress=zstd"
                  "noatime"
                ];
              };
            };
          };
        };
      };
    };
  };

  fileSystems = {
    "/mnt/flash" = {
      device = "flash";
      fsType = "zfs";
    };
  }
  // lib.genAttrs' datasets (
    ds:
    lib.nameValuePair "/mnt/flash/${ds}" {
      device = "flash/${ds}";
      fsType = "zfs";
    }
  );
}
