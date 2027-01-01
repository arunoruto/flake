# Mail-Archiver

[Mail-Archiver](https://github.com/s1t5/mail-archiver) copies mail from several
IMAP accounts into one searchable archive. It is meant to replace
[Bichon](./bichon.md), because its MCP server, through which an assistant can
read the archive, is part of the free version. Until then, both run on sado.

- `packages/top-level/mail-archiver/`: the package and its VM test, which
  archives a mailbox and finds the mail through MCP
- `modules/nixos/services/mail-archiver/module.nix`: the NixOS module, written to
  be upstreamed to nixpkgs together with the package
- `modules/nixos/services/mail-archiver/default.nix`: what is specific to this
  network

| What | Where on sado |
|------|---------------|
| Mail and attachments | PostgreSQL database `mail-archiver`, stored in `/mnt/flash/appdata/mail-archiver-database` |
| Uploads, exports, session keys | `/mnt/flash/appdata/mail-archiver` |
| First password of `admin` | sops, `services/mail-archiver/admin-password` |
| Key for the mailbox passwords | sops, `services/mail-archiver/encryption-key` |

The database is not next to the others in `/var/lib/postgresql`, because the
system disk is too small for it.

**The mail itself is stored unencrypted.** That is why it listens on loopback
only, and `services.tailscale.servePorts` offers it to the tailnet but not to the
LAN. There is no backup, as the mail is still in the mailboxes.

## First start

1. Create both secrets with `just secrets`, before deploying:

   ```yaml
   services:
       mail-archiver:
           admin-password: "..."   # anything, it is replaced in step 3
           encryption-key: "..."   # openssl rand -base64 32
   ```

2. Deploy.
3. Sign in at `https://sado.sparrow-yo.ts.net:5050` as `admin`. It asks for a new
   password right away.

## Adding a mailbox

It only reads, unless an account is told to delete: leave **Delete after days**
empty, as that removes old mail from the mailbox itself.

- **Gmail**: needs 2-step verification and an
  [app password](https://support.google.com/accounts/answer/185833), with
  `imap.gmail.com`, port 993. Hide "All Mail" from IMAP in Gmail's label
  settings, or most mail is fetched twice. Gmail allows 2500 MB a day, so
  the first synchronization pauses at 2400 MB and goes on a day later.
- **Exchange**: works where IMAP takes the normal password. Microsoft 365 of an
  organization needs an app registration by its administrator.

## Access for an assistant

[Hermes](./hermes.md) uses it. Create a user of its own that is no administrator,
assign the mailboxes it may read, sign in as that user and create an API key at
`/ApiKeys`, which the menu does not show. The MCP server is at
`http://127.0.0.1:5050/mcp` and takes the key as a bearer token. It can only read.
