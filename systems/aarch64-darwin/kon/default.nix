# Mac mini (M6, 32 GB): desktop and local LLM box.
{ config, pkgs, ... }:
{
  system = {
    tags = [
      "desktop"
      "development"
    ];

    # The swap is for a MacBook's keyboard, with fn in the corner. This one gets
    # PC keyboards and a KVM, where it turns ctrl+c into globe+c (Control Center).
    keyboard.swapLeftCtrlAndFn = false;

    stateVersion = 6;
  };

  users.primaryUser = "mirza";

  # macOS's display name, separate from the hostname; Tailscale names the
  # machine after this one.
  networking.computerName = "kon";

  # A mixture of experts (3B active), which the M6's memory bandwidth favours
  # over a dense model of the same size. About 37 GB on disk.
  services.splash = {
    enable = true;
    model = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M";
    tailnetNames = [
      "kon"
      "kon.sparrow-yo.ts.net"
      "100.89.114.85" # for devices that do not use Tailscale's DNS
    ];
    # The model thinks at high effort by default, which only slows down clients
    # that cannot set one (Home Assistant). Others can still ask for it.
    extraArgs = [
      "--default-reasoning-effort"
      "none"
    ];
  };

  # Used remotely, so it has to stay reachable; the display may still sleep.
  power = {
    sleep.computer = "never";
    restartAfterPowerFailure = true;
  };

  # Remote Login. Screen Sharing is turned on by hand in System Settings: only
  # there does macOS also let it control the mouse and keyboard.
  services.openssh = {
    enable = true;
    allowUsers = [ config.users.primaryUser ];
  };

  homebrew = {
    enable = true;
    casks = [
      "caffeine"
      "telegram"
      "zoom"
    ];
  };
  # Everything here is native; without this, an Intel prefix wants Rosetta.
  nix-homebrew.enableRosetta = false;

  stylix = {
    image = ../../../modules/home-manager/theming/wallpaper.png;
    base16Scheme = "${pkgs.base16-schemes}/share/themes/gruvbox-dark-hard.yaml";
    polarity = "dark";
    # No package patching, as on NixOS (modules/nixos/system/theming.nix).
    overlays.enable = false;
  };
}
