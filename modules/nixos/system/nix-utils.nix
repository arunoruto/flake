{
  config,
  pkgs,
  lib,
  ...
}:
let
  clean_nh_over_nix = true;
  primaryUserName = config.users.primaryUser;
in
{
  config = {
    environment = {
      systemPackages =
        with pkgs;
        (
          [
            nix-search
            nix-tree
            nix-output-monitor
            nvd
          ]
          ++ (lib.optionals (config.lib.tags.hasTag "desktop") [ nixpkgs-manual ])
        );
      sessionVariables.NH_FLAKE = "/home/${primaryUserName}/.config/flake";
    };

    services = {
      angrr.enable = lib.mkDefault (config.lib.tags.hasTag "development");
    };

    programs.nh = {
      enable = true;
      # Stable, to match the stable systemd: nh 4.5 activates through
      # `systemd-run --output=cat`, which needs systemd 261 (26.05 has 260).
      package = pkgs.nh;
      clean = {
        enable = clean_nh_over_nix;
        extraArgs = "--keep-since 4d --keep 3";
      };
      # flake = ../../../.;
      # flake = "~/.config/flake";
    };

    # Auto clean system
    nix = {
      # package = pkgs.unstable.nix;
      settings = {
        sandbox = true;
        download-buffer-size = 134217728;
        # GC dead paths mid-build once free space drops under 2 GiB, instead of
        # failing with ENOSPC (sado's 57 GB eMMC filled during a switch).
        min-free = 2 * 1024 * 1024 * 1024;
        max-free = 8 * 1024 * 1024 * 1024;
        warn-dirty = false;
        accept-flake-config = true;
        trusted-users = [
          "root"
          "@wheel"
        ];
        # Our own cache, system-wide rather than only through flake.nix's
        # nixConfig, so `nix run github:arunoruto/<repo>` on other flakes hits it too.
        extra-substituters = [ "https://arunoruto.cachix.org" ];
        extra-trusted-public-keys = [
          "arunoruto.cachix.org-1:GQVw1YDtjt0+ElmQifxEI52a0pRVe9/gdcNEr8v8G14="
        ];
        extra-experimental-features = [
          "nix-command"
          "flakes"
          "pipe-operators"
        ];
      };
      # extraOptions = ''
      #   trusted-users = root ${username}
      # '';
      optimise = {
        automatic = true;
        dates = [ "04:00" ];
      };
      gc = {
        automatic = !clean_nh_over_nix;
        dates = "weekly";
        options = "--delete-older-than 7d";
      };
    };
  };
}
