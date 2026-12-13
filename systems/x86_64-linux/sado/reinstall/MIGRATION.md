# sado reinstall: disko + facter

Draft only. Nothing in this directory is imported. sado still boots from
`../hardware-configuration.nix` on ext4.

Goal: wipe the 57 GB eMMC and reinstall with btrfs + zstd (`./disk.nix`),
hardware from `../facter.json`, and the ZFS pool `flash` untouched.

## 1. Back up before wiping

Copy everything below into a dataset on the pool, for example
`/mnt/flash/appdata/sado-reinstall/`. Use `sudo cp -a` or `tar` so owners
and modes survive. First run `sudo du -sh /var/lib/* /var/lib/private/*` to
catch anything this list missed.

### Identity: without these, sado comes back as a different machine

- [ ] `/etc/ssh/ssh_host_*`: sops derives sado's age key (`&sado` in
      `secrets/.sops.yaml`) from `ssh_host_ed25519_key`. A new key means no
      secrets until you run `just secrets-rekey`, plus new host-key warnings
      on every client.
- [ ] `/var/lib/sops-nix/` (`keys.txt`, if present)
- [ ] `/var/lib/tailscale/`: the node identity. Without it sado joins as a
      new node (`sado-1`), and tailnet ACLs and Tailscale SSH stop matching.
- [ ] `/var/lib/nixos/`: the uid/gid maps. Services without a fixed uid get
      their ids allocated here, and the files on the pool belong to those
      numbers. A fresh map can give `immich`, `paperless`, ... different ids,
      and then they lose access to their own data on `/mnt/flash`.
- [ ] `/etc/machine-id` (optional: keeps journal continuity)

### Databases

- [ ] PostgreSQL 17 (`/var/lib/postgresql/17`, ~780 MB): immich's database
      lives here. Its media is on `/mnt/flash/photos`, but the DB is not.
      `sudo -u postgres pg_dumpall > /mnt/flash/appdata/sado-reinstall/pg.sql`
      Restore it as `postgres` too (immich's in-app restore fails on NixOS).
- [ ] Check which other services use it: `sudo -u postgres psql -l`
- Skip `redis-*`: they are caches.

### Service state on the root disk, not on the pool

These live under `/var/lib` (StateDirectory) instead of `/mnt/flash/appdata`:

- [ ] `/var/lib/esphome/`: device YAMLs and `secrets.yaml`
- [ ] `/var/lib/tapedeck/`: its DB (~27 MB)
- [ ] `/var/lib/samba/`: `passdb.tdb`, the SMB password of the
      `homeassistant` backup user
- [ ] `/var/lib/stump/`, `/var/lib/komga/`, `/var/lib/bazarr/`,
      `/var/lib/lidarr/`, `/var/lib/suwayomi-server/`
- [ ] `/var/lib/immich/`: check what is in it beyond the default layout
- [ ] `/var/lib/mealie/` (its data is on appdata; check for leftovers)
- [ ] `/var/lib/rmfakecloud/`, `/var/lib/tsidp/`
- [ ] `/var/lib/private/beszel-agent/`, `/var/lib/private/tika/`
- [ ] `/etc/traefik/acme.json`: TLS certs. They can be re-issued, but that
      counts against rate limits.
- [ ] `/var/lib/libvirt/`, `/var/lib/qemu/`, `/var/lib/lxc/`: any VMs or
      containers worth keeping?
- [ ] Decide about the leftovers from services that are no longer running:
      `hass`, `zigbee2mqtt`, `mosquitto`, `explo`, `soulsync`, `mayberry`,
      and `NetworkManager-fortisslvpn`. Their dirs show up with bare uids or
      as inactive units.
- Skip `/var/cache/immich` (2.4 GB of ML models) and `/var/cache/paperless`.
  Both are downloaded or rebuilt on demand.

### Home and root

- [ ] Push every repo first: `~/.config/flake` (has unpushed commits),
      `~/Development/*`, `~/Projects/*`
- [ ] `~/.ssh`, `~/.gnupg`
- [ ] `~/.claude/`: Claude Code settings and this project's memory
- [ ] `~/.local/share/` (atuin and fish history, ...). Skip pnpm's store.
- [ ] Loose files in `~`: `immich-google-photos-key.txt`, `rm2fc.txt`,
      `incus-ui.crt`, `tapedeck-ideas.md`, `tapedeck-migrate.sh`, `books/`,
      `immich-tools/`, `incus-migrate/`, `rp6-lra/`, `Weekly-Exploration-*`
- [ ] `/root/` (ssh keys, configs?)
- Skip `~/.cache`, `~/.npm`, `~/.gradle`, `~/.local/share/pnpm`.

## 2. Install

0. Make the section 3 repo changes first (the file moves and deleting
   `hardware-configuration.nix`). `disko --flake .#sado` and `nixos-install`
   read the config from the flake, and until then `.#sado` is still the ext4
   layout.
1. Build the installer: `just iso sado`. Boot it with a monitor and keyboard
   attached, and keep the BIOS update USB for another day.
2. Check that the target is the eMMC (`lsblk`; it should be
   `mmc-DV4064_0xd2826932`), then run disko on it alone. The pool is not in
   `disk.nix`, so the NVMe drives are never touched:
   `disko --mode destroy,format,mount --flake .#sado`
3. Restore into `/mnt` **before** `nixos-install`, so that sops, tailscale and
   the uid allocation find their state on first boot:
   `/mnt/etc/ssh/ssh_host_*`, `/mnt/var/lib/nixos/`,
   `/mnt/var/lib/tailscale/`, `/mnt/var/lib/sops-nix/`
4. `nixos-install --flake .#sado --no-root-passwd`
5. Boot. `flash` imports by itself because `networking.hostId` stays
   `b9b3aa87`. Never change it: ZFS refuses an automatic import from a
   different host id.
6. Restore postgres and the `/var/lib` dirs from section 1, then check that
   ownership on `/mnt/flash/appdata` still matches (`ls -ln`).

## 3. Repo changes at switchover

- [ ] `git mv reinstall/default.nix default.nix` and
      `git mv reinstall/disk.nix disk.nix` (replacing the current `default.nix`)
- [ ] `git rm hardware-configuration.nix`
- [ ] Optional, to match mayuri: fold `configuration.nix` into `default.nix`
- [ ] Remove this `reinstall/` directory
- [ ] `zfs destroy flash/nix-build`: an unused leftover (140 K)
- [ ] Optional: `zpool upgrade flash` (some features are not enabled), but
      only if no older system ever needs to import the pool
