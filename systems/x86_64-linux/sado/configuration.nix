{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
{
  imports = [ inputs.tapedeck.nixosModules.default ];

  users = {
    primaryUser = "mirza";
    users = {
      # td/td tui from the shell use the daemon's DB and socket.
      ${config.users.primaryUser}.extraGroups = [ "tapedeck" ];
      # SMB-only account for Home Assistant's backups; see services.samba below.
      homeassistant = {
        isSystemUser = true;
        group = "homeassistant";
      };
    };
    groups.homeassistant = { };
  };

  nix = {
    settings = {
      # 2 x 2 fills the four cores; memory, not CPU, is the limit here.
      max-jobs = 2;
      cores = 2;
      # cores/max-jobs only govern *builds*. A switch that is mostly cache hits
      # spends its time decompressing NARs instead, and the defaults (16 and 25)
      # oversubscribe the four cores.
      max-substitution-jobs = 4;
      http-connections = 8;
    };
    # cores= is advisory: it sets $NIX_BUILD_CORES, but nproc inside the sandbox
    # still reports 4, so ninja/cargo/go builds ignore it. These two propagate to
    # the build processes and make them yield to anything interactive.
    daemonCPUSchedPolicy = "idle";
    daemonIOSchedClass = "idle";
  };

  # Builders are forked from the daemon, so they land in this unit's cgroup. With
  # 11 GiB, a quarter of it held by services, a large build used to freeze the
  # whole box rather than fail. Above MemoryHigh the kernel reclaims from the
  # builds first; past MemoryMax it OOM-kills inside this cgroup only, so a
  # too-big build fails and the services keep running.
  systemd = {
    tmpfiles.settings = {
      # The homeassistant share forces that user, so it has to own the dataset root.
      homeassistant."/mnt/flash/homeassistant".d = {
        user = "homeassistant";
        group = "homeassistant";
        mode = "0750";
      };
      # flash/documents holds one folder per document manager, their
      # consume folders and the inbox that feeds them. Its root used to be
      # paperless's media dir, and so paperless's.
      documents = {
        "/mnt/flash/documents".d = {
          user = "root";
          group = "root";
          mode = "0755";
        };
        "/mnt/flash/documents/consume".d = {
          user = "root";
          group = "root";
          mode = "0755";
        };
        "/mnt/flash/documents/backups".d = {
          user = "root";
          group = "root";
          mode = "0755";
        };
      };
    };
    services = {
      nix-daemon.serviceConfig = {
        MemoryHigh = "5G";
        MemoryMax = "6G";
        MemorySwapMax = "2G";
      };
      # Face/CLIP models load into this one process and peak during the first
      # library scan; keep a runaway inside its own cgroup.
      immich-machine-learning.serviceConfig.MemoryMax = "3G";
      # They start at about 350 MB each; large imports take more.
      sure-web.serviceConfig.MemoryMax = "1G";
      sure-worker.serviceConfig.MemoryMax = "1G";
      zfs-mount.enable = false;
    };
    # See the zramSwap note below.
    oomd.enableUserSlices = true;
  };

  # Memory exhaustion here never reached the kernel OOM killer: with no swap the
  # box thrashed page cache and hung until power-cycled (2026-10-10, a parallel
  # all-host evaluation). zram gives reclaim somewhere to go, and oomd -- which
  # was running but watching no slice -- now kills the worst offender in a user
  # session (where evaluations run) after sustained memory pressure.
  zramSwap.enable = true;

  # Off-site copies of immich's library and of the documents (with their
  # nightly dumps in flash/documents/backups), pulled by kuchiki and
  # lil-nas-x; see pull-backups.nix.
  backups = {
    photos.source.enable = true;
    documents.source.enable = true;
  };
  # App state on the pool (mealie, paperless, romm, ...), snapshotted before
  # every auto-upgrade.
  # flash/documents too: a paperless or papra migration can rename files there.
  system.autoUpgrade.backup.zfsDatasets = [
    "flash/appdata"
    "flash/documents"
  ];

  system.tags = [
    "nas"
    "server"
  ];

  # colmena.deployment.buildOnTarget = true;
  hosts = {
    intel = {
      enable = true;
      # VA-API/QSV drivers for immich's and Plex's video transcoding.
      gpu.enable = true;
    };
    zfs.enable = true;
  };
  networking = {
    hostId = "b9b3aa87";
    bridges.br0 = {
      interfaces = [
        "enp1s0"
        "enp2s0"
      ];
      rstp = true;
    };
    firewall = {
      trustedInterfaces = [ "br0" ];
      # tapedeck's API (Subsonic apps, td remote). Avahi publishes wlo1's
      # address for sado.local too, and wlo1 isn't trusted: phones resolving
      # to it timed out. Same LAN as br0, so nothing new is exposed.
      allowedTCPPorts = [
        1984 # go2rtc
        8687 # tapedeck
      ];
    };
    interfaces = {
      br0.useDHCP = true;
    }
    // lib.genAttrs config.networking.bridges.br0.interfaces (name: {
      useDHCP = false;
    });
    networkmanager = {
      unmanaged = map (name: "interface-name:${name}") config.networking.bridges.br0.interfaces;
      # A USB-gadget pwnagotchi hands out DHCP naming itself the gateway (it wants
      # the host's uplink, it has none), and NetworkManager's ethernet metric of 100
      # beat br0: every IPv4 connection went into the Pi and died. Keep its routes
      # last so it only carries its own /28.
      settings."connection-usb-gadget-lowprio" = {
        match-device = "driver:cdc_ether";
        "ipv4.route-metric" = 3000;
        "ipv6.route-metric" = 3000;
      };
    };
  };

  # Wired only: keep the wifi and bluetooth radios off.
  hardware.bluetooth.enable = false;
  boot.blacklistedKernelModules = [
    "iwlwifi"
    "btusb"
  ];

  boot.kernelParams = [
    "pcie_aspm=force"
    "pcie_aspm.policy=powersupersave"
  ];
  # powertop --auto-tune puts every PCI device on runtime PM, the I226s too.
  # A few seconds after a cable is pulled igc suspends the NIC and relies on a
  # link-change wakeup that never arrives here: replugging left enp1s0 dark
  # until a reboot. Keep the NICs awake; the rest of the tuning stays.
  powerManagement.powertop.postStart = ''
    for dev in /sys/bus/pci/drivers/igc/0000:*; do
      echo on > "$dev/power/control"
    done
  '';

  services = {
    journald.settings.Journal = {
      SystemMaxUse = "500M";
      RuntimeMaxUse = "200M";
      MaxRetentionSec = "2week";
      MaxFileSec = "1day";
    };
    media = {
      enable = true;
      dataDir = "/mnt/flash/appdata";
      openFirewall = true;
      libraryDirs = [
        "/mnt/flash/games/roms"
        "/mnt/flash/games/bios"
      ];
    };
    esphome = {
      enable = true;
      address = "0.0.0.0";
      openFirewall = true;
    };
    cloudflared = {
      enable = true;
      defaultDomain = "arnaut.me";
      tunnels.${config.networking.hostName}.ingress = [
        {
          hostname = "photos.${config.services.cloudflared.defaultDomain}";
          service = "http://localhost:${toString config.services.immich.port}";
        }
      ];
    };
    tailscale = {
      tsidp = {
        enable = false;
        port = 41443;
        localPort = 41080;
      };
      # On the tailnet but not on the LAN, which br0 trusts. Leave
      # BICHON_PUBLIC_URL alone, and do not add yuvomi: with HTTPS in their
      # settings, the apps send HSTS, and browsers then refuse every plain-HTTP
      # service on this host name, whatever its port.
      servePorts = [
        config.services.bichon.environment.BICHON_HTTP_PORT
        config.services.mail-archiver.port
        config.services.sure.port
        config.services.freereps.settings.server.port
      ];
    };
    stump.enable = true;
    mayberry = {
      enable = true;
      package = pkgs.custom.mayberry;
      libraryPath = "/mnt/flash/books";
      branchName = "cryo-${config.networking.hostName}";
    };
    # Games live on flash/games in the ES-DE layout: roms/<system>/<game file>
    # and bios/, also shared over samba. RomM manages the library; ES-DE on
    # the handhelds plays it.
    romm = {
      enable = true;
      library = "/mnt/flash/games";
      igdb.enable = true;
      retroachievements.enable = true;
      # The name that resolves for every client at home, Flatpaks included
      # (they cannot do mDNS). nginx listens on 8080 next to Traefik.
      nginx.virtualHost = "sado.fritz.box";
      # Everywhere else, through the tunnel; sign-in is Pocket ID's.
      publicHost = "rom.${config.services.cloudflared.defaultDomain}";
      oidc.enable = true;
    };
    # Replaced by RomM, which keeps the library in the ES-DE layout instead of
    # a folder per game. Kept configured in case it comes back.
    retrom = {
      # The media module patches retrom-service, so it is always built here:
      # ~30min, staying inside nix-daemon's 6G limit. Every tag bump means
      # another such build.
      enable = false;
      igdb.enable = true;
      settings.contentDirectories = [
        {
          path = "/mnt/flash/games/roms";
          storageType = "MultiFileGame";
        }
      ];
    };
    # Retrom, now RomM, brought postgres here. The stateVersion (23.11)
    # default would have started the cluster on 15, which is EOL in 2027.
    postgresql.package = pkgs.postgresql_17;
    # komga.enable = true;
    # Public at photos.arnaut.me through the tunnel. Cloudflare caps request
    # bodies at 100 MB, so long videos only upload over the LAN URL the app
    # switches to at home (http://sado.fritz.box:2283).
    immich = {
      enable = true;
      mediaLocation = "/mnt/flash/photos";
    };
    # Public at recipe.arnaut.me through the tunnel, signed in with Pocket ID.
    mealie.enable = true;
    paperless = {
      enable = true;
      dataDir = "/mnt/flash/appdata/paperless";
      # In a folder of its own: its sanity check reports every file below
      # the media root that is not one of its documents.
      mediaDir = "/mnt/flash/documents/paperless";
      # Fed by the document inbox below, no longer by syncthing.
      consumptionDir = "/mnt/flash/documents/consume/paperless";
      # Nightly, into the dataset that is pulled off-site: the documents plus
      # every tag, correspondent and note, in paperless's own import format.
      # Restoring needs neither the database nor the same paperless version.
      # paperless stops for the minute it takes.
      exporter = {
        enable = true;
        directory = "/mnt/flash/documents/backups/paperless";
        onCalendar = "01:30";
      };
      # Tika and Gotenberg (~3 GB with LibreOffice and Chromium) run on marvin,
      # reached through its Tailscale gateway container, not on sado's eMMC.
      configureTika = false;
      settings = {
        PAPERLESS_TIKA_ENABLED = true;
        PAPERLESS_TIKA_ENDPOINT = "http://marvin-gw.sparrow-yo.ts.net:9998";
        PAPERLESS_TIKA_GOTENBERG_ENDPOINT = "http://marvin-gw.sparrow-yo.ts.net:3000";
      };
    };
    # On trial next to paperless, at papra.arnaut.me (Pocket ID sign-in).
    # Both get every document from the inbox, so they can be compared on
    # the same input.
    papra = {
      enable = true;
      environment = {
        DOCUMENT_STORAGE_FILESYSTEM_ROOT = "/mnt/flash/documents/papra";
        INGESTION_FOLDER_ROOT_PATH = "/mnt/flash/documents/consume/papra";
      };
      # The organization the inbox feeds (its id is in the URL).
      inboxOrganization = "org_mrjgzlwdlg8tl5jwou0vvo2h";
      # Its database next to the paperless export, for the off-site pulls.
      databaseBackup.directory = "/mnt/flash/documents/backups/papra";
    };
    # Where scans and documents land: the scanner over SFTP (its own sshd
    # on :2022, see the module), people over the "inbox" Samba share. Each
    # file is handed to paperless and papra, then removed.
    document-inbox = {
      enable = true;
      path = "/mnt/flash/documents/inbox";
      # The Samba share forces this user.
      members = [ config.users.primaryUser ];
      sftp = {
        enable = true;
        # The plaintext, to type into the scanner, is next to it in
        # secrets.yaml as services/document-inbox/scanner-password.
        hashedPasswordFile = config.sops.secrets."services/document-inbox/scanner-password-hash".path;
      };
    };
    # Family planner, published through the tunnel with Pocket ID as sign-in; see
    # docs/yuvomi.md.
    yuvomi = {
      enable = true;
      publicHost = "family.${config.services.cloudflared.defaultDomain}";
      environment = {
        # In the dataset that is pulled off-site.
        BACKUP_DIR = "/mnt/flash/documents/backups/yuvomi";
        MODULES_ALLOW_WEB_INSTALL = true;
      };
    };
    # Sends summaries of what is in Yuvomi over Telegram. See docs/hermes.md for
    # what it may do.
    hermes-agent.enable = true;
    # Embeddings for paperless.
    llama-cpp.enable = true;
    # Collects the mailboxes, read-only, so that an automation can read mail
    # through its API without holding a mailbox password. On the tailnet only
    # (tailscale.servePorts): it holds every mail in the clear. See
    # docs/bichon.md for the first sign-in.
    bichon = {
      enable = true;
      # tailscaled, which passes on the address of the real client.
      environment.BICHON_TRUSTED_PROXIES = "127.0.0.1";
    };
    # Meant to replace bichon, whose MCP server is not free. On the tailnet only
    # as well. See docs/mail-archiver.md.
    mail-archiver.enable = true;
    # Spending and investments. On the tailnet only as well, with
    # Pocket ID as sign-in; see docs/sure.md.
    sure = {
      enable = true;
      # In the dataset that is pulled off-site.
      backup.directory = "/mnt/flash/documents/backups/sure";
    };
    # Apple Health data, sent by an app on the phone. The same way; see
    # docs/freereps.md.
    freereps = {
      enable = true;
      backup.directory = "/mnt/flash/documents/backups/freereps";
    };
    # Replaced by tapedeck below, which fetches the same ListenBrainz
    # playlists into its own library.
    explo.enable = false;
    tapedeck = {
      enable = true;
      # Library files are shared with Plex and Samba through media.
      extraGroups = [ "media" ];
      settings = {
        # Kept apart from Lidarr's releases/.
        library = "/mnt/flash/music/tapedeck";
        listenbrainz = {
          user = "arunoruto";
          # Lets the daemon submit the listens the remote clients report.
          token_file = config.sops.secrets."tokens/listenbrainz".path;
          # The three explo used to fetch.
          playlists = [
            "weekly-jams"
            "weekly-exploration"
            "daily-jams"
          ];
        };
        download.format = "opus";
        # Lidarr's library, read-only: tracks found there aren't downloaded.
        external = {
          paths = [
            "/mnt/flash/music/releases"
            "/mnt/flash/music/singles"
          ];
          scan_interval = "1h";
          prefer_external = "ask";
        };
        # HTTP API for the remote clients on madara/tensa and Subsonic apps,
        # opened in networking.firewall above. No token: only reading,
        # streaming, scrobbling and flagging `td lengths` findings are
        # reachable; `--fix` and every other change stay on sado.
        server = {
          # Lidarr + 1, the port tapedeck's docs use.
          listen = "0.0.0.0:8687";
          anonymous = [
            "read"
            "stream"
            "listen"
            "review"
          ];
        };
        # Song requests: send the bot a link or "Artist - Title".
        telegram = {
          token_file = config.sops.secrets."tokens/telegram/ytdlp".path;
          allowed_users = [ 757770344 ];
        };
        sync = {
          # Not at every boot/restart: each sync also pushes to Plex.
          on_start = false;
          targets = [ "plex" ];
          # Plex runs natively here, so it sees the same paths: no path_map.
          plex = {
            url = "http://127.0.0.1:32400";
            token_file = config.sops.secrets."tokens/plex".path;
            section = "Music";
          };
        };
      };
    };
    # Replaced by tapedeck's request bot on the same token; two pollers would
    # steal each other's updates.
    ytdlp-bot.enable = false;
    # soulsync.enable = false;
    lidarr = {
      enable = true;
      openFirewall = true;
    };
    plex.enable = true;
    scrutiny.collector = {
      enable = false;
      settings.api.endpoint = "https://scrutiny.bv.e-technik.tu-dortmund.de";
    };
    # Websocket rather than the SSH method the other hosts use: the hub sits on
    # the work network and this host is behind NAT on the personal tailnet, so
    # it has to dial out. Nothing listens here and the firewall stays shut.
    beszel.agent = {
      enable = true;
      # 0.21.1+ parses intel_gpu_top 2.x's comma-less JSON; unstable has it.
      package = pkgs.unstable.beszel;
      environment = {
        LOG_LEVEL = "info";
        HUB_URL = "https://infra.bv.e-technik.tu-dortmund.de";
        # Identifies us to the hub; still required in websocket mode.
        KEY_FILE = config.sops.secrets."tokens/beszel-marvin".path;
        # Per dataset: the parent /mnt/flash holds 256K itself, so it would
        # report ~0% however full the pool actually gets.
        EXTRA_FILESYSTEMS = lib.strings.concatStringsSep "," [
          "/mnt/flash/appdata"
          "/mnt/flash/music"
          "/mnt/flash/downloads"
        ];
        # Same as on shinji: videoDrivers is modesetting, so the module's
        # driver-derived default lands on the empty list and the agent's own
        # auto-detection finds nothing. The N150's gen12 iGPU runs on i915,
        # which exposes no per-engine busy counters in sysfs - that is an xe
        # driver feature - so intel_sysfs would report frequency alone and
        # utilisation has to come off the PMU.
        GPU_COLLECTOR = [ "intel_gpu_top" ];
      };
      # EnvironmentFile, not TOKEN_FILE: systemd reads it as root, so the token
      # can stay 0400 instead of the 0444 the agent-read KEY_FILE needs.
      environmentFile = config.sops.templates."beszel-agent.env".path;
      smartmon.enable = true;
    };
    traefik.enable = true;
    syncthing.enable = true;

    # suwayomi-server = {
    #   enable = false;
    #   openFirewall = true;
    # };
    samba = {
      directories = {
        photos = {
          path = "/mnt/flash/photos";
        };
        # Browse only: every folder in it belongs to a service. Documents go
        # in through the inbox share.
        documents = {
          path = "/mnt/flash/documents";
          writable = false;
        };
        inbox = {
          path = config.services.document-inbox.path;
        };
        books = {
          path = "/mnt/flash/books";
        };
        music = {
          path = "/mnt/flash/music";
        };
        downloads = {
          path = "/mnt/flash/downloads";
        };
        games = {
          path = "/mnt/flash/games";
        };
        appdata = {
          path = "/mnt/flash/appdata";
        };
        # Home Assistant OS's network-storage backup target. Its own login, so
        # the credentials stored on the HA box reach nothing else here.
        homeassistant = {
          path = "/mnt/flash/homeassistant";
          users = [ "homeassistant" ];
          browseable = false;
        };
      };
      passwordFiles.homeassistant = config.sops.secrets."samba/homeassistant".path;
      disableShares = [
        "appdata"
        "downloads"
      ];
    };
    tlp = {
      enable = true;
      # A server is always "on AC", where the shared TLP profile pins the
      # performance governor (every core idled at 2.9 GHz) and resets ASPM to
      # "default", overriding the powersupersave kernel parameter above.
      settings = {
        CPU_SCALING_GOVERNOR_ON_AC = "powersave";
        CPU_ENERGY_PERF_POLICY_ON_AC = "balance_power";
        PCIE_ASPM_ON_AC = "powersupersave";
        # TLP now runs after powertop; its AC default ("on") would undo
        # powertop's runtime PM. igc is left alone, like powertop.postStart
        # does, so the NICs stay awake.
        RUNTIME_PM_ON_AC = "auto";
        RUNTIME_PM_DRIVER_DENYLIST = "amdgpu mei_me nouveau nvidia xhci_hcd igc";
      };
    };
    power-profiles-daemon.enable = false;
    go2rtc = {
      enable = true;
      settings.streams.k2 = "webrtc:http://10.42.42.240:8000/call/webrtc_local#format=creality";
    };
  };

  sops = {
    secrets = {
      # The hub's public key; the agent process reads this one itself.
      "tokens/beszel-marvin".mode = "0444";
      "tokens/beszel-ws" = { };
      "samba/homeassistant" = { };
      "tokens/plex".owner = config.services.tapedeck.user;
      "tokens/listenbrainz".owner = config.services.tapedeck.user;
      # The former ytdlp-bot token, now polled by tapedeck.
      "tokens/telegram/ytdlp" = {
        owner = config.services.tapedeck.user;
        restartUnits = [ "tapedeck.service" ];
      };
      # Read before users are created, for hashedPasswordFile.
      "services/document-inbox/scanner-password-hash".neededForUsers = true;
    };
    templates."beszel-agent.env".content = ''
      TOKEN=${config.sops.placeholder."tokens/beszel-ws"}
    '';
  };
}
