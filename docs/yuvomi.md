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

## First start

Whoever opens `/setup` first becomes the admin, so Yuvomi starts out without
`publicHost`. It listens on loopback, and `services.tailscale.servePorts` offers
it to the tailnet. Create the admin right after deploying.

1. Deploy, then check it on sado:

   ```sh
   systemctl status yuvomi
   curl http://127.0.0.1:3000/readyz    # {"status":"ready"}
   ```

2. Create the admin at `https://sado.sparrow-yo.ts.net:3000/setup`. Give the
   account the email address it has in Pocket ID.
3. `curl http://127.0.0.1:3000/api/v1/version` must now say
   `"setup_required":false`. Do not go on before it does.

## Publishing it

1. In Pocket ID, create a client with the callback URL
   `https://family.arnaut.me/api/v1/auth/oidc/callback`. Restrict it to the
   people who should get in: Yuvomi creates an account for anyone who can sign
   in.
2. Add its secret to `secrets/secrets.yaml` (`just secrets`) as
   `services/yuvomi/client-secret`.
3. In sado's configuration, set `services.yuvomi.publicHost` and
   `services.yuvomi.settings.OIDC_CLIENT_ID`, and take Yuvomi's port out of
   `services.tailscale.servePorts`. Yuvomi then sends HSTS, which would make
   browsers refuse the plain-HTTP services on sado's tailnet name.
4. In Cloudflare, add a proxied CNAME `family` to sado's tunnel, like the one
   for `recipe`.
5. Deploy and sign in with Pocket ID as the admin. That links the account by
   its email address, and switches password sign-in off from then on.

If Pocket ID is down, set `services.yuvomi.settings.AUTH_ALLOW_PASSWORD_LOGIN`
to `lib.mkForce true` to get back in with the password.

## Updates and rollbacks

Database migrations only go forward, and an older version refuses to open a
newer database. After rolling back a NixOS generation, restore the database too:
from the `pre-upgrade` snapshot of `flash/appdata` (see
[Automatic upgrades](./auto-upgrade.md)), or from a nightly copy.
