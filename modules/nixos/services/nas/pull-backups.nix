# Off-site copies of sado's irreplaceable datasets. sado snapshots each with
# sanoid; the NAS hosts pull them nightly with syncoid and keep their own,
# longer history.
#
# - photos: immich's library, originals plus its nightly database dumps in
#   backups/.
# - documents: paperless's and papra's files, plus a nightly paperless export
#   and papra database copy in backups/, so the dataset alone restores both.
#
# Pulling keeps the copies out of sado's reach: its syncoid-pull account may
# only `zfs send`, so a compromised sado can neither delete nor overwrite them.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  sourceHost = "sado";
  sourceUser = "syncoid-pull";
  # Tailscale SSH answers on :22 over the tailnet and ignores authorized_keys,
  # so the pulls go to a second sshd port that admits only this account.
  sshPort = 2222;

  datasets = {
    photos = {
      description = "immich's library";
      source = "flash/photos";
      target = "storage/personal/backup/sado-photos";
      targetRetention = {
        hourly = 24;
        daily = 90;
        monthly = 24;
      };
      extraArgs = [ ];
    };
    documents = {
      description = "paperless's and papra's documents";
      source = "flash/documents";
      target = "storage/personal/backup/sado-documents";
      # Small and rarely changing; keep years, not months.
      targetRetention = {
        hourly = 24;
        daily = 90;
        monthly = 60;
        yearly = 10;
      };
      # sanoid's snapshots only. The pre-upgrade and hand-made ones there
      # would otherwise pile up on the targets, where nothing prunes them.
      extraArgs = [ "--include-snaps=autosnap_" ];
    };
  };

  enabledFor = side: lib.filterAttrs (name: _: config.backups.${name}.${side}.enable) datasets;
  sources = enabledFor "source";
  targets = enabledFor "target";
in
{
  options.backups = lib.mapAttrs (_: d: {
    source.enable = lib.mkEnableOption "snapshotting ${d.description} and serving it to the backup pulls";
    target.enable = lib.mkEnableOption "pulling ${sourceHost}'s ${d.description} into ${d.target}";
  }) datasets;

  config = lib.mkMerge [
    (lib.mkIf (sources != { }) {
      services.sanoid = {
        enable = true;
        datasets = lib.mapAttrs' (
          _: d:
          lib.nameValuePair d.source {
            autosnap = true;
            autoprune = true;
            hourly = 48;
            daily = 30;
            monthly = 12;
          }
        ) sources;
      };

      users.users.${sourceUser} = {
        isSystemUser = true;
        group = sourceUser;
        # syncoid runs zfs and shell pipelines over ssh.
        shell = pkgs.bashInteractive;
        openssh.authorizedKeys.keys = [
          ''restrict,from="100.64.0.0/10,fd7a:115c:a1e0::/48" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPgc7giMXACM+TSCuzCZKmxSZG5tMVDFSFWwKEbWd7VW syncoid-pull''
        ];
      };
      users.groups.${sourceUser} = { };

      services.openssh = {
        ports = [
          22
          sshPort
        ];
        extraConfig = ''
          Match LocalPort ${toString sshPort}
            AllowUsers ${sourceUser}
            PasswordAuthentication no
            KbdInteractiveAuthentication no
        '';
      };

      # send only: the pulls reuse sanoid's snapshots (--no-sync-snap)
      # and never create or destroy anything here. An incremental `zfs send -I`
      # takes temporary holds on the snapshots it streams, so it needs hold too;
      # a hold can only keep a snapshot from being destroyed.
      systemd.services.zfs-allow-syncoid-pull = {
        wantedBy = [ "multi-user.target" ];
        after = [ "zfs.target" ];
        path = [ config.boot.zfs.package ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = lib.concatMapStrings (d: ''
          zfs allow ${sourceUser} send,hold ${d.source}
        '') (lib.attrValues sources);
      };
    })

    (lib.mkIf (targets != { }) {
      sops.secrets."syncoid/pull-key".owner = config.services.syncoid.user;

      programs.ssh.knownHosts.${sourceHost} = {
        hostNames = [ "[${sourceHost}]:${toString sshPort}" ];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHFMG2u883DloAYpbwTXAdbAQxpxwInO8XGxjIy45jEQ";
      };

      services.syncoid = {
        enable = true;
        interval = "*-*-* 03:30";
        sshKey = config.sops.secrets."syncoid/pull-key".path;
        commands = lib.mapAttrs' (
          name: d:
          lib.nameValuePair "${sourceHost}-${name}" {
            source = "${sourceUser}@${sourceHost}:${d.source}";
            inherit (d) target;
            extraArgs = [
              "--no-sync-snap"
              "--sshport=${toString sshPort}"
            ]
            ++ d.extraArgs;
            # Received unmounted; the parent's mountpoint=legacy keeps it that way.
            recvOptions = "u";
          }
        ) targets;
      };

      # Prune only, with a longer memory than sado: losing every snapshot there
      # still leaves months of history here.
      services.sanoid = {
        enable = true;
        datasets = lib.mapAttrs' (
          _: d:
          lib.nameValuePair d.target (
            {
              autosnap = false;
              autoprune = true;
            }
            // d.targetRetention
          )
        ) targets;
      };
    })
  ];
}
