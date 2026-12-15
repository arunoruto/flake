{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
{
  imports = [ inputs.nix-homebrew.darwinModules.nix-homebrew ];

  config = {
    nix-homebrew = {
      enable = lib.mkDefault config.homebrew.enable;
      enableRosetta = lib.mkDefault true;
      user = lib.mkDefault config.homebrew.user;
      autoMigrate = true;
      # Replaced by the static copy below: spawning `brew shellenv` costs ~40 ms per fish shell.
      enableFishIntegration = false;
    };

    # Static `brew shellenv fish` output, same effect without the subprocess.
    # ponytail: copied by hand; re-diff against `brew shellenv fish` if brew changes it.
    programs.fish.interactiveShellInit = lib.mkIf config.nix-homebrew.enable ''
      set -gx HOMEBREW_PREFIX ${config.homebrew.prefix}
      set -gx HOMEBREW_CELLAR ${config.homebrew.prefix}/Cellar
      set -gx HOMEBREW_REPOSITORY ${config.homebrew.prefix}/Library/.homebrew-is-managed-by-nix
      fish_add_path --global --move --path ${config.homebrew.prefix}/bin ${config.homebrew.prefix}/sbin
      if test -n "$MANPATH"; set -gx MANPATH (string replace --regex '^:*(.*?):*$' ':$1' -- "$MANPATH"); end
      if not set -q INFOPATH; set INFOPATH '''; end; set -gx INFOPATH ${config.homebrew.prefix}/share/info $INFOPATH
    '';

    homebrew = {
      # enable = true;
      # casks = config.darwin.homebrew.casks;
      casks = [ "font-fira-code" ];
      brews = [ "libusb" ];
      masApps = lib.optionalAttrs config.services.tailscale.enable {
        Tailscale = 1475387142;
        # FluffyChat = 1551469600;
      };
      user = lib.mkDefault config.users.primaryUser;
    };
  };
}
