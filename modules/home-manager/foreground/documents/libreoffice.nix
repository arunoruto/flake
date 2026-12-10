{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf config.programs.libreoffice.enable (
    with pkgs;
    [
      hunspell
      hunspellDicts.en-us
      hunspellDicts.en-gb-ise
      hunspellDicts.de-de
      hyphenDicts.de-de
      hyphenDicts.en-us
    ]
  );
}
