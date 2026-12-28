{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.sessionVariables =
    let
      EDITOR = config.home.sessionVariables.EDITOR;
    in
    {
      GET_EDITOR = EDITOR;
      VISUAL = EDITOR;
      # macOS opens links in its default browser when this is unset.
      BROWSER = lib.mkIf pkgs.stdenv.hostPlatform.isLinux "zen";
      WINIT_UNIX_BACKEND = "x11";
      # FLAKE = "/home/${user}/.config/flake";
      PATH = "$HOME/.local/bin:$PATH";
    };
}
