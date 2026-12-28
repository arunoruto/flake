# Architecture

This page is the map of the repository: what lives where, how a host gets built,
and where to start when adding something new.

## Directory layout

| Path | Purpose |
|------|---------|
| `flake.nix` | Inputs and output wiring. Host/user discovery is delegated to `systems/` and `homes/`. |
| `systems/<arch>/<host>/` | One directory per host, auto-discovered. The directory name **is** the hostname. |
| `systems/iso/` | Installer ISO definition and the list of hosts that get an `iso-*` image. |
| `modules/nixos/` | NixOS modules (desktop, services, system, security, users, …). |
| `modules/darwin/` | nix-darwin modules (homebrew, services, system, users). |
| `modules/home-manager/` | Home Manager modules — the largest tree, see [background vs foreground](#background-vs-foreground). |
| `modules/devix/` | Development-environment *mechanism*: a registry of languages, addons, LSPs, and formatters consumed by editors (helix, zed, opencode). Exposed as `homeModules.devix` and `devenvModules.*`. See [devix](#devix). |
| `homes/<user>/` | Per-user Home Manager entry points, auto-discovered for standalone `homeConfigurations`. SSH public keys live in `homes/<user>/keys/`. |
| `lib/` | Small helper library layered onto `nixpkgs.lib` (directory listing, tag predicate, `eachSystem`). |
| `overlays/` | Nixpkgs overlays: custom packages, modifications, `pkgs.unstable`, … |
| `packages/` | Custom packages: `top-level/` (auto-discovered), `custom/` (namespaced under `pkgs.custom`), `agentSkills/` (agent skills under `pkgs.agentSkills`), plus python/kodi/home-assistant scopes and the `docs` book. |
| `shells/` | Dev shells (`nix develop .#go`, `.#website`, `.#nix`). |
| `secrets/` | sops-encrypted secrets. Recipients (age keys per user and host) are declared in `secrets/.sops.yaml`. |
| `scripts/` | Repo tooling (package bump script, CI checks) — driven via the `justfile`. |
| `docs/` | This mdBook. Published via GitHub Pages, buildable with `nix build .#docs`. |
| `justfile` | Task runner: `just --list` shows all daily commands. |

## How a host is built

```text
flake.nix
  └─ systems/default.nix          scans systems/<arch>/ for host directories
       ├─ arch contains "darwin"? ─ nix-darwin's darwinSystem
       │    └─ modules/darwin + home-manager + stylix + sops + homes/nixos.nix
       └─ otherwise ─────────────── lib.nixosSystem
            └─ modules/nixos + home-manager + facter + homes/nixos.nix
                 └─ homes/nixos.nix instantiates home-manager for
                    homes.users (default: the primary user), each importing
                    homes/<user>/ + modules/home-manager
```

- `networking.hostName` is forced to the directory name.
- A `facter.json` in the host directory is picked up automatically (hardware detection via nixos-facter).
- A `nixpkgs.nix` in the host directory supplies per-host nixpkgs `config`, merged
  over the shared one. This is the only way to set it: `pkgs` is instantiated in
  `systems/default.nix` outside the module system, so a host cannot use
  `nixpkgs.config` in its `configuration.nix` (the nixpkgs module rejects it).
  No host uses one at the moment.
- `users.primaryUser` **must** be set in every host config; the user account itself comes from `modules/nixos/users/` (or `modules/darwin/users/`).
- Standalone `homeConfigurations.<user>` (for non-NixOS machines) are generated from the `homes/<user>/` directories, independent of any host.

## The tag system

Hosts describe themselves with a list of tags instead of toggling dozens of options:

```nix
# systems/x86_64-linux/madara/configuration.nix
system.tags = [ "desktop" "workstation" "development" "management" ];
```

- The known tags are enumerated in `modules/shared/tags.nix` — the option type
  rejects anything else at eval time, so a typo or a tag without consumers
  cannot slip in silently. Current tags: `desktop`, `laptop`, `workstation`,
  `development`, `management`, `nas`, `gaming`, `server` (each with a one-line
  meaning in that file).
- Modules query tags through `config.lib.tags.hasTag "<tag>"` (the predicate lives
  in `lib/has-tag.nix`; the option is declared under `modules/{nixos,darwin}/system/tags/`).
- Tag modules under `modules/{nixos,darwin}/system/tags/` translate tags into
  concrete settings (e.g. `desktop` enables the desktop environment stack,
  `management` installs colmena, `gaming` enables Steam). Server *roles* key on
  the `server` tag — tailscale exit-node/connector/SSH advertising and the
  no-sound-stack default — never on the *absence* of an interactive tag: a
  workstation or laptop without `desktop` is still somebody's machine.
- Colmena reuses the same tags for deployment targeting:
  `colmena apply --on @desktop` (wired via `colmena.deployment.tags`).
- Home Manager cannot read `config.lib.tags` without infinite recursion, so
  `modules/home-manager/imports.nix` imports the predicate directly against
  `osConfig` and maps tags onto its own `hosts.{desktop,laptop,workstation,development}.enable`
  options. Inside home-manager modules, gate on `config.hosts.*.enable`.

## Background vs foreground

`modules/home-manager/` is split by *session type*, not by program category:

- **`background/`** — everything that works on a headless machine or over SSH:
  shell, git, editors, CLI tools, AI tooling, user services. Imported
  unconditionally.
- **`foreground/`** — everything that needs a display: desktop environments,
  bars, GUI programs, fonts-for-GUI. Gated behind `foreground.enable`, which
  defaults from the `desktop` tag (darwin), the `gui.enable` option
  (NixOS), or `true` (standalone home-manager).
- **`theming/`** — stylix wiring, wallpaper, color scheme; enabled with the
  `desktop` tag.
- **`development/`** — *policy*: which languages/tools from `modules/devix`
  (the mechanism) are turned on for `development`-tagged hosts.

## AI tooling

Claude Code and Codex are enabled in the background Home Manager configuration,
using packages from nixpkgs-unstable. Both consume `ai.skills` (the discovered
repository and module skills) and `ai.skillPackages` (whole skill directories
from packages, linked without inspecting their contents during evaluation).

Commit attribution uses `Assisted-by: Agent Name (Model Name)`, with the actual
session model. The shared `commit-attribution.md` is loaded globally as a Claude
rule and as Codex's `AGENTS.md`, so the format applies without invoking a skill.
Both commit skills use the same convention. Claude's literal `attribution.commit`
setting is left unset so the guidance can follow model changes and its mutable
`settings.json` stays writable.

Codex uses Home Manager's `programs.codex` module. Its MCP integration translates
`programs.mcp.servers`, including disabled servers, HTTP headers and file-backed
environment variables. `CLAUDE.md` is a fallback for repositories without an
`AGENTS.md`. Codex owns `~/.codex/config.toml` (it writes project trust and
`/model` there), so the generated settings land in `config-nix.toml` beside it.
Codex does not read that file yet; merging it into `config.toml` is still open.
Skills follow Home Manager's Codex directory choice: `~/.codex/skills`
normally, or `$XDG_CONFIG_HOME/codex/skills` with `home.preferXdgDirectories`.
On Linux, `bubblewrap` is installed for Codex's sandbox, and the
`codex-remote-control` user service runs the app server with remote control
from the store binary; pair a device with `codex remote-control pair`.

### Plugins and skills: where each copy lives

Claude Code and Codex plugins, and the third-party skills, are installed and
updated in the tools themselves, through their apps or CLIs, and the accounts
sync them to every device. Nix does not install them into either tool. It keeps
the intended set as a reference: `plugins.nix` for plugins, and
`ai.skillPackages`, which only OpenCode receives. Claude Code gives plugins no
runtime, so `claude` is wrapped with the interpreters its plugins call (node,
bun): `ai.claudePlugins` holds `plugins.nix`'s shared list plus the plugins a
host appends for itself (Telegram on madara), and `pluginRuntimes` in
`claude-code.nix` maps each plugin to its packages. Nothing syncs between these
sources, so an assistant asked to compare them reads all of them and reports
what exists in one place but not in another.

| Source | Where to read it |
|---|---|
| Nix: plugins (reference) | `modules/home-manager/background/cli/ai/plugins.nix`; host-only ones in that host's `ai.claudePlugins` |
| Nix: packaged skills (reference, OpenCode) | `ai.skillPackages` in `modules/home-manager/background/cli/ai/skills/default.nix` |
| Nix: own skills (all agents) | `ai.skills`: `.agents/skills/` and the skill folders next to `skills/default.nix` |
| Claude account (synced) | `claude plugin list` (`…@synced`); `~/.claude/plugins/synced/*/manifest.json`; skills in `~/.claude/skills/synced/` |
| Claude local | `claude plugin list` (user and project scope); `~/.claude/settings.json` |
| Codex account (ChatGPT store) | `codex plugin list`, the installed `…@openai-curated-remote` entries |
| Codex local | `codex plugin list`, the other installed entries; `~/.codex/config.toml` |

The repository's own skills (`ai.skills`) are still linked into every agent by
Nix, as no app distributes them. A Git marketplace that is not in an account
store, such as ARS-Codex for Codex, is installed by hand on each machine:
`codex plugin marketplace add <owner/repo>` + `codex plugin add <id>`, or
`claude plugin marketplace add <owner/repo>` + `claude plugin install <id>`.

The shared `ai.agents` definitions and the RTK/ponytail plugins currently target
Claude Code and OpenCode. They are not copied into Codex: agent formats, tool
restrictions and hook interfaces differ.

## devix

Development-environment *mechanism*: describe a language once — its language
servers, formatters and indentation — and every editor that consumes the
description configures itself from it. Stylix's idea, applied to dev tooling.

It is documented in its own section, starting at [devix](./devix/README.md):
[concepts](./devix/concepts.md), [usage](./devix/usage.md),
[adding a language](./devix/adding-a-language.md),
[adding an editor](./devix/adding-an-editor.md), and a generated
[support matrix](./devix/reference/support-matrix.md) and option reference.

The one thing worth repeating here is the split this repository depends on:
`modules/devix` is pure mechanism and enables nothing, while
`modules/home-manager/development/` is the policy that decides which languages
are on for which hosts.

## Adding a host

1. Create `systems/<arch>/<hostname>/default.nix` (plus `configuration.nix`,
   `hardware-configuration.nix` or `facter.json`, and optionally `disk.nix` for
   disko). The directory is discovered automatically.
2. Set `users.primaryUser` and `system.tags` in the config.
3. Add the host's age key to `secrets/.sops.yaml` and re-encrypt:
   `just secrets-rekey` (key comes from the host's SSH key, see [sops](./sops.md)).
4. For colmena deploys, set `colmena.deployment.targetHost`.
5. If the host should get an installer image, add it to the list in
   `systems/iso/default.nix` — then `just iso <hostname>`.

## Adding a user

1. Create `homes/<user>/default.nix` (auto-discovered as
   `homeConfigurations.<user>`); put SSH public keys in `homes/<user>/keys/`.
2. Create `modules/nixos/users/<user>.nix` (auto-imported; see `mirza.nix` for
   the pattern).
3. Set `users.primaryUser = "<user>"` on the hosts that belong to them, and add
   their age key to `secrets/.sops.yaml`.

## Custom options cheat sheet

Options defined by this flake (as opposed to upstream NixOS/HM options):

| Option | Defined in | Meaning |
|--------|-----------|---------|
| `system.tags` | `modules/{nixos,darwin}/system/tags/` | Host capability tags (see above) |
| `users.primaryUser` | `modules/{nixos,darwin}/users/` | The one human this machine belongs to |
| `users.users.<u>.isAdmin` | `modules/nixos/users/` | wheel + virtualisation groups |
| `homes.users` / `homes.enable` | `homes/nixos.nix` | Which users get home-manager |
| `gui.enable` | `modules/nixos/programs/` | "This host has GUI applications" (feeds `foreground.enable`) |
| `hosts.{desktop,laptop,workstation,development}.enable` | `modules/home-manager/imports.nix` | HM-side mirror of the tags |
| `devix.*` | `modules/devix/` | Development environments — see the [devix](./devix/README.md) section |
| `steamix.*` | [arunoruto/steamix](https://github.com/arunoruto/steamix) (flake input) | Steam-machine mode; policy glue in `modules/nixos/programs/gaming/steamix.nix`. Docs: [arunoruto.github.io/steamix](https://arunoruto.github.io/steamix/) |
| `hardware.facter.hardwareProfiles` | `systems/hardware-profiles.nix` | Read-only: which nixos-hardware `common/` profiles this host's facter report selected |
| `foreground.enable` | `modules/home-manager/foreground/` | GUI-facing home config |
| `theming.{enable,scheme,image}` | `modules/home-manager/theming/`, `modules/nixos/system/theming.nix` | Stylix scheme/wallpaper |
| `llm.default.{url,model}` | `modules/nixos/services/ai/llm.nix` | The OpenAI-compatible endpoint and model services use (kon's Splash for now) |
| `security.yubikey.*`, `programs.{latex,cachix}.enable`, `services.bosflix.*` | `modules/nixos/**` | Individual features, under the upstream namespace they belong to |

NAS behaviour follows the `nas` tag, and the TPM2 stack is driven by the
upstream `security.tpm2.enable` (this flake just layers PKCS11/tooling on top).

A new option belongs under the upstream namespace it configures
(`programs.*`, `services.*`, `security.*`, ...). Where upstream already has a
switch for the thing, there is no new option at all: the module keys its
settings on that switch (`lib.mkIf config.services.printing.enable`, and so
on) and hosts set the upstream option. Only host-shaped questions -- which
human, which tags, is there a GUI -- stay at the root, and those are the rows
above.
