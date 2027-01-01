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
| `backups/` | root | nightly paperless export and papra database copy |

paperless's database and index stay on `flash/appdata/paperless`, papra's
SQLite database on `flash/appdata/papra`. Nightly copies of both go to
`backups/` (see [Backups](#backups)). Both datasets are snapshotted before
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

## Paperless AI

Paperless suggests titles, tags and types, and answers questions about the documents,
with the shared model (`llm.default`, on kon). To find the documents that matter for
that, it compares them by meaning. sado makes these embeddings itself with a small
multilingual model (`services.llama-cpp`, `modules/nixos/services/ai/llama-cpp.nix`),
on 127.0.0.1 only. They work without kon; suggestions and the chat do not.

- **Leave Administration > Configuration empty.** What is set there wins over the flake.
  A field that says "Overrides external" has such a value: clear it and save.
- The index is updated every night at 2:10. To build it now, or after changing the
  model: `sudo paperless-manage document_llmindex rebuild`. It takes 2 to 3
  seconds per page of text on sado, on the integrated GPU.
- German and English work well. Short questions in Bosnian often find the wrong document.

## Backups

`flash/documents` alone is enough to restore both managers, because their
databases are copied into it every night:

| Time | What | Where |
|---|---|---|
| 01:30 | `paperless-exporter`: every document plus its tags, correspondents and notes, in paperless's own import format (paperless stops for the run) | `backups/paperless/` |
| 01:45 | `papra-db-backup`: an online SQLite copy of Papra's database, kept only if its integrity check passes | `backups/papra/db.sqlite` |
| hourly | sanoid snapshots `flash/documents` (48 hourly, 30 daily, 12 monthly) | sado |
| 03:30 | kuchiki and lil-nas-x pull the snapshots with syncoid; they keep 24 hourly, 90 daily, 60 monthly and 10 yearly | `storage/personal/backup/sado-documents` |

The pulls are the same ones that copy `flash/photos`
(`modules/nixos/services/nas/pull-backups.nix`). sado's `syncoid-pull`
account may only send, so sado cannot delete or overwrite the copies. Only
sanoid's `autosnap_` snapshots travel. The pre-upgrade and hand-made
snapshots stay on sado, because nothing on the targets would prune them.

Restoring:

- **paperless:** on a fresh paperless, run
  `paperless-manage document_importer <copy of backups/paperless>`. The
  importer needs an empty instance, and it does not have to be the same
  paperless version.
- **papra:** stop papra, put `backups/papra/db.sqlite` at the
  `DATABASE_URL` path and the `papra/` folder back as
  `DOCUMENT_STORAGE_FILESYSTEM_ROOT`, then start it. The auth secret and the
  Pocket ID client are in sops.

To read a pulled copy on a target, clone one of its snapshots
(`zfs clone storage/personal/backup/sado-documents@<snap> storage/restore`)
and mount the clone, with `mount -t zfs storage/restore <dir>` if it
inherited `mountpoint=legacy`. The received dataset itself stays unmounted,
so a pull never meets a mounted filesystem.
