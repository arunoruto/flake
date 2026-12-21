{
  pkgs,
  lib,
  config,
  ...
}:
{
  # The avatar desktop environments show for the user.
  config = lib.mkIf (config.foreground.enable && pkgs.stdenv.hostPlatform.isLinux) {
    # Vendored copy of the gravatar image. Fetching it broke builds whenever
    # Gravatar re-encoded the same picture and the fixed hash stopped matching.
    # To refresh it:
    #   curl -L "https://www.gravatar.com/avatar/<sha256 of email>?s=500" -o avatar.png
    home.file.".face".source = ./avatar.png;
  };
}
