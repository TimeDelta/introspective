# Dose schedule

Open **Explore → Dose Schedule** to compare each medication's recorded doses with the
frequency set on it, over the last 4, 13 or 52 weeks. Everything is computed on-device
from the doses you recorded.

## What counts

- Each medication is checked against its own frequency, one full calendar period at a time:
  a day for "2 times per day", a calendar week for "3 times per week" and a calendar month
  for "1 time per month". A frequency per hour is checked per day, so "1 time per 8 hours"
  expects 3 doses a day.
- Only complete periods count. If a medication's start date falls partway through a period,
  that period is left out, so a medication started on a Wednesday isn't short for that Monday
  and Tuesday. The period still under way is shown as "so far" and isn't counted.
- **Recorded X of Y expected doses** caps each period at its expected doses, so two doses on
  Monday don't make up for none on Tuesday. Doses beyond a period's schedule are listed as
  extra doses instead.
- When fewer than one dose is expected per period, such as "1 time per 2 days" entered as
  0.5 per day, one period can't tell a missed dose from a dose on another day. For those,
  the whole window is capped once and no short periods are listed.
- Medications with no frequency, or with a frequency in seconds, minutes, quarters or years,
  are listed separately.
- Doses you took but didn't record count as missed. This is a record of what you logged, not
  medical advice.
