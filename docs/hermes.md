# Hermes (assistant)

[Hermes Agent](https://github.com/NousResearch/hermes-agent) runs scheduled jobs,
such as a morning summary, and answers on Telegram. It runs on sado and uses the
model on kon (Splash). `modules/nixos/services/ai/hermes.nix` configures it.

## What it may do

Anything Hermes reads, such as the title of an appointment, can contain
instructions that the model then follows. The limits therefore do not rely on
the model:

- no shell, files, browser or web access, only Yuvomi and its own schedule
- a Yuvomi token that can only read
- Telegram messages from one account only, all others are refused

Messages pass through Telegram's servers, which can read them. Decide again
where they should go before giving Hermes access to mail.

## Setup

1. In Telegram, create a bot with [@BotFather](https://t.me/BotFather), and ask
   [@userinfobot](https://t.me/userinfobot) for the ID of your account.
2. In Yuvomi, create a token under Settings → API Tokens. Limit it to **read**
   for calendar, tasks, shopping and waste collection, with an expiry date.
3. Add all three with `just secrets`:

   ```yaml
   services:
     hermes:
       telegram-token: ...
       telegram-user-id: "..."
       yuvomi-token: ...
   ```

4. Set `services.hermes-agent.enable = true;` on sado and deploy.
5. Send the bot a message, so that it is allowed to write to you.

## The first job

Tell the bot, for example:

> Every day at 7:00, send me today's appointments, open tasks that are due, and
> tomorrow's waste collection. Use the yuvomi toolset and low reasoning effort.
> If there is nothing, answer only [SILENT].

Hermes asks for confirmation. The job must name the `yuvomi` toolset: without
one, jobs cannot use MCP servers. `/cron` lists and changes the jobs.

The jobs and conversations are in `/var/lib/hermes`, which is not backed up.

## Updates

The flake input is pinned to a release. To update, edit the tag in `flake.nix`.
