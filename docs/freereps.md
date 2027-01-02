# FreeReps

[FreeReps](https://github.com/meltforce/FreeReps) stores Apple Health data on our
own server: an app on the iPhone sends it, a web page charts it, and an assistant
can read it through MCP.

- `packages/top-level/freereps/`: the package, its patches and its tests
- `modules/nixos/services/freereps/module.nix`: the NixOS module, written to be
  upstreamed to nixpkgs together with the package
- `modules/nixos/services/freereps/default.nix`: what is specific to this network

| What | Where on sado |
|------|---------------|
| All data, users and tokens | PostgreSQL database `freereps` |
| Nightly dump, 01:50 | `/mnt/flash/documents/backups/freereps` |
| Dump before every upgrade | `/var/backup/postgresql` |

**The data is stored unencrypted, and so are the dumps.** That is why the server
listens on loopback only, and `services.tailscale.servePorts` offers it to the
tailnet but not to the LAN. On top of that it has its own sign-in, through Pocket ID.

## First start

1. On the host, enable it and offer its port to the tailnet:

   ```nix
   services.freereps.enable = true;
   services.tailscale.servePorts = [ config.services.freereps.settings.server.port ];
   ```

2. In Pocket ID, create a client with the callback URL
   `https://sado.sparrow-yo.ts.net:8070/auth/oidc/callback`. The email address of
   your user there has to be marked as verified.
3. Add to `secrets/secrets.yaml` (`just secrets`), **before deploying**, as a
   missing entry only shows while switching:
   - `services/freereps/client-id` and `services/freereps/client-secret`
   - `services/freereps/admin-email`: your email address in Pocket ID
4. Deploy, and sign in at `https://sado.sparrow-yo.ts.net:8070`. That creates your
   account, as the administrator. Nobody else gets one.

To get in while Pocket ID is down, set `services.freereps.settings.auth.methods` to
`[ "oidc" "password" ]` and run `sudo freereps-auth create-user --admin <name>`.
That user is separate and does not see your data.

## The phone

It needs iOS 27, and Tailscale has to be connected.

1. Install [FreeReps](https://apps.apple.com/us/app/freereps/id6760661354).
2. In **Settings**, set the host `sado.sparrow-yo.ts.net`, the port `8070` and
   HTTPS. Tap **Sign In**, then **Test Connection**.
3. Under **Apple Health Permissions**, allow everything you want to send. In the
   second step choose **All Recorded Data and Future Data**. With **Past 30
   Days**, older values are missing and nothing says so.
4. Under **Advanced**, choose how far back to go. Then tap **Full Sync** on the
   Sync tab and keep the app open until it is done.

**It does not sync in the background**, because iOS locks the health data together
with the phone. Either tap its widget, or let the Shortcuts app run "Sync Health
Data" when the phone is in use anyway, for example when an alarm is stopped or a
workout ends. At a fixed time the phone is usually locked, and the sync is
skipped.

## Access for an assistant

```sh
sudo freereps-auth create-token --user <email address> --name hermes --scope mcp
```

The MCP server is at `http://127.0.0.1:8070/mcp` and takes the token as a bearer
token. The token opens nothing else. Anything the assistant reads goes to the
model it uses. [Hermes](./hermes.md) uses it in the chat, without the medical records.

## Without TimescaleDB

Upstream needs TimescaleDB, an extension of PostgreSQL. `plain-postgresql.patch`
removes it, so that FreeReps can use the database server that is already there:

- Four tables are no longer split into parts by time. That only matters for far
  more data than one person has.
- `time_bucket`, which groups values by hour, day, week or month, is a small SQL
  function instead.

Days, weeks and months start at midnight UTC, as they do upstream.

Three checks keep an update from breaking this:

- The build stops if the code uses anything else of TimescaleDB.
- Every build runs upstream's database tests on a plain PostgreSQL.
- `nix build .#freereps.tests.time-bucket` compares the function with the original.

## Updating

```sh
just bump packages/top-level/freereps
nix build .#freereps .#freereps.tests.time-bucket .#freereps.tests.nixos
```

The database is migrated at the next start. An older version still starts on a
newer database.

## Restoring

```sh
sudo systemctl stop freereps
sudo -u postgres dropdb freereps
sudo -u postgres createdb --owner freereps freereps
sudo -u freereps pg_restore --exit-on-error --dbname freereps <directory>/freereps.dump
sudo systemctl start freereps
```
