{ config, lib, ... }:
let
  # Touched once `atuin status` succeeds, so logged-in shells skip the check
  # (which hits the network when logged in). Delete it to re-arm the reminder.
  # Not in atuin's data directory: that moved to ~/.atuin/data, except where
  # ~/.local/share/atuin already exists.
  stamp = "${config.xdg.stateHome}/atuin-logged-in";
  touchStamp = "mkdir -p ${config.xdg.stateHome} && touch ${stamp}";
in
{

  programs = {
    atuin = {
      # package = pkgs.unstable.atuin;
      flags = [
        "--disable-up-arrow"
      ];
      settings = {
        enter_accept = true;
        sync = {
          record = true;
          common_subcommands = [
            "apt"
            "dnf"
            "docker"
            "git"
            "go"
            "ip"
            "nix"
            "podman"
            "systemctl"
            "tmux"
          ];
        };
      };
    };

    # Nag in every new shell until this machine is logged in to sync.
    fish.interactiveShellInit = lib.mkIf config.programs.atuin.enable ''
      if not test -e ${stamp}
          if atuin status >/dev/null 2>&1
              ${touchStamp}
          else
              echo "atuin: not syncing, run `atuin login`"
          end
      end
    '';
    zsh.initContent = lib.mkIf config.programs.atuin.enable ''
      if [[ ! -e ${stamp} ]]; then
        if atuin status >/dev/null 2>&1; then ${touchStamp}
        else echo "atuin: not syncing, run \`atuin login\`"; fi
      fi
    '';
  };
}
