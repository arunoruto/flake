# One folder that documents land in -- from the scanner over SFTP, from people
# over Samba -- fanned out to every document manager that should ingest them.
# Each consumer deletes what it ingested, so they cannot share one folder: the
# first to pick a file up would take it from the others.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.document-inbox;
  inherit (cfg) sftp;
  targets = lib.filterAttrs (_: t: t.enable) cfg.targets;

  # Same filesystem as the inbox, so the hand-over into a consumer's folder
  # (also on it) is a rename: the consumer never sees a half-written file.
  stagingDir = "${cfg.path}/.staging";
  # Left in the inbox when a consumer could not take a file, so it is neither
  # lost nor retried in a loop. The watcher only looks at top-level files.
  failedDir = "${cfg.path}/failed";

  fanout = pkgs.writeShellApplication {
    name = "document-inbox-fanout";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.inotify-tools
    ];
    text = ''
      inbox=${lib.escapeShellArg cfg.path}
      staging=${lib.escapeShellArg stagingDir}
      failed=${lib.escapeShellArg failedDir}
      settle=${toString cfg.settleSeconds}
      # dir|user|group per consumer.
      targets=(${
        lib.concatMapStringsSep " " (t: lib.escapeShellArg "${t.path}|${t.user}|${t.group}") (
          lib.attrValues targets
        )
      })

      # Done once size and mtime hold still for $settle seconds. Samba and
      # some clients close (and so signal) a file more than once while
      # writing it; an empty file is still being written.
      settled() {
        local before after
        before=$(stat -c '%s:%Y' -- "$1" 2>/dev/null) || return 1
        while :; do
          sleep "$settle"
          after=$(stat -c '%s:%Y' -- "$1" 2>/dev/null) || return 1
          [[ $after == "$before" ]] && break
          before=$after
        done
        [[ ''${after%%:*} -gt 0 ]]
      }

      # Never overwrite a file the consumer has not picked up yet.
      free_name() {
        local dir=$1 name=$2 stem ext
        [[ -e $dir/$name ]] || { printf '%s' "$name"; return; }
        stem=''${name%.*} ext=''${name##*.}
        [[ $stem == "$name" ]] && ext="" || ext=.$ext
        printf '%s' "$stem-$(date +%Y%m%d-%H%M%S-%N)$ext"
      }

      deliver() {
        local f=$1 name t dir user group tmp dest ok=1
        name=''${f##*/}
        case $name in
          .* | '~$'* | *.tmp | *.part | *.crdownload) return 0 ;;
        esac
        [[ -f $f && ! -L $f ]] || return 0
        settled "$f" || return 0
        for t in "''${targets[@]}"; do
          IFS='|' read -r dir user group <<<"$t"
          [[ -d $dir ]] || install -d -o "$user" -g "$group" -m 0770 -- "$dir"
          dest=$dir/$(free_name "$dir" "$name")
          tmp=$(mktemp -p "$staging")
          if cp -- "$f" "$tmp" && chown "$user:$group" -- "$tmp" && chmod 0640 -- "$tmp" \
            && mv -- "$tmp" "$dest"; then
            echo "$name -> $dest"
          else
            rm -f -- "$tmp"
            echo "$name: could not hand it to $dir" >&2
            ok=0
          fi
        done
        if ((ok)); then
          rm -f -- "$f"
        else
          mv -- "$f" "$failed/$(free_name "$failed" "$name")"
          echo "$name: kept in $failed" >&2
        fi
      }

      install -d -m 0700 -- "$staging"
      install -d -m 2770 -g ${lib.escapeShellArg cfg.group} -- "$failed"
      # Leftovers of an interrupted hand-over; their originals are still in
      # the inbox and go out again below.
      find "$staging" -mindepth 1 -delete

      # Watch before sweeping, so nothing lands unseen in between. Events
      # queue in the pipe while a file settles, and a second event for a
      # file already handed over finds it gone.
      exec {events}< <(inotifywait -m -e close_write -e moved_to --format '%f%0' --no-newline -- "$inbox" 2>&1)
      while IFS= read -r line <&"$events"; do
        [[ $line == "Watches established." ]] && break
      done
      for f in "$inbox"/*; do
        deliver "$f"
      done
      while IFS= read -r -d "" name <&"$events"; do
        deliver "$inbox/$name"
      done
      echo "inotifywait exited" >&2
      exit 1
    '';
  };

  sshdConfig = pkgs.writeText "document-inbox-sshd.conf" ''
    Port ${toString sftp.port}
    HostKey ${sftp.stateDir}/ssh_host_rsa_key
    PidFile none

    # Brother's scan-to-SFTP client (ADS-1700W, and its siblings) only offers
    # SHA-1 RSA ("ssh-rsa") host key signatures, which OpenSSH has refused by
    # default since 8.8; ed25519 host keys it does not accept at all. Hence
    # a daemon of its own: the main sshd keeps the modern defaults.
    HostKeyAlgorithms rsa-sha2-512,rsa-sha2-256,ssh-rsa
    PubkeyAcceptedAlgorithms +ssh-rsa
    KexAlgorithms +diffie-hellman-group14-sha1

    AllowUsers ${sftp.user}
    PermitRootLogin no
    UsePAM no
    PasswordAuthentication ${if sftp.hashedPasswordFile != null then "yes" else "no"}
    KbdInteractiveAuthentication no
    PubkeyAuthentication yes
    # NixOS writes users.users.<name>.openssh.authorizedKeys here; a store
    # path would fail StrictModes (/nix/store is group-writable).
    AuthorizedKeysFile ${if sftp.authorizedKeys != [ ] then "/etc/ssh/authorized_keys.d/%u" else "none"}

    # Files only: no shell, no forwarding, and nothing outside the inbox.
    Subsystem sftp internal-sftp
    ForceCommand internal-sftp -u 0007 -d /inbox
    ChrootDirectory ${chrootDir}
    DisableForwarding yes
    PermitTTY no
    PermitUserRC no
    LogLevel VERBOSE
  '';
  # Root-owned all the way up, as ChrootDirectory demands; systemd creates it
  # as the mount point for the inbox below.
  chrootDir = "/run/document-inbox-sftp/chroot";
in
{
  options.services.document-inbox = {
    enable = lib.mkEnableOption "a document inbox that hands every file to the configured document managers";

    path = lib.mkOption {
      type = lib.types.str;
      example = "/mnt/flash/documents/inbox";
      description = ''
        Folder that documents are dropped into. Only files directly in it are
        picked up; each is copied to every enabled target and then removed.
        Should be on the same filesystem as the targets, so the hand-over is
        an atomic rename.
      '';
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "document-inbox";
      description = "Group that may drop files into the inbox (setgid, so files dropped stay in it).";
    };

    members = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Users added to the inbox group, e.g. the one a Samba share forces.";
    };

    settleSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5;
      description = "How long a file must stay unchanged before it is handed over.";
    };

    targets = lib.mkOption {
      default = { };
      description = "Folders each file is copied to, one per document manager.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            enable = lib.mkEnableOption "this target" // {
              default = true;
            };
            path = lib.mkOption {
              type = lib.types.str;
              description = "The consumer's watched folder. Created (0770, user:group) if missing.";
            };
            user = lib.mkOption {
              type = lib.types.str;
              description = "Owner of the delivered files, i.e. the consumer's user.";
            };
            group = lib.mkOption {
              type = lib.types.str;
              description = "Group of the delivered files.";
            };
          };
        }
      );
    };

    sftp = {
      enable = lib.mkEnableOption "an SFTP-only endpoint into the inbox, for network scanners";
      port = lib.mkOption {
        type = lib.types.port;
        default = 2022;
        description = ''
          Port of the scanner's own sshd. Not 22: on server hosts Tailscale
          SSH owns that over the tailnet, and the main sshd should not have to
          accept the legacy algorithms this one does.
        '';
      };
      user = lib.mkOption {
        type = lib.types.str;
        default = "scanner";
        description = "The one account allowed in, chrooted to the inbox.";
      };
      hashedPasswordFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Crypt hash (mkpasswd) of the account's password, for password login. Null disables passwords.";
      };
      authorizedKeys = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Public keys allowed in, e.g. the client key pair exported from the scanner.";
      };
      openFirewall = lib.mkEnableOption "the SFTP port in the firewall";
      stateDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/document-inbox-sftp";
        readOnly = true;
        description = "Holds the 2048-bit RSA host key, generated on first start; the scanner pins its public half.";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = targets != { };
            message = "services.document-inbox: no enabled target, so dropped files would only be deleted.";
          }
        ];

        users.groups.${cfg.group} = { };
        users.users = lib.genAttrs cfg.members (_: {
          extraGroups = [ cfg.group ];
        });

        systemd.tmpfiles.settings."10-document-inbox".${cfg.path}.d = {
          user = "root";
          inherit (cfg) group;
          mode = "2770";
        };

        systemd.services.document-inbox = {
          description = "Hand documents dropped into ${cfg.path} to the document managers";
          wantedBy = [ "multi-user.target" ];
          after = [ "local-fs.target" ];
          unitConfig.RequiresMountsFor = [ cfg.path ] ++ lib.mapAttrsToList (_: t: t.path) targets;
          serviceConfig = {
            ExecStart = lib.getExe fanout;
            Restart = "always";
            RestartSec = 10;
            # Root only to hand each file to its consumer's user.
            CapabilityBoundingSet = [
              "CAP_CHOWN"
              "CAP_FOWNER"
              "CAP_DAC_OVERRIDE"
            ];
            ProtectSystem = "strict";
            # The parents: a target may not exist yet (it is created on first
            # delivery), and a missing path here fails the unit.
            ReadWritePaths = lib.unique ([ cfg.path ] ++ lib.mapAttrsToList (_: t: dirOf t.path) targets);
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            PrivateNetwork = true;
            NoNewPrivileges = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictAddressFamilies = [ "AF_UNIX" ];
            RestrictNamespaces = true;
            LockPersonality = true;
            SystemCallArchitectures = "native";
          };
        };
      }

      (lib.mkIf sftp.enable {
        assertions = [
          {
            assertion = sftp.hashedPasswordFile != null || sftp.authorizedKeys != [ ];
            message = "services.document-inbox.sftp: set hashedPasswordFile or authorizedKeys, or nobody can log in.";
          }
          {
            # Privilege separation user and /var/empty come from it.
            assertion = config.services.openssh.enable;
            message = "services.document-inbox.sftp needs services.openssh.enable.";
          }
        ];

        users.users.${sftp.user} = {
          isSystemUser = true;
          inherit (cfg) group;
          inherit (sftp) hashedPasswordFile;
          # Without PAM, sshd takes NixOS's "!" (no password) for a locked
          # account and turns keys away too; "*" matches no password either.
          hashedPassword = lib.mkIf (sftp.hashedPasswordFile == null) "*";
          openssh.authorizedKeys.keys = sftp.authorizedKeys;
        };
        # Its password must not open the main sshd: that would hand out port
        # forwarding to whoever reads it off the scanner.
        services.openssh.settings.DenyUsers = [ sftp.user ];

        networking.firewall.allowedTCPPorts = lib.mkIf sftp.openFirewall [ sftp.port ];

        systemd.services.document-inbox-sftp = {
          description = "SFTP into the document inbox, for network scanners";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          unitConfig.RequiresMountsFor = [ cfg.path ];
          restartTriggers = [ sshdConfig ];
          serviceConfig = {
            ExecStartPre = pkgs.writeShellScript "document-inbox-sftp-hostkey" ''
              key=${sftp.stateDir}/ssh_host_rsa_key
              [ -f "$key" ] || ${lib.getExe' config.services.openssh.package "ssh-keygen"} \
                -q -t rsa -b 2048 -N "" -C "document-inbox@${config.networking.hostName}" -f "$key"
            '';
            # sshd needs its own absolute path to re-exec.
            ExecStart = "${lib.getExe' config.services.openssh.package "sshd"} -D -e -f ${sshdConfig}";
            Restart = "on-failure";
            StateDirectory = "document-inbox-sftp";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "document-inbox-sftp";
            RuntimeDirectoryMode = "0755";
            BindPaths = [ "${cfg.path}:${chrootDir}/inbox" ];
          };
        };
      })
    ]
  );
}
