# Tiling window managers for darwin, and the parts they share.
#
# Pick one with the upstream flag — `services.yabai.enable`,
# `services.aerospace.enable` or `services.spaceman.enable` (./spaceman.nix,
# ours until nix-darwin has one). yabai defaults on for `desktop`-tagged hosts
# (see ./yabai.nix); the others are off unless you ask for them.
#
# They cannot coexist: AeroSpace and Spaceman reimplement workspaces and hide
# windows by parking them off-screen, while yabai tiles inside native macOS
# Spaces. Enable two and both daemons write conflicting frames to the same
# windows — hence the assertion.
{
  config,
  lib,
  ...
}:
let
  enabled = lib.filter (name: config.services.${name}.enable) [
    "yabai"
    "aerospace"
    "spaceman"
  ];
  anyEnabled = enabled != [ ];
in
{
  imports = [
    ./aerospace.nix
    ./spaceman.nix
    ./yabai.nix
  ];

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = lib.length enabled <= 1;
          message = ''
            ${lib.concatMapStringsSep " and " (name: "services.${name}") enabled} are
            enabled together, but window managers cannot share a machine: AeroSpace and
            Spaceman hide windows by moving them off-screen and expect to own
            workspace switching, while yabai tiles inside native macOS Spaces.
            They would fight over the same window frames.

            Enable at most one of them.
          '';
        }
      ];
    }

    (lib.mkIf anyEnabled {
      # A tiled window has no drop shadow separating it from its neighbour, and
      # macOS's own focus cue is just the title bar. JankyBorders draws a ring
      # instead; it is a plain CGS client, so it needs no scripting addition.
      #
      # No colours here on purpose: Stylix ships its own jankyborders target
      # (modules/jankyborders/darwin.nix upstream) and themes it from the active
      # scheme as soon as this service is enabled.
      services.jankyborders = {
        enable = lib.mkDefault true;
        style = lib.mkDefault "round";
        width = lib.mkDefault 4.0;
        hidpi = lib.mkDefault true;
      };

      system.defaults = {
        # Stop macOS reordering Spaces underneath the window manager. Matters
        # most for yabai, where `space --focus 3` addresses a Space by index.
        dock.mru-spaces = lib.mkDefault false;

        # Tiling retiles constantly; the open/close animation is pure latency.
        NSGlobalDomain.NSAutomaticWindowAnimationsEnabled = lib.mkDefault false;
      };
    })
  ];
}
