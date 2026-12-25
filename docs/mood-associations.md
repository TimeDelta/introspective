# Mood links

**Explore → Mood Links** lists which recorded activities and medications tended to go with a higher or lower mood, on the same day or on the next day, over the last 90, 180 or 365 local calendar days. Everything is computed on-device from your own records. The results are associations within one person's records. They do not show that one thing causes another.

## What is compared

- **Mood** is each day's average position on its rating scale. Zero is the scale's minimum and one is its maximum, so 2 on a 0–4 scale counts as 0.5 and 75 on a 0–100 scale counts as 0.75. Ratings outside their scale or with an invalid scale are left out.
- **Activities** are the minutes recorded for each activity on each day. An activity that crosses midnight counts its minutes on each day it covers. A running activity counts up to now.
- **Medications** are the number of doses recorded for each medication on each day.
- A day is **tracked** when it holds any mood, activity time or dose. On a tracked day, an activity or medication with nothing recorded counts as zero. Days with no records at all are left out, not counted as zero, because nothing shows whether anything happened that day.
- **Same day** pairs each day's value with that day's mood. **Next day** pairs each day's value with the following day's mood.

## The statistics

For each activity or medication at each lag:

1. The **correlation** is Pearson's r between the daily values and the daily moods, over the days that have both.
2. Daily values carry over from one day to the next, which makes them less independent than their count suggests. The **effective number of days** uses Bartlett's adjustment, n (1 − ρ₁ρ₂) / (1 + ρ₁ρ₂), where ρ₁ and ρ₂ are each series' correlation with itself one day later. It is never more than the number of paired days.
3. The **p-value** is two-sided, from Student's t with the effective number of days minus two degrees of freedom.
4. The **95% interval** uses Fisher's z with standard error 1 / √(effective days − 3).
5. Testing many activities and medications at two lags finds some links by chance, so the screen shows **Benjamini–Hochberg adjusted p-values** across every link tested together. Links with an adjusted p-value of 0.10 or less are listed first as clearer links.

A link needs at least 14 days that have both a value and a mood, some variation in both, and more than three effective days. Anything with less is listed under **Not enough days to compare**.

## Limits

- One person's records can't separate a cause from something that happens alongside it. For example, more walking on good days may come from feeling well, not the other way round.
- Correlation measures straight-line association only, and one or two unusual days can move it.
- Missing records, such as a dose taken but not logged, read as zero on a tracked day.
- Apple Health data such as sleep and steps isn't included yet.

Regression coverage in `MoodHealthTests/MoodAssociationAnalyticsTests.swift` checks the correlations, effective days, p-values, intervals and adjusted p-values against an independent numpy and scipy computation, plus midnight-crossing activities, next-day pairing, untracked days, invalid ratings and future records.
