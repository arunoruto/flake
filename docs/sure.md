# Sure (finances)

[Sure](https://github.com/we-promise/sure) shows accounts, spending, subscriptions
and investments in one place. It runs on sado, on the tailnet only:
`https://sado.sparrow-yo.ts.net:3011`.

- `packages/top-level/sure/`: the package and its VM test
- `modules/nixos/services/sure/module.nix`: the NixOS module
- `modules/nixos/services/sure/default.nix`: what is specific to this network (sops,
  Pocket ID)

| What | Where on sado |
|------|---------------|
| Accounts and transactions | PostgreSQL database `sure` |
| Uploaded files | `/var/lib/sure/storage` |
| Keys, created at the first start | `/var/lib/sure/secrets.env` |
| Nightly copy of all three (1:45) | `/mnt/flash/documents/backups/sure` |
| Dump before every automatic upgrade | `/var/backup/postgresql/sure.sql.gz` |

The module turns off the daily usage report to upstream's analytics. Prices come
from Yahoo Finance, which sees which shares are looked up.

## First start

Sign-in is Pocket ID's; there are no passwords.

1. In Pocket ID, create a client with the callback URL
   `https://sado.sparrow-yo.ts.net:3011/auth/openid_connect/callback`, limited to
   the people who should get in: anyone who can sign in may create an account.
2. Add its ID and secret to `secrets/secrets.yaml` (`just secrets`) as
   `services/sure/client-id` and `services/sure/client-secret`. **Do this before
   deploying**: a missing entry only shows while switching.
3. Deploy, open the address, sign in and create your account. The first one
   becomes the administrator.

If Pocket ID is down, nobody can sign in until it is back.

## Connecting banks

Sign in to the banks yourself; no assistant needs those passwords. Start with one
bank and compare the balance with its app for a few weeks.

- **Banks**: with [Enable Banking](https://enablebanking.com), which is free for your
  own accounts.
  1. Create an application there for *production*; sandbox lists only a few test banks.
     The redirect address is
     `https://sado.sparrow-yo.ts.net:3011/enable_banking_items/callback`.
  2. Activate it by linking every account that Sure should see. Until it is active, Sure
     says "Access forbidden".
  3. In Sure, add its ID and the content of the `.pem` file under Settings → Providers,
     then *Connect bank*. *Reconnect* on the accounts page fails until a bank is connected.
  4. Choose the accounts and the start date. A bank may deliver less than asked for.

  Banks ask for a new approval after at most 90 or 180 days.
- **Trade Republic**: has a connection of its own in Sure. It uses an interface that
  is not official and can stop working after a change there. The CSV export of the
  app is the fallback.
- **Other accounts**: import CSV files.

Sure suggests a recurring payment once it was paid in each of the last 3 months. Confirm
or dismiss it there. Yearly ones have to be added by hand.

Known problems: card payments that a bank books late can be missed, and a credit
card may show the available credit as its balance.

## AI

The chat and the automatic categories use the shared model (`llm.default`, on kon),
set in `modules/nixos/services/sure/default.nix` and locked in Sure's settings.
Nothing is sent to a cloud service. While kon is off, only these two stop working.

Categories are not assigned by themselves: create a rule in Sure with the action
that categorises with AI. Searching uploaded documents is not set up, as it needs
a vector store.

## Updating

`packages/top-level/sure/update.sh` fetches the newest release. Then run the test,
as nothing else checks that a new version starts and migrates:

```sh
nix build .#sure.tests.nixos
```

The first build takes long, as most of the Ruby packages are not in a cache.

## Restoring

Stop `sure-web` and `sure-worker`, then with the copy from the backup:

```sh
sudo install -o sure -g sure -m 0600 secrets.env /var/lib/sure/secrets.env
sudo rsync -a --chown=sure:sure storage/ /var/lib/sure/storage/
sudo -u postgres dropdb sure
sudo -u postgres createdb --owner sure sure
sudo cat sure.dump | sudo -u sure pg_restore --no-owner --dbname sure
```

Without the matching `secrets.env`, the saved bank connections cannot be read.

## Access for an assistant

[Hermes](./hermes.md) reads the finances through Sure's MCP server at `/mcp`: it answers
questions about spending and sends a report on the 4th of every month. In the chat it can
also set a category or create a rule, after you confirm.

The token (`services/sure/mcp-token`) can always change and delete too. What limits it is
the list of tools in Hermes's settings.

Hermes cannot start the AI categories. Create that rule in Sure.
