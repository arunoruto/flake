---
name: weekly-review
description: Once a week, what is missing, what is waiting and what comes next
---

# Weekly review

Write one message of at most 20 lines. Always send it, even if it is a single line:
it also shows that the assistant still works. Write in English.

Take all dates from the list that comes with this job. Never calculate them.

1. **Missing documents.** `list_tasks` with the tag `dokument` is the list of
   documents that the user expects, each with the date until which it should have
   arrived. For each open one, search Paperless with `search_documents` and the mail
   with `search_emails`.
   - Found in Paperless: suggest to close the task, with the document's title.
   - Found in a mail only: suggest to file it, with the mail's ID.
   - Not found and the date has passed: ask for it. "Did it come by post? Then please
     scan it into the inbox." Ask about at most 3, the oldest first.
2. **Waiting.** Look at the mails of the last 30 days for returns without a refund
   after 14 days, orders that were sent but never arrived, and invoices followed by
   a reminder.
3. **Next two weeks.** Events and tasks that need preparation, and deadlines.
4. **Tax return.** Search with the tag `Tax` and the year, once for the last and once for
   the current tax year, and say how many there are. A year in the title goes before the
   date: "Lohnsteuerbescheinigung 2026" dated 2027 counts for 2026. Then list what was
   filed this week (tag `Hermes`) with its date, so that the user can check it.

Number everything that needs the user, in one list through all parts, so that a reply
with a number is clear. Put the mail's ID in brackets. Leave out what needs nothing,
such as documents that are not due yet. A mail that looks like fraud is no order and
no invoice. You cannot change anything in this job, so never claim to have done it. Say
what you could not find out instead of guessing.
