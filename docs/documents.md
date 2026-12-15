# Documents

Paperless-ngx and, on trial next to it, [Papra](https://papra.app) run on
sado. Both are fed from one inbox, so they can be compared on the same input.

## Flow

```
Brother ADS-1700W ──SFTP :2022──┐
                                ├──> /mnt/flash/documents/inbox
laptop / phone ──SMB "inbox"────┘              │
                                    document-inbox.service
                                  (copy to each target, then delete)
                                     │                     │
                       consume/paperless/        consume/papra/<org id>/
                                     │                     │
                               paperless-ngx             papra
```

Each manager deletes what it has ingested, so they cannot share one folder:
the first to pick a file up would take it from the other. The fan-out waits
until a file has stopped changing, copies it into a staging folder next to the
inbox, and renames it into each target. Both live on the same dataset, so a
consumer never sees a half-written file. A file that a target refuses lands in
`inbox/failed/` instead of being retried.

## Layout on `flash/documents`

| Path | Owner | What |
|---|---|---|
| `inbox/` | root:document-inbox, 2770 | Where everything lands |
| `consume/paperless/` | paperless | paperless's consumption dir |
| `consume/papra/<org id>/` | papra | papra's ingestion folder for one organization |
| `paperless/` | paperless | paperless's media root (originals, archive, thumbnails) |
| `papra/` | papra | papra's document storage |

paperless's database and index stay on `flash/appdata/paperless`, papra's
SQLite database on `flash/appdata/papra`. Both datasets are snapshotted before
every auto-upgrade.

The `documents` Samba share is read-only, because every folder in it belongs
to a service. Files go in through the `inbox` share.

## Adding or removing a document manager

Its module registers a target:

```nix
services.document-inbox.targets.<name> = {
  path = "<its watched folder>";
  user = "<its user>";
  group = "<its group>";
};
```

paperless and papra do this in their own modules. Removing a manager removes
its target. Keep `path` on the same dataset as the inbox, or the hand-over
stops being an atomic rename.

## Papra

- `https://papra.arnaut.me`, through the cloudflared tunnel. Papra cannot be
  served under a path like `services.arnaut.me/paperless`, because its client
  is built for `/` ([papra-hq/papra#1129](https://github.com/papra-hq/papra/issues/1129)).
- Sign-in is Pocket ID only. Email sign-up is off, and the first account to
  log in becomes the admin. The Pocket ID client's callback URL is
  `https://papra.arnaut.me/api/auth/oauth2/callback/pocket-id`. Restrict the
  client to the `arnaut` group, because Papra creates an account for anyone
  Pocket ID lets through.
- The inbox feeds one organization, `services.papra.inboxOrganization`. Its
  `org_…` id is in the URL once the organization exists.
- OCR uses the `tesseract` CLI (deu, eng, bos), the same build paperless
  uses.

## Scanner (Brother ADS-1700W)

The scanner pushes to an SFTP-only sshd of its own on port 2022. It accepts
the `scanner` account only, chrooted to the inbox. The scanner's SSH client
offers only SHA-1 RSA host-key signatures (`ssh-rsa`) and rejects ed25519
host keys. That is why it gets a separate daemon with a 2048-bit RSA host key,
while the main sshd keeps the modern defaults. The account's password is
`services/document-inbox/scanner-password` in `secrets.yaml`, and its hash is
next to it.

In the scanner's web interface (`http://<scanner IP>`, the default password is
on the label on the device):

1. Update the firmware first (Brother's Firmware Update Tool).
2. Import sado's host key under Server Public Key (Network → Security on
   recent firmware; the menu may differ), from
   `/var/lib/document-inbox-sftp/ssh_host_rsa_key.pub`. It is generated on the
   first start of `document-inbox-sftp.service`.
3. Scan → Scan to FTP/SFTP/Network → create an **SFTP** profile:
   - Host: `sado.fritz.box` (or its IP, with a DHCP reservation)
   - Port: `2022`
   - Username: `scanner`, Auth Method: Password
   - Server Public Key: the one imported above
   - Store Directory: `/inbox`
   - File Type: PDF Multi-Page, 300 dpi, Duplex, Skip Blank Page on
4. Give the profile a shortcut on the touchscreen.

Paperless does its own OCR, so the scanner only needs plain PDF.

If SFTP ever fails, check `journalctl -u document-inbox-sftp`, which logs
negotiation failures verbosely. Scan to network (SMB) is the fallback. It
would need `server min protocol` lowered from SMB3, because it is unclear
whether this model can do more than SMB2.

## Not covered yet

- **No off-site copy of `flash/documents`.** Photos are pulled by kuchiki and
  lil-nas-x (`backups.photos`). Documents have only the pre-upgrade snapshots
  on sado's own pool.
