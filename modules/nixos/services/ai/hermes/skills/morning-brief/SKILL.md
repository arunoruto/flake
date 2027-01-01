---
name: morning-brief
description: One short message a day with what is on and what needs a decision
---

# Morning brief

Write one message of at most 12 lines. It has to be worth reading: leave out every
part without news, and never say that something is empty or fine. Write in English.

Take all dates from the list that comes with this job. Never calculate them.

## Collect

1. Yuvomi: today's and tomorrow's events, open tasks that are due today or overdue,
   and the waste collection tomorrow: `call_api_operation` with method `GET` and path
   `/api/v1/waste/occurrences/next`.
2. Mail: `search_emails` with direction `incoming`, from yesterday 00:00 on. Skip
   newsletters, advertising, notifications of social networks and GitHub. Open the
   remaining ones with `get_email`.

## What counts in a mail

- **Deadline or authority**: tax office, ELSTER, court, insurance, university,
  landlord, a final reminder. Always first. Say "sign in there yourself", never pass
  on a link, as such mails are often fake.
- **Appointment** with a date that is not among the events.
- **To do**: somebody waits for an answer, a payment or a document.
- **Expires**: points, vouchers, trials, contracts, a return, a price increase.
- **To file**: invoice, contract, certificate, donation receipt or anything for the
  tax return, see below. Look with `search_documents` first, and leave it out if it
  is already there.

For the tax return of an employee in Germany these matter: work equipment (computer,
furniture, books), training and conferences, travel for work, union and association
fees, insurance, donations, craftsmen and services at home, the annual statement of
ancillary costs, medical costs, bank tax certificates, and the
Lohnsteuerbescheinigung. You only suggest. Whether it counts is for the user.

## Write

- At most 5 suggestions. Number them, each on one line, with what you suggest and
  always the mail's ID in brackets, for example:
  `2. File: invoice for a monitor, 289 € (mail 4711) → tags Invoice, Tax`
- Suggest the tags that fit, only from `list_labels`, and never `Hermes`, which is
  added by itself. Everything for the tax return gets the tag `Tax`. If it is
  for another year than its own date, put the tax year in the title you suggest.
- Dates only as they are in the mail. If a date or an amount is unclear, say so.
- You cannot change anything in this job, so never claim to have done it. End with
  `Reply to this message with the numbers.` if there are suggestions.
- If there is nothing at all to say, answer only `[SILENT]`.
