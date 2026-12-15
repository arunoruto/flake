{
  config,
  pkgs,
  lib,
  ...
}:
{
  users.primaryUser = "mirza";

  # Pulls sado's immich library and documents nightly; see pull-backups.nix.
  backups = {
    photos.target.enable = true;
    documents.target.enable = true;
  };

  system.tags = [
    "nas"
    "server"
  ];

  hosts = {
    amd = {
      enable = true;
      gpu.enable = true;
    };
    # nvidia.enable = true;
    zfs.enable = true;
  };
  systemd.services.zfs-mount.enable = false;
  networking.hostId = "7923f829";

  services = {
    tailscale = {
      # The lab LAN kuchiki sits on: 129.217.143.128-.191, gateway .190.
      advertiseRoutes = [ "129.217.143.128/26" ];
      tsidp = {
        enable = false;
        port = 41443;
        localPort = 41080;
      };
    };
    cloudflared = {
      enable = true;
      defaultDomain = "arnaut.me";
    };
    # immich = {
    #   enable = true;
    #   # dataDir = "/mnt/flash/appdata/paperless";
    #   # environment.UPLOAD_LOCATION = "/mnt/flash/photos";
    #   mediaLocation = "/mnt/flash/photos";
    # };
    # paperless = {
    #   enable = true;
    #   dataDir = "/mnt/flash/appdata/paperless";
    #   mediaDir = "/mnt/flash/documents";
    # };
    scrutiny.collector = {
      enable = false;
      settings.api.endpoint = "https://scrutiny.bv.e-technik.tu-dortmund.de";
    };
    traefik.enable = true;
    homepage-dashboard.enable = true;
    bazarr = {
      # bazarr only logs what a subtitle sync is doing at DEBUG level.
      environment.DYNACONF_GENERAL__DEBUG = false;
      # Our fork, to try its alass sync engine on real data. It runs upstream's
      # development branch, past the release's database schema; going back to
      # pkgs.bazarr means restoring the data from before the switch.
      # On unstable's bazarr, like the stock service: the host's older recipe
      # unpacks a release zip with the UI prebuilt, and a git checkout has none.
      package = pkgs.bazarr-fork.override { inherit (pkgs.unstable) bazarr; };
    };
    media = {
      enable = true;
      services = true;
      dataDir = "/mnt/storage/appdata";
      libraryDirs = [
        "/mnt/storage/media/movies"
        "/mnt/storage/media/shows"
        "/mnt/storage/media/music"
        "/mnt/storage/media/books"
      ];
      openFirewall = true;
    };
    syncthing.enable = true;
    # hddfancontrol = {
    #   enable = false;
    #   disks = [
    #     "/dev/sda"
    #     "/dev/sdb"
    #   ];
    #   pwmPaths = [
    #     "/sys/class/hwmon/hwmon2/pwm1"
    #   ];
    # };
    beszel.agent = {
      enable = true;
      package = pkgs.unstable.beszel;
      environment = {
        LOG_LEVEL = "info";
        KEY_FILE = config.sops.secrets."tokens/beszel-marvin".path;
        EXTRA_FILESYSTEMS = lib.strings.concatStringsSep "," [
          "/mnt/storage"
          "/mnt/storage/media"
        ];
        GPU_COLLECTOR = "amd_sysfs";
      };
      smartmon = {
        enable = true;
        # Whole devices, not partitions: smartctl reads SMART from the disk, and
        # for NVMe from the controller. Listing any device turns DeviceAllow into
        # an allow-list, which is what exercises the /dev/zfs entry.
        deviceAllow = [
          "/dev/sda"
          "/dev/sdb"
          "/dev/sdc"
          "/dev/nvme0"
          "/dev/nvme1"
        ];
      };
      openFirewall = true;
    };
    samba.directories = {
      media = {
        path = "/mnt/storage/media";
      };
      downloads = {
        path = "/mnt/storage/downloads";
      };
      appdata = {
        path = "/mnt/storage/appdata";
      };
    };
    harmonia = {
      cache.enable = true;
      openFirewall = true;
    };
    # stump.enable = true;
    samba.disableShares = [
      "appdata"
      "downloads"
    ];
  };

  sops.secrets."tokens/beszel-marvin".mode = "0444";
}
