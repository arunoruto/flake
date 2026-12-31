# Yuvomi

[Yuvomi](https://github.com/ulsklyc/yuvomi), a family planner, runs on sado.

- `packages/top-level/yuvomi`: the package and its VM test
  (`nix build .#yuvomi.tests.nixos`)
- `modules/nixos/services/yuvomi/module.nix`: the NixOS module, written to be
  upstreamed to nixpkgs
- `modules/nixos/services/yuvomi/default.nix`: what is specific to this network
  (sops, the tunnel, Pocket ID)

| What | Where on sado |
|------|---------------|
| Database, modules, documents | `/mnt/flash/appdata/yuvomi` |
| Nightly database copies (02:00, newest 7) | `/mnt/flash/documents/backups/yuvomi` |
| Database encryption key | sops, `services/yuvomi/db-encryption-key` |

The database and its copies cannot be read without the key. Do not change it in
sops: Yuvomi refuses to start with a key that does not match the database.

Yuvomi is published at <https://family.arnaut.me>, through sado's tunnel and with
Pocket ID as sign-in.

## First start

Whoever opens `/setup` first becomes the admin, with a password: Yuvomi cannot
create the first account through Pocket ID, nor take the admin role from one of
its groups. On a new installation, start without `publicHost`, with Yuvomi's port
in `services.tailscale.servePorts`, and create the admin right after deploying:

1. Create the admin at `https://sado.sparrow-yo.ts.net:3000/setup`.
2. `curl http://127.0.0.1:3000/api/v1/version` must now say
   `"setup_required":false`. Do not go on before it does.

## Publishing it

1. In Pocket ID, create a client with the callback URL
   `https://family.arnaut.me/api/v1/auth/oidc/callback`. Restrict it to the
   people who should get in: Yuvomi creates an account for anyone who can sign
   in.
2. Add its ID and secret to `secrets/secrets.yaml` (`just secrets`) as
   `services/yuvomi/client-id` and `services/yuvomi/client-secret`.
3. In Cloudflare, add a proxied CNAME `family` to sado's tunnel, like the one
   for `recipe`.
4. In sado's configuration, set `services.yuvomi.publicHost`, and take Yuvomi's
   port out of `services.tailscale.servePorts`. Yuvomi then sends HSTS, which
   would make browsers refuse the plain-HTTP services on sado's tailnet name.
5. Deploy, sign in as the admin **with the password**, and choose "Link SSO
   account" under Settings → Account. That switches password sign-in off. Signing
   in with Pocket ID before linking can create a second, ordinary account.

Everyone else signs in with Pocket ID and gets a member account.

If Pocket ID is down, set `services.yuvomi.environment.AUTH_ALLOW_PASSWORD_LOGIN`
to `lib.mkForce true` to get back in with the password.

## Updates and rollbacks

Database migrations only go forward, and an older version refuses to open a
newer database. After rolling back a NixOS generation, restore the database too:
from the `pre-upgrade` snapshot of `flash/appdata` (see
[Automatic upgrades](./auto-upgrade.md)), or from a nightly copy.
