# Spaceman — tiling window manager with stable logical windows.
#
# Mechanism only, modelled on nix-darwin's services.aerospace: `settings` is
# rendered to a TOML file in the store and handed to the agent through
# SPACEMAN_CONFIG, and launchd starts it instead of the app's own login item.
#
# A store config is read-only, so Settings › and `spaceman config set` /
# `rules add` cannot save; change `settings` and switch instead. With
# `settings = { }` the agent keeps its own editable
# ~/Library/Application Support/Spaceman/config.toml.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.spaceman;
  format = pkgs.formats.toml { };
  configFile = format.generate "spaceman.toml" cfg.settings;
in
{
  options.services.spaceman = {
    enable = lib.mkEnableOption "Spaceman window manager";

    package = lib.mkPackageOption pkgs "spaceman" { };

    settings = lib.mkOption {
      type = lib.types.submodule {
        freeformType = format.type;
        options.version = lib.mkOption {
          type = lib.types.int;
          default = 1;
          description = "Configuration schema version. Only version 1 is accepted.";
        };
      };
      default = { };
      example = lib.literalExpression ''
        {
          settings = {
            layout = "columns";
            gaps = {
              inner = 8;
              outer = 8;
            };
          };
          rules = [
            {
              bundle_id = "com.apple.systempreferences";
              action = "float";
            }
          ];
        }
      '';
      description = ''
        Spaceman configuration, written to `config.toml`. See
        <https://github.com/anomalyco/spaceman/blob/dev/docs/configuration.md>
        for supported values. Leave empty to let Spaceman manage its own
        editable config file.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    launchd.user.agents.spaceman = {
      command = "${cfg.package}/Applications/Spaceman.app/Contents/MacOS/spaceman-agent";
      environment = lib.mkIf (cfg.settings != { version = 1; }) { SPACEMAN_CONFIG = "${configFile}"; };
      serviceConfig = {
        RunAtLoad = true;
        # Restart after a crash so parked windows get restored, but let a quit
        # from the menu bar (which restores every window first) stick.
        KeepAlive.SuccessfulExit = false;
      };
      managedBy = "services.spaceman.enable";
    };
  };
}
