# Getting Started

## Clone

```sh
git clone https://github.com/arunoruto/flake ~/.config/flake
```

The flake sets `NH_FLAKE` (used by [`nh`](./daily-usage.md)) to `~/.config/flake`
automatically. If you clone elsewhere, override it:

```sh
export NH_FLAKE=/path/to/flake
```

Most day-to-day commands are wrapped in the [`justfile`](./daily-usage.md) — run
`just --list` from the repo root to see them.

## NixOS

First-time install:

```sh
sudo nixos-rebuild switch --flake ~/.config/flake#<device-name> --accept-flake-config
```

After initial setup, use `nh` for convenience (see [Daily Usage](./daily-usage.md)):

```sh
nh os switch ~/.config/flake#<device-name>
```

## Darwin (macOS)

The Macs run Determinate Nix, which manages its own daemon and reads our settings
from `/etc/nix/nix.custom.conf` (`modules/darwin/system/nix.nix`). Install it, then
open a new terminal:

```sh
curl -fsSL https://install.determinate.systems/nix | sh -s -- install
```

Copy the user's age key to `~/.config/sops/age/keys.txt` (mode 600) from another
machine; without it no secret is decrypted (see [Secrets](./sops.md)).

nix-darwin refuses to overwrite files in `/etc` that it does not recognize, and the
installer's empty `nix.custom.conf` is one. Move it aside, then switch:

```sh
sudo mv /etc/nix/nix.custom.conf /etc/nix/nix.custom.conf.before-nix-darwin
cd ~/.config/flake
sudo nix run --accept-flake-config --inputs-from . nix-darwin#darwin-rebuild -- \
  switch --flake .#<device-name> --option accept-flake-config true
```

`--inputs-from .` takes nix-darwin from the lock file, so its version always matches.
Homebrew is installed by the switch. Afterwards use `just switch`.

## Home Manager

### On NixOS

```sh
home-manager switch --flake ~/.config/flake#<username> --accept-flake-config
```

### Standalone (non-NixOS)

```sh
nix --experimental-features 'nix-command flakes' --accept-flake-config run nixpkgs#home-manager -- switch --flake ~/.config/flake#<username>
```

> Shells like zsh require quoting: `--flake './#<username>'`

## Directory layout

Your host config lives in `systems/<arch>/<host>/`. Home Manager profiles are in `homes/<username>/`. Add new ones following the existing patterns.
