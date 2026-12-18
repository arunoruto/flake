{
  pkgs,
  config,
  lib,
  ...
}:
# let
#   # monitorsXmlContent = builtins.readFile /home/mar/.config/monitors.xml;
#   # monitorsConfig = pkgs.writeText "gdm_monitors.xml" monitorsXmlContent;
#   # monitorsConfig = pkgs.writeText "gdm_monitors.xml" (builtins.readFile /home/${username}/.config/monitors.xml);
#   # monitorsConfig = pkgs.writeText "gdm_monitors.xml" (builtins.readFile ./monitors.xml);
# in
{
  # nixpkgs.config.packageOverrides = pkgs: {
  #   gnome = pkgs.gnome.overrideScope (
  #     gFinal: gPrev: {
  #       gtksourceview = gPrev.gtksourceview.overrideAttrs (oldAttrs: {
  #         doCheck = false;
  #       });
  #     }
  #   );
  #   gtksourceview = pkgs.gtksourceview.overrideAttrs (oldAttrs: {
  #     doCheck = false;
  #   });
  # };

  users.primaryUser = "mar";

  home-manager.users.${config.users.primaryUser} = {
    # Installed in the app here only; brings bun (its MCP server's runtime).
    ai.claudePlugins = [ "telegram@claude-plugins-official" ];
    programs = {
      # tapedeck remote client: `td` browses and plays sado's library.
      tapedeck.enable = true;
      # Paper library; config.toml and tokens live outside the repo.
      # Docling runs as docling-serve on boba's GPU (`docling` in config.toml), not here: its
      # docling-parse is never in the binary cache, so every nixpkgs bump rebuilt it.
      carrel.enable = true;
    };
  };

  boot.binfmt.emulatedSystems = [
    # "x86_64-linux"
    "aarch64-linux"
    # "x86_64-darwin"
    # "aarch64-darwin"
  ];
  colmena.deployment = {
    buildOnTarget = true;
    targetHost = "madara.king-little.ts.net";

  };
  # nixpkgs.config = {
  #   # cudaSupport = true;
  #   cudaCapabilities = [ "6.1" ];
  # };

  # LaTeX is opt-in per host (no longer part of the desktop tag)
  system.tags = [
    "desktop"
    "workstation"
    "development"
    "management"
    "gaming"
  ];
  hosts = {
    nvidia.enable = true;
  };
  hardware = {
    custom = {
      keyboard.enable = true;
      mouse.enable = true;
    };
    nvidia = {
      nvidiaSettings = false;
      # package = config.boot.kernelPackages.nvidiaPackages.beta;
      package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
    };
  };
  security.yubikey.signing = "sanemi";
  # services.github-runners.YASF.enable = true;

  programs = {
    latex.enable = true;
    # distrobox.enable = true;
    matlab = {
      enable = true;
      release = "R2025a";
    };
    niri.enable = false;
  };
  virtualisation = {
    # docker.enable = true;
  };
  # virtualisation.incus.enable = true;
  services = {
    # Plasma alongside GNOME (both picked from GDM) while KDE is on trial.
    desktopManager.plasma6.enable = true;
    printing.enable = true;
    ipp-usb.enable = true; # driverless scanning; turns on SANE too
    nfs.server.enable = true;
    ai.enable = false;
    open-webui.enable = lib.mkForce false;
    ollama = {
      enable = false;
      package = pkgs.unstable.ollama.override {
        acceleration = "cuda";
        cudaPackages = pkgs.unstable.cudaPackages_12;
        cudaArches = [ "sm_61" ];
      };
      # acceleration = "cuda";

      # package = pkgs.unstable.ollama-vulkan;
      # acceleration = "vulkan";
      # environmentVariables = {
      #   # GGML_VK_VISIBLE_DEVICES = "0";
      #   OLLAMA_FLASH_ATTENTION = "0";
      # }
      # // lib.optionalAttrs config.hardware.graphics.enable {
      #   LD_LIBRARY_PATH = "/run/opengl-driver/lib";
      #   VK_DRIVER_FILES = "/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.x86_64.json";
      # };
    };
    cloudflared = {
      enable = true;
      defaultDomain = "arnaut.me";
      tunnels."${config.networking.hostName}".ingress = [
        (
          let
            cfg = config.home-manager.users.mar.programs;
          in
          lib.optionalAttrs (cfg ? "pi") {
            hostname = "pi.${config.services.cloudflared.defaultDomain}";
            service = "http://localhost:${toString cfg.pi.tau.port}";
          }
        )
        {
          hostname = "jupyter.${config.services.cloudflared.defaultDomain}";
          service = "http://localhost:8888";
        }
        {
          hostname = "typst.${config.services.cloudflared.defaultDomain}";
          service = "http://localhost:5599";
        }
      ];
    };
    harmonia = {
      cache.enable = true;
      openFirewall = true;
    };
    beszel.agent = {
      enable = true;
      package = pkgs.unstable.beszel;
      # package = pkgs.custom.beszel;
      environment = {
        # LOG_LEVEL = "debug";
        LOG_LEVEL = "info";
        KEY_FILE = config.sops.secrets."tokens/beszel-marvin".path;
        EXTRA_FILESYSTEMS = lib.strings.concatStringsSep "," [
          "nvme0n1p1"
          # "sda2"
        ];
        NETWORK = "tcp";
        SKIP_SYSTEMD = false;
      };
      # extraFilesystems = [
      #   "nvme0n1p1"
      #   # "sda2"
      # ];
      # extraPath = [ (lib.getBin config.boot.kernelPackages.nvidiaPackages.stable) ];
      smartmon = {
        enable = true;
        # deviceAllow = [
        #   "/dev/sda"
        #   "/dev/nvme0"
        # ];
      };
      openFirewall = true;
    };
    xrdp = {
      # enable = true;
      # defaultWindowManager = "gnome-remote-desktop";
      defaultWindowManager = "${pkgs.gnome-session}/bin/gnome-session";
      openFirewall = true;
    };
    go2rtc = {
      enable = true;
      settings.streams = {
        obsbot = "ffmpeg:device?video=0&video_size=1280x720#video=h264";
        logi = "ffmpeg:device?video=/dev/video2&&video_size=1280x720#video=h264";
      };
    };
  };

  sops.secrets."tokens/beszel-marvin" = {
    mode = "0444";
    # owner = config.users.users.${gh-user}.name;
    # inherit (config.users.users.${gh-user}) group;
  };

  # hardware = {
  #   # Make logitech devices work easier
  #   logitech.wireless = {
  #     enable = true;
  #     enableGraphical = true;
  #   };

  #   # Tweaks for keychron
  #   bluetooth = {
  #     enable = true;
  #     settings = {
  #       General = {
  #         FastConnect = true;
  #         Experimental = true;
  #       };
  #       Policy = {
  #         ReconnectAttempts = 7;
  #         ReconnectIntervals = "1, 2, 3";
  #       };
  #     };
  #   };

  # };

  systemd = {
    # tmpfiles.rules = [
    #   "L+ /run/gdm/.config/monitors.xml - - - - ${monitorsConfig}"
    # ];
    targets = {
      sleep.enable = false;
      suspend.enable = false;
      hibernate.enable = false;
      hybrid-sleep.enable = false;
    };
  };
  environment.systemPackages = with pkgs; [
    signal-desktop
    # Linux desktop app, on trial here before it goes to the other hosts
    claude-desktop
    codex-app
  ];
  networking = {
    nameservers = [
      "1.1.1.1"
      "1.0.0.1"
    ];
    firewall = {
      trustedInterfaces = [ "tailscale0" ];
      allowedTCPPorts = lib.optionals config.services.go2rtc.enable [
        1984
        8554
      ];
    };
  };
}
