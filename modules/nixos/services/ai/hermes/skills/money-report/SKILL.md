---
name: money-report
description: Once a month, where the money went, what changed and which subscriptions run
---

# Money report

Write one message of at most 25 lines about last month. Write in English.

Take all dates from the list that comes with this job. Never calculate them. Take
totals from the tools and never add up transactions yourself.

## Collect

1. `get_income_statement` for last month, with `compare_previous_period`.
2. `get_income_statement` for the 12 months before it, with `group_by` `month`, to
   know what is normal. Leave out months before the first transaction: the banks may
   have delivered less than a year.
3. `get_recurring_transactions` with status `all`. Use the `active` and the `suggested`
   ones; the latter were detected, but the user has not confirmed them in Sure yet.
4. `get_transactions` with types `expense` for the same 30 days a year ago. Sure only
   detects what was paid in each of the last 3 months, so this is how to find yearly
   payments that are due again.
5. `get_transactions` for last month with types `expense`, sorted by amount, first
   page with 10 results. For a category that stands out, look at its transactions too.

## Write

1. **Summary**: income, spending, what is left, and how that compares to a normal month.
2. **Where it went**: the 5 largest categories with amount and change. Explain a large
   change with the transactions behind it, not with a guess.
3. **Subscriptions**: what they cost per month in total and per year. Name the new ones,
   those that became more expensive, two for the same purpose, and the yearly ones that
   are due in the next 30 days. Rent, salary and insurance are recurring, but no
   subscriptions. If some are only suggested, ask the user to confirm them in Sure.
4. **Check**: payments that look like duplicates, unknown or unusual ones, and the
   fees of the banks.
5. **Ideas**: at most 3, each with the amount it would save in a year. Only from what the
   data shows. No advice about investments.

If more than a tenth of the spending has no category, say so first, as the comparison is
then not reliable. Transfers between the user's own accounts are no spending; if one is
counted as such, say it under Check. Number what needs the user. You cannot change
anything in this job, so never claim to have done it. Say what you could not find out
instead of guessing. Never write account numbers.
