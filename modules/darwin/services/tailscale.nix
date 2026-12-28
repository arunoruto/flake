{
  lib,
  pkgs,
  config,
  ...
}:
{
  config = {
    services.tailscale = {
      # package = pkgs.unstable.tailscale;
      package = if (pkgs ? "unstable") then pkgs.unstable.tailscale else pkgs.tailscale;
    };

    # Without the nix-darwin service, Tailscale is the App Store app. One or the
    # other: each runs its own daemon. Through programs.mas because a failed
    # install (nobody signed in) only warns there; homebrew.masApps would abort
    # the switch.
    programs.mas = lib.mkIf (!config.services.tailscale.enable) {
      enable = true;
      update = false; # the App Store updates its apps itself
      packages = {
        Tailscale = 1475387142;
        # FluffyChat = 1551469600;
      };
    };
    environment.shellAliases = lib.mkIf (!config.services.tailscale.enable) {
      tailscale = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";
    };
  };
}
