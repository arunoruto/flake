# Bichon

[Bichon](https://github.com/rustmailer/bichon) collects mail from several IMAP
accounts into one searchable archive with an API. It runs on sado, as the mail
source for automations: they get a read-only API token instead of the mailbox
passwords.

- `modules/nixos/services/bichon/module.nix`: the NixOS module, written to be
  upstreamed to nixpkgs, which has the package only
- `modules/nixos/services/bichon/default.nix`: what is specific to this network
- `modules/nixos/services/bichon/test.nix`: its VM test, with the command to run
  it on top

| What | Where on sado |
|------|---------------|
| Archive, search index, database | `/mnt/flash/appdata/bichon` |
| Encryption password | sops, `services/bichon/encrypt-password` |

The encryption password only protects the stored mailbox credentials. **The
mail itself is stored unencrypted**, and with it every login code and password
reset link that was ever sent. That is why Bichon listens on loopback only, and
`services.tailscale.servePorts` offers it to the tailnet but not to the LAN. Do
not change the password in sops: the credentials cannot be read with another
one.

There is no off-site copy, as the mail is still in the mailboxes.

Bichon stops itself when less than 1 GiB is free. That counts as a clean exit, so
systemd neither restarts it nor reports it as failed: free some space, then run
`systemctl start bichon`.

## First start

The account `admin` starts with a publicly known password, which can do nothing
but set a new one. Do this right after deploying: until then, anyone on the
tailnet could.

1. Deploy, then check it on sado:

   ```sh
   systemctl status bichon
   curl http://127.0.0.1:15630/healthz    # ok
   ```

2. Sign in at `https://sado.sparrow-yo.ts.net:15630` as `admin` with
   `admin@bichon`, and set a new password.

## Adding a mailbox

Bichon opens mailboxes read-only and does not mark mail as read. Two features do
change the mailbox, so leave them alone: source cleanup, which deletes mail
there, and restore, which uploads mail to it.

- **Gmail**: needs 2-step verification and an
  [app password](https://support.google.com/accounts/answer/185833), with
  `imap.gmail.com`, port 993.
- **Microsoft 365**: password sign-in is gone, so it needs OAuth and an app
  registration with `IMAP.AccessAsUser.All`. The organization can refuse either.

Limit the start date and the folders if the whole history is not needed.

## Access for an automation

Create a user of its own with the global role `member`, give it the account role
`account_viewer` on the mailboxes it may read, and create the API token for that
user. A token of the admin could also delete mail and change accounts. The API
is described at `https://sado.sparrow-yo.ts.net:15630/api-docs/swagger`.

New mail becomes searchable up to a minute after it was fetched, because the
index is written once a minute. Filter by `ingest_since`, not by the date of the
mail, or late arrivals are missed.
