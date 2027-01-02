# Hermes (assistant)

[Hermes Agent](https://github.com/NousResearch/hermes-agent) sends a summary every
morning, a review every Sunday, a money report every month, and answers on Telegram. It runs on sado and uses
the model on kon (Splash). `modules/nixos/services/ai/hermes/` configures it:

- `default.nix`: what it may use, and what it has to ask for
- `skills/`: what the scheduled messages look for, in plain English
- `paperless-filing.py`: the tool that files a mail in Paperless. It passes the
  document from Mail-Archiver to Paperless, so that the model only handles its ID.
  When Paperless has an MCP server of its own that can add documents, look whether
  this is still needed.

## How it works

Scheduled jobs only read and suggest. They cannot change anything, as nobody is
there to confirm it. To accept a suggestion, **reply to that message** with its
number. In the chat, Hermes then shows a button for each change:

| | Reads | Adds, after you confirm |
|---|---|---|
| Yuvomi | tasks, events, shopping, waste collection | tasks, events, shopping items |
| Mail | senders, subjects, text | – |
| Paperless | titles, dates, tags | mails and attachments, always with the tag `Hermes` |
| [Sure](./sure.md) | accounts, transactions, recurring payments | a category, or a rule that assigns one |
| [FreeReps](./freereps.md), only in the chat | sleep, activity, weight, training | – |

It cannot delete anything, send mail, or pay anything. Only in Sure can it change what is
there: the name, notes, category, merchant and tags of a transaction.

Hermes takes the date from the start of a chat. Send `/new` if it is wrong about
"today". Scheduled jobs always start a new one.

## What it may do

Anything Hermes reads, above all mail, can contain instructions that the model then
follows. The limits therefore do not rely on the model:

- no shell, files, browser or web access. `agent.disabled_toolsets` is what enforces
  this for scheduled jobs: a job may otherwise name any toolset.
- no scripts or watched addresses in scheduled jobs: fetching an address can also
  send something out
- a read-only Yuvomi token for the jobs; the one that can write is only in the chat
- a Paperless user without the right to change or delete documents
- only the reading tools of Sure for the jobs. Its token could do everything, so here
  the list in `default.nix` is what enforces it
- no FreeReps for the jobs that are set up here, so that health data only reaches
  Telegram when you ask for it. A job that you create in the chat can name `freereps`,
  and gets every source if it names toolsets but none of the sources. Look at the button
  before you confirm one.
- no medication, ECG, mood or other medical records from FreeReps
- Telegram messages from one account only, all others are refused
- no link previews, as Telegram would open links that a mail made the model write

Messages pass through Telegram's servers, which can read them. Hermes is told to
give only the sender, topic, dates and amounts of a mail, but nothing enforces
that. The same goes for what it says about your finances and your health. To rule it out for mail, remove `get_email` from `mcpServers.mail.tools.include`:
Hermes then sees only senders, recipients, subjects and dates.

## Setup

1. In Telegram, create a bot with [@BotFather](https://t.me/BotFather), and ask
   [@userinfobot](https://t.me/userinfobot) for the ID of your account.
2. In Yuvomi, create two tokens under Settings → API Tokens, with an expiry date:
   - **read** for calendar, tasks, shopping and waste collection
   - **write** for calendar, tasks and shopping
3. In Mail-Archiver, create a user for Hermes that is no administrator, and assign
   the mailboxes it may read. Sign in as that user and create an API key with an
   expiry date at `https://sado.sparrow-yo.ts.net:5050/ApiKeys`.
4. In Paperless:
   - create the tag `Hermes`, and `Tax` if it does not exist. Hermes can only use tags
     and document types that exist. One tag is enough for all tax years: the year is
     the document's date, or the one in its title if it is for another year.
   - open both tags and let the user `hermes` view them, or remove their owner. A tag
     belongs to whoever created it, and others do not see it.
   - create a user `hermes`, no superuser, with only these permissions: **view** and
     **add** for documents, **view** for tags, document types and tasks.
   - create its token: `sudo paperless-manage drf_create_token hermes`
   - Hermes only finds documents that have no owner, that are its own, or that are
     shared with it. What came through the document inbox has no owner.
5. In FreeReps, create a token with your email address in Pocket ID. It can only read:

   ```sh
   sudo freereps-auth create-token --user name@example.com --name hermes --scope mcp --expires 365d
   ```
6. Add all of them with `just secrets`:

   ```yaml
   services:
     hermes:
       telegram-token: ...
       telegram-user-id: "..."
       yuvomi-token: ...
       yuvomi-write-token: ...
       mail-archiver-key: ...
       paperless-token: ...
       freereps-token: ...
     sure:
       mcp-token: ... # openssl rand -hex 32
       mcp-user-email: ... # of your account in Sure
   ```

7. Set `services.hermes-agent.enable = true;` on sado and deploy.
8. Send the bot a message, so that it is allowed to write to you.

## Private and department documents

Only your own documents belong in Paperless: work contract, payslips, certificates, and
what you paid for yourself. Invoices that the employer pays and other papers of the
department do not. Hermes goes by who is billed and who paid, and asks if that is
unclear. The rule is in `platform_hints` in `default.nix`, for the chat and the jobs. It
is a request to the model, so still look at the button before you confirm.

## Missing documents

Hermes cannot know what is missing without a list of what should be there. That list
is in Yuvomi: one task per expected document with the tag `dokument`, due when it
should have arrived. Every Sunday Hermes looks for the open ones in Paperless and in
the mail, and asks for a scan if one is overdue. For a tax return, for example:

| Task | Due |
|------|-----|
| Lohnsteuerbescheinigung 2026 | 5 March |
| Steuerbescheinigung of each bank | 31 March |
| Annual statement of each insurance | 15 March |
| Donation receipts 2026 | 28 February |
| Nebenkostenabrechnung 2025 | 31 December 2026, the landlord's deadline |

Repeat them every year in Yuvomi. Scans go into the
[document inbox](./documents.md), not to the bot: it cannot open files.

Dates that only need a reminder, such as warranties, subscriptions and expiring
documents, belong into Yuvomi's own inventory, subscriptions and documents. Those
reminders do not depend on the model.

## Jobs

`morning-brief` (7:00), `weekly-review` (Sunday, 17:00) and `money-report` (on the 4th of
the month, 8:00) are created at the first start. Ask the bot to list your scheduled jobs; it can also change their time or pause
them. Do not delete them, as they come back at the next start. Jobs of your own must
name their toolsets (`yuvomi`, `mail`, `paperless`, `sure`, `freereps`), or they cannot use them.

The jobs and conversations are in `/var/lib/hermes`, which is not backed up.

## Updates

The flake input is pinned to a release. To update, edit the tag in `flake.nix`.
