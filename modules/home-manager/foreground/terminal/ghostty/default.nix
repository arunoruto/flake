{
  config,
  pkgs,
  lib,
  ...
}:
let
  # shaders = pkgs.fetchFromGitHub {
  #   owner = "0xhckr";
  #   repo = "ghostty-shaders";
  #   rev = "01738211b26a60eac33119d6da0c7bb12763e683";
  #   hash = "sha256-5c3WBG3Litw/ayLI6mlCoGw+EIHrj3vkgc4j8+4K0OY=";
  # };
  custom-config = "config-custom";
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  # nixpkgs builds ghostty from source on Linux only; ghostty-bin is the
  # official macOS app.
  ghosttyPackage = if isDarwin then pkgs.unstable.ghostty-bin else pkgs.unstable.ghostty;
in
{
  programs.ghostty = {
    package = ghosttyPackage;

    enableBashIntegration = lib.mkDefault true;
    enableFishIntegration = lib.mkDefault config.programs.fish.enable;
    enableZshIntegration = lib.mkDefault config.programs.zsh.enable;

    settings = {
      window-height = config.terminals.height;
      window-width = config.terminals.width;
      keybind = [
        # "global:ctrl+backquote=toggle_quick_terminal"
        "alt+enter=toggle_fullscreen"
        "alt+h=previous_tab"
        "alt+l=next_tab"
      ];
      # The full path: Home Manager's check resolves the config's symlink and
      # would look for a relative one in /nix/store. "?" makes it optional, as it
      # is a link into the flake checkout, which not every machine has.
      config-file = "?${config.xdg.configHome}/ghostty/${custom-config}";
      # custom-shader = "${shaders}/bloom.glsl";

      background-blur = 20;
      macos-option-as-alt = "left";
      # The app is in the read-only Nix store, so it cannot update itself.
      auto-update = lib.mkIf isDarwin "off";
    };
  };

  xdg.configFile = {
    "ghostty/${custom-config}".source =
      config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/flake/modules/home-manager/foreground/terminal/ghostty/${custom-config}";
  };
}
