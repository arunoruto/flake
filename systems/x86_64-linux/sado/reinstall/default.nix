# DRAFT for the reinstall, not imported anywhere. See ./MIGRATION.md.
#
# Replaces ../default.nix. Hardware (kernel modules, microcode, CPU tuning)
# comes from ../facter.json via systems/default.nix, and the filesystems come
# from ./disk.nix, so hardware-configuration.nix goes away.
{
  imports = [
    ./configuration.nix
    ./disk.nix
  ];
}
