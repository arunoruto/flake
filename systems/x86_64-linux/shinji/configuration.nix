{
  config,
  pkgs,
  lib,
  ...
}:
let
  target-folder = "/media/downloads";

  # Tapo C200: streams on 554, ONVIF (pan/tilt) on 2020, both using the
  # camera account set in the Tapo app.
  tapoC200 =
    host:
    let
      rtsp = "rtsp://{FRIGATE_CAM_USER}:{FRIGATE_CAM_PASSWORD}@${host}:554";
    in
    {
      ffmpeg.inputs = [
        {
          path = "${rtsp}/stream1";
          roles = [ "record" ];
        }
        {
          path = "${rtsp}/stream2";
          roles = [ "detect" ];
        }
      ];
      onvif = {
        inherit host;
        port = 2020;
        user = "{FRIGATE_CAM_USER}";
        password = "{FRIGATE_CAM_PASSWORD}";
      };
    };
in
{
  users.primaryUser = "mirza";

  system.tags = [ "server" ];

  # The one box outside Germany.
  time.timeZone = "Europe/Sarajevo";

  # Codex remote control here too, despite the ~1 GiB it brings to a server.
  home-manager.users.${config.users.primaryUser}.programs.codex.remoteControl = true;

  colmena.deployment = {
    targetHost = config.networking.hostName;
  };
  boot.kernelPackages = pkgs.linuxPackages;
  hosts.intel.enable = true;
  # tpm.enable = true;

  services = {
    bosflix = {
      enable = true;
      drivePath = "/media/downloads";
    };
    devmon.enable = true; # automount external drives
    xserver.desktopManager.kodi.enable = true;
    home-assistant.enable = false;
    frigate = {
      enable = true;
      vaapiDriver = "iHD";
      preCheckConfig = ''
        export FRIGATE_CAM_HOST=192.0.2.1 FRIGATE_CAM_USER=user FRIGATE_CAM_PASSWORD=pass
        export FRIGATE_TAPO_2_HOST=192.0.2.4
        export FRIGATE_MQTT_HOST=192.0.2.3 FRIGATE_MQTT_USER=user FRIGATE_MQTT_PASSWORD=pass
        export FRIGATE_LENOVO_DISPLAY_HOST=192.0.2.2 FRIGATE_LENOVO_DISPLAY_USER=user FRIGATE_LENOVO_DISPLAY_PASSWORD=pass
      '';
      settings = {
        cameras = {
          living_room = tapoC200 "{FRIGATE_CAM_HOST}";
          tapo_c200_2 = tapoC200 "{FRIGATE_TAPO_2_HOST}";
          # Lenovo 8" smart display running lanovo (stream server: Settings →
          # Connected services → Camera stream). Detection only sees anything while
          # the physical shutter is open. The IP needs a router reservation.
          lenovo_display =
            let
              rtsp = "rtsp://{FRIGATE_LENOVO_DISPLAY_USER}:{FRIGATE_LENOVO_DISPLAY_PASSWORD}@{FRIGATE_LENOVO_DISPLAY_HOST}:8554";
            in
            {
              ffmpeg.inputs = [
                {
                  path = "${rtsp}/main";
                  roles = [ "record" ];
                }
                {
                  path = "${rtsp}/sub";
                  roles = [ "detect" ];
                }
              ];
            };
        };
        auth.enabled = false;
        # Port stays Frigate's default 1883: it's an int field, so it can't take
        # an env placeholder like the rest.
        mqtt = {
          enabled = true;
          host = "{FRIGATE_MQTT_HOST}";
          user = "{FRIGATE_MQTT_USER}";
          password = "{FRIGATE_MQTT_PASSWORD}";
        };
      };
    };
    zigbee2mqtt = {
      enable = false;
      settings.serial = {
        # port = "/dev/serial/by-id/usb-Texas_Instruments_TI_CC2531_USB_CDC___0X00124B0014D9C839-if00";
        port = "/dev/serial/by-id/usb-SMLIGHT_SMLIGHT_SLZB-06p7_7af5d4d1efa5ed11b1cbf1a32981d5c7-if00-port0";
        adapter = "zstack";
      };
    };
    cloudflared.enable = true;
    traefik.enable = true;
    # Websocket rather than the SSH method the other hosts use: the hub sits on
    # the work network and this host is behind NAT on the personal tailnet, so
    # it has to dial out. Nothing listens here and the firewall stays shut.
    beszel.agent = {
      enable = true;
      package = pkgs.unstable.beszel;
      environment = {
        LOG_LEVEL = "info";
        HUB_URL = "https://infra.bv.e-technik.tu-dortmund.de";
        # Identifies us to the hub; still required in websocket mode.
        KEY_FILE = config.sops.secrets."tokens/beszel-marvin".path;
        # Keyed by device, not by the mount path: /media/downloads is nofail
        # plus x-systemd.automount, and a path here becomes a RequiresMountsFor
        # that would hold the agent down whenever the drive is unplugged.
        EXTRA_FILESYSTEMS = "sdb1";
        # videoDrivers here is modesetting, so the module's driver-derived
        # default lands on the empty list and the agent falls back to its own
        # auto-detection, which turns up nothing. Named explicitly: intel_sysfs
        # is the cheaper collector, but on this gen9 UHD 630 i915 sysfs exposes
        # frequency only - engine/*/ carries no busy counters - so utilisation
        # has to come off the PMU, which is intel_gpu_top.
        GPU_COLLECTOR = [ "intel_gpu_top" ];
        # Pins the ATA pass-through type for the two non-NVMe disks. Both were
        # failing the agent's periodic scan - sdb with "smartctl failed ...
        # exit status 2", sda with "no valid SMART data found" - while a manual
        # `smartctl -d sat` returns the full attribute table for either. Note
        # the scans that failed were the ones that ran against idle disks, and
        # a scan taken while they were awake succeeded without this setting, so
        # standby is the likelier culprit and this is belt-and-braces: it costs
        # nothing and stops the agent falling back to the plain scsi type it
        # reports for sda. Merged with the agent's own scan rather than
        # replacing it, so nvme0n1 stays untouched. sda is SMART-only on
        # purpose: its ext4 partition is mounted nowhere, and an
        # EXTRA_FILESYSTEMS entry for an unmounted device is dropped as an
        # invalid filesystem.
        SMART_DEVICES = lib.concatStringsSep "," [
          "/dev/sda:sat"
          "/dev/sdb:sat"
        ];
        # Service health next to the hardware; the module wires up the D-Bus
        # policy the agent needs to call ListUnits.
        SKIP_SYSTEMD = false;
      };
      # EnvironmentFile, not TOKEN_FILE: systemd reads it as root, so the token
      # can stay 0400 instead of the 0444 the agent-read KEY_FILE needs.
      environmentFile = config.sops.templates."beszel-agent.env".path;
      smartmon.enable = true;
    };
    plex = {
      enable = true;
      accelerationDevices = [ "/dev/dri/renderD128" ];
    };
    xrdp = {
      enable = true;
      defaultWindowManager = "kodi";
    };
    ipv64-dyndns = {
      enable = true;
      domainKeyPath = config.sops.secrets."tokens/ipv64/orahovica".path;
    };
    # microsocks = {
    #   enable = true;
    #   ip = "100.105.115.20";
    # };
    # Scan-only for now: a nightly clamdscan of what the downloaders hand to
    # syncthing (directories come from bosflix). A hit exits non-zero, so the
    # failed unit surfaces in beszel's systemd view.
    clamav = {
      daemon.enable = true;
      updater.enable = true;
      scanner.enable = true;
    };
    qbittorrent.enable = true;
    sabnzbd.enable = true;
    suwayomi-server.enable = false;

    # 0 means unlimited. Set explicitly rather than commented out on purpose:
    # a null/absent value makes the module stop *managing* the key, it does not
    # reset it, so the 1100 already written into syncthing's own config would
    # simply have stayed in force while this file implied otherwise.
    #
    # This host sits on a ~12 Mbit/s upstream and uncapped syncthing takes all
    # of it. That used to be self-defeating: the bufferbloat (RTT measured at
    # 1.7s, ~1.6% loss) made netcheck intermittently report udp=false to the
    # coordination server, so peers without a public IP never negotiated a
    # direct path and stayed on a DERP relay. Capped at 1100 KiB/s (~9 Mbit/s;
    # the unit is KiB/s despite the option name) that RTT fell to 116ms and
    # retransmits from 5.7M to ~100.
    #
    # Two things changed since, which is why it is worth retrying uncapped:
    # arr-hoi now has a forwarded port and a genuinely direct path, so it no
    # longer depends on a healthy control plane to find one; and the far end's
    # sonarr was deleting syncthing's in-flight .tmp files, which is what was
    # actually causing transfers to restart forever — the cap was treating a
    # symptom of that. Watch the direct path holding and the RTT staying low;
    # if it falls back to DERP, put 1100 back here.
    syncthing.settings.options.maxSendKbps = 0;
  };

  networking.firewall.interfaces.eno1.allowedTCPPorts = [ 8971 ]; # frigate

  # Frigate substitutes {FRIGATE_*} from the environment only.
  systemd.services.frigate.serviceConfig.EnvironmentFile = [
    config.sops.templates."frigate.env".path
  ];

  security.pki.certificateFiles = [
    ./rhtv.pem
  ];

  fileSystems."${target-folder}" = {
    device = "/dev/disk/by-uuid/86336459-5d8c-448e-93c3-f3e17c00d3b9";
    fsType = "ext4"; # or ntfs, exfat, etc.
    options = [
      "nofail" # Very important: allows PC to boot even if drive is unplugged
      "x-systemd.automount" # Mounts it when you access the folder
      "rw"
    ];
  };
  users.groups.media = {
    gid = 420;
    members = [ config.users.primaryUser ];
  };

  sops = {
    secrets =
      lib.genAttrs
        [
          "frigate-cam-host"
          "frigate-tapo-2-host"
          "frigate-cam-user"
          "frigate-cam-password"
          "frigate-mqtt-host"
          "frigate-mqtt-user"
          "frigate-mqtt-password"
          "frigate-lenovo-display-host"
          "frigate-lenovo-display-user"
          "frigate-lenovo-display-password"
        ]
        (_: {
          sopsFile = ../../../secrets/frigate-shinji.yaml;
        })
      // {
        # The hub's public key; the agent process reads this one itself.
        "tokens/beszel-marvin".mode = "0444";
        "tokens/beszel-ws" = { };
      };
    templates."frigate.env" = {
      content = ''
        FRIGATE_CAM_HOST=${config.sops.placeholder.frigate-cam-host}
        FRIGATE_TAPO_2_HOST=${config.sops.placeholder.frigate-tapo-2-host}
        FRIGATE_CAM_USER=${config.sops.placeholder.frigate-cam-user}
        FRIGATE_CAM_PASSWORD=${config.sops.placeholder.frigate-cam-password}
        FRIGATE_MQTT_HOST=${config.sops.placeholder.frigate-mqtt-host}
        FRIGATE_MQTT_USER=${config.sops.placeholder.frigate-mqtt-user}
        FRIGATE_MQTT_PASSWORD=${config.sops.placeholder.frigate-mqtt-password}
        FRIGATE_LENOVO_DISPLAY_HOST=${config.sops.placeholder.frigate-lenovo-display-host}
        FRIGATE_LENOVO_DISPLAY_USER=${config.sops.placeholder.frigate-lenovo-display-user}
        FRIGATE_LENOVO_DISPLAY_PASSWORD=${config.sops.placeholder.frigate-lenovo-display-password}
      '';
      restartUnits = [ "frigate.service" ];
    };
    templates."beszel-agent.env".content = ''
      TOKEN=${config.sops.placeholder."tokens/beszel-ws"}
    '';
  };
}
