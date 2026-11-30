# Facter-only host: no hardware-configuration.nix. Kernel modules, microcode,
# DHCP interfaces and the host platform all come from ./facter.json (loaded
# automatically by systems/default.nix); the filesystems come from ./disk.nix.
{ config, ... }:
{
  imports = [ ./disk.nix ];

  users.primaryUser = "mirza";

  system.tags = [ "server" ];

  colmena.deployment = {
    targetHost = config.networking.hostName;
  };
  hosts.intel.enable = true;

  # The Imaging Source DZK 33UX250 (USB3 Vision via Aravis): user access + a usbfs
  # buffer large enough for full 5 MP frames (default 16 MB gives size-mismatch errors).
  boot.kernelParams = [ "usbcore.usbfs_memory_mb=1000" ];
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTRS{idVendor}=="199e", MODE="0660", GROUP="video", TAG+="uaccess"
    # Starlight Xpress filter wheel (USB HID, specpol talks to it via /dev/hidrawN). It hangs now
    # and then; specpol then resets it via its USB device node (like usbreset), hence the 2nd rule.
    KERNEL=="hidraw*", ATTRS{idVendor}=="1278", ATTRS{idProduct}=="0920", MODE="0660", GROUP="video", TAG+="uaccess"
    SUBSYSTEM=="usb", ATTR{idVendor}=="1278", ATTR{idProduct}=="0920", MODE="0660", GROUP="video", TAG+="uaccess"
  '';

  # DZK 33GX250 (GigE Vision via Aravis): discovery replies (camera port 3956) and the image
  # stream (camera port 3957) arrive unsolicited, so conntrack drops them; accept them from the
  # local subnet only.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -i eno1 -s 129.217.143.128/26 -p udp -m multiport --sports 3956,3957 -j nixos-fw-accept
  '';
}
