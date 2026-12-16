# Activity recording

Tap an activity in **Record → Activities** to start it now, or to stop its most
recent running instance now. This keeps the existing one-tap behavior. Different
activities can run at the same time.

## Earlier times and switching

Swipe left on an activity and choose **Time / Switch**. **Start earlier…** and
**Stop earlier…** offer 5, 15 or 30 minutes ago and **Choose time…**, which opens
the existing date picker. A stop cannot precede that instance's start.

**Switch from…** or **Switch to…** ends one selected running activity and starts
the destination at the same instant, either now or at an earlier time. When
several activities are running, choose which one to end; the others keep running.
In **Switch to…**, use search to find a stopped activity by name, then choose the
switch time.
Both sides save together. Switching does not create another running instance
when the destination is already active. Existing auto-ignore and auto-note
settings still apply.

An explicit **N units ago** estimate clears every lower unit: minutes clear
seconds and fractions, hours also clear minutes, days use the local day's first
valid instant, and seconds clear fractions. Calendar arithmetic respects the
selected calendar and time zone, including daylight-saving changes. **Now**
retains full timestamp precision. The existing shared picker's manual-edit,
**Now**, **Last** and unchanged-value rules remain as described in
[Timestamp precision](timestamp-precision.md).

The Siri **Start activity X ago** action applies the requested offset and accepts
the supported singular or plural unit names. It no longer substitutes the last
activity's end time. The separate **Start activity from end of last** action keeps
that behavior.

## Undoing an activity action

The bottom toolbar offers **Undo** after a Start or Stop row tap, a **Time /
Switch** action, ending a timer or recording a past activity in Activity Review,
a Split, a Merge, a Copy, or a shared-time adjustment. The toolbar is available in
Activities and Activity Review. After Split it also appears in Results or
Timeline. Start and Stop take a single tap.
Undo restores the original stored timestamps, recording metadata, notes and tag
links, and leaves other running activities alone. It also restores a short
activity removed by auto-ignore. Undo does not open another Auto-Note editor.

The action is available during the current app session and can be undone once.
The next undoable action replaces it. Bulk stops and quick creation clear the
prior action. If an affected record now has saved or pending edits,
has been deleted, or its activity has restarted elsewhere, Undo reports the
conflict and preserves the newer data. Undo keeps the lower-unit zeroing rules
for explicitly backdated times. Undoing Split restores the original saved record
and removes the second part together. Edits or deletion of either part prevent
Undo from overwriting the newer history. It does not open another note editor.

## Splitting a recorded activity

Open an existing activity record from Activity Review, the Timeline or results,
then tap **Split…**. Save any edits to the original record before opening Split.
The form previews the two parts with a midpoint split time, rounded down to a
whole minute when that remains inside the interval, and the original activity
selected for the second part. Choose another activity for the second part if
needed, then tap **Split** to save both parts together.

Tap **Split time** for 5, 15 or 30 minutes ago, or **Choose time…**. Estimates in
minutes clear seconds and fractions, using the same backdating rules as recording.
The split must be strictly inside the original interval. A running record keeps
its second part running; other running activities keep their own times.

The first part keeps the original start, and the second keeps the original end,
including their exact stored precision and recording metadata. Both keep the
original notes and tags. Explicit short parts are retained even when automatic
short-activity ignoring is enabled. Canceling leaves the saved record unchanged.
If the original record changes or is deleted while the form is open, saving is
refused so it cannot overwrite the newer record. A successful split replaces the
previous Undo action and returns to the record list. Tap **Undo** to restore the
original exact timestamps, metadata, notes and tags and remove the second part.
Results reruns the current query after splitting or undoing; its filters remain
in effect. A failed split or Undo keeps the previous successful action available.

## Copying a completed activity

In Activity Review, swipe left on a completed record and choose **Copy…** to
reuse its activity, note and additional tags. The original stays unchanged.
Choose a new **Start**; **End** then suggests the original elapsed duration when
that would end in the past. Adjust End if needed, or choose it first. Save stays
disabled until both times form a positive interval ending at or before now.

The form previews the original details and new interval before **Save**. The new
record gets its own identity and is recorded as an Introspective entry with
fresh recording metadata. It keeps the original note verbatim and its additional
tag links, including when the original was imported. Review opens the new start
day after saving so the copy is immediately visible. Short explicit copies are
retained, and the activity's Auto-Note setting still opens the new note editor.
Going back leaves the history unchanged.

A copy cannot overlap another saved record of the same activity, including its
original. Exact touching is allowed, and other activities may overlap. Saving
rechecks current records and refuses stale source details or affected pending
edits; it does not save or discard unrelated work. A repeated Save cannot create
another copy at the same time.

Start and End offer the existing minute estimates and date picker; End also
offers **Now**. Explicit estimates keep lower units zeroed. An automatically
suggested End preserves the original elapsed duration, including its seconds and
fractions; explicitly editing End uses the shared picker rules. This copies an
elapsed duration, not a guessed local clock-time range on another calendar day.

**Undo** removes only the new copy. Later saved edits to the completed original
remain independent. Editing the copy, changing required references or starting
an affected activity elsewhere can prevent Undo from overwriting newer history.

## Adjusting a shared activity time

If you remember a switch happened earlier or later, open Activity Review, swipe
left on either record and choose **Adjust time…**. The first record's end must
already equal the next record's start exactly. If several records meet there,
choose the previous or next boundary using the activity names, times and notes.

The form previews both records around their shared time. Choose 5, 15 or 30
minutes ago, or **Choose time…**, then tap **Save**. Minute estimates clear seconds
and fractions using the existing backdating rules. The shared time must leave
both records with positive durations; a running second record must still begin
before now. Save stays disabled for an unchanged time or an interval endpoint.

Both sides change together. Each record keeps its own activity, source, notes
and tags, and the original outer timestamps and recording metadata stay exact.
Different activities or recording sources are allowed. A running second record
keeps running, and other overlapping records are unchanged. Explicit short parts
are retained and Auto-Note is not opened. Going back leaves both records alone.

**Undo** restores both original shared times and metadata without replacing
either record. Changed, deleted or pending edits to either record prevent
overwriting newer history. Records with a gap or overlap can still be corrected
in their individual editors; this action adjusts an existing shared time.

## Merging adjacent activity records

In Activity Review, swipe left on a recorded or running entry and tap **Merge…**.
Records can merge when they share the same activity and recording source and
the earlier end is exactly the later start. Gaps and overlaps remain separate.
If several neighbors qualify, choose the previous or next record you intended.

The preview shows both original intervals, the combined interval, and the notes
and tags to keep. Tap **Merge** to save, or go back to leave the records separate.
The combined record keeps the exact first start and last end, including their
original recording metadata. Different notes are kept verbatim in chronological
order, separated by a blank line; exactly identical notes appear once. Tags from
both records are kept. Other overlapping records keep their own times.

If the second record is still running, the combined record continues from the
first start. Short explicit records are retained and Auto-Note is not opened.
A successful merge replaces the previous Undo action. **Undo** restores both
original intervals, notes and tag sets together, provided the merged record and
its references have not changed. A stale Stop for the removed running record
cannot stop the merged or restored timer. Changed or deleted records and pending
edits prevent saving over newer work. Merge uses existing timestamps, so it does
not round boundaries or alter backdating precision.

## Home and Lock Screen widgets

Add the **Activity** widget, then edit it to choose a saved activity. Small and
medium Home Screen widgets and rectangular or circular Lock Screen widgets offer
Start or Stop for that activity. The rectangular and Home Screen layouts display
elapsed time while it runs. The medium widget also offers switching from other
running activities.

On iOS 18 or later, add the **Activity** control to Control Center or a Lock Screen
control slot, then select its activity. The control starts or stops the selected
activity. Add several widgets or controls to keep different activities available.

Recording requires device authentication. Widget content is privacy-sensitive.
Open Introspective once after installation or a database update: extensions use
the existing app-group store and do not initiate model migrations. An unavailable
or deleted selection must be chosen again. An old Stop button refers to its
original running instance and cannot stop a later restarted timer.

Activities have their own **ActivityWidget** extension, separate from
**MoodCheckInWidget**. Its bundle identifier is
`com.bnova.Introspective.ActivityWidget`, using the existing `group.Introspective`
app group. Distribution signing must provision that extension and app group.
The existing mood widget retains its original target and configuration.

When an activity is configured to ask for a note after stopping, Stop or Switch
from a widget or control opens its note editor in Introspective after saving.
Otherwise recording stays in the widget or control.

## Reviewing a day and catching up

Open **Review Activities** from the Timeline to review its selected day, or
**Review** from Record → Activities to start with yesterday. Use Today,
Yesterday, the date chooser, or the day arrows to move between dates.

Choose **Start activity…** and select a stopped activity to start its timer at
the current time. The review stays on the selected date, and other timers can
keep running. **Undo** removes the new timer. In an activity-focused review,
choose **Show All Activities** to see the start action.

Choose **Record past activity…** to add a completed activity on the selected
day. Pick a saved activity and set its start and end before tapping **Save**.
You can add an optional note in the same form. The new entry can overlap other
activities, including running timers. If the same activity already has a record
covering any of that time, choose a separate interval. Short entries are kept.
**Undo** removes the new entry and its note.
Auto-Note opens the note editor if you leave the note blank.

Activity Review shows a short preview of each saved note under its activity's
time. Open the record to read or edit the full note.

**Still running now** includes timers that started on earlier days. Select one
and choose **End earlier…** to finish it at the time it actually ended. Only that
saved instance is stopped; other activities can keep running. **Stop now** and
the existing record editor are also available.

Choose **Switch now…** from a running timer in Activity Review and select a
stopped activity. Selecting the destination ends the chosen timer and starts
the destination at the current time, even while reviewing an earlier date.
Use **Undo** in Activity Review to reverse the switch.

**No activity recorded** lists intervals with no saved coverage. These intervals
are unknown time. Tap the number of unrecorded intervals to jump to the first gap.
Select one, choose a saved activity, and save the portion you
remember. Start and end default to the exact neighboring record timestamps or
the local day's boundaries. Accepting those defaults preserves their precision;
explicitly changing a picker value uses the existing lower-unit zeroing rules.
The form checks for newly recorded overlaps before saving. Short explicit
catch-up records are retained even when automatic short-activity ignoring is
enabled. Add a note in the form to save it with the activity, or leave it blank
to use the activity's Auto-Note setting. Tap **Undo** after saving to remove the
new entry and refresh the unrecorded time.

Choose **Use part of this gap** for the first or last 5, 15, or 30 minutes when
that duration fits. Each choice measures the exact duration from the original
gap boundary. Review the start and end before tapping **Save**, or choose
**Whole gap** to restore the original bounds.

The activity chooser puts **Around this gap** and **Recent** above **All activities**.
Around this gap shows activities ending exactly at the gap's start or beginning
exactly at its end. An activity on both sides appears once with both labels;
overlapping neighbors can each appear. Recent offers up to five other activities
in order of their most recent recorded start, using the current saved names.
Searching covers the full list. These choices are suggestions: selecting one
sets the activity in the form, and you still tap Save to record it. Selection
leaves both interval timestamps unchanged.

Overlapping activities remain separate entries. Gap calculations use their
combined coverage, respect local calendar days and daylight-saving changes,
and stop at now when reviewing today. A complete day is optional.

## Comparing activity weeks

In Activity Review, tap the chart button labeled **Compare weeks**. It compares
the seven complete calendar days through the selected day with the seven days
before them. If Today is selected, the comparison ends yesterday.

The summary shows how much time had any activity recorded in each week, followed
by time for each custom activity. Overlapping records of the same activity count
once. Different activities can overlap, so their individual totals can add up
to more than the recorded time. A running timer contributes only within the
week being measured. **No entries** means there is no recorded time for that
activity in the period.

Tap an activity to see its recorded time on each day of both weeks. Tap any day
to return to Activity Review for that date, where you can check the original
records or fill an unrecorded interval. Each daily total uses the actual local
day boundaries, including shorter or longer daylight-saving days.

## Optional activity reminders

Open **Reminders** from Activity Review. Reminders start off; enabling them
requires notification permission. Choose 30 minutes, 1 hour, 2 hours (default),
or 4 hours, then tap Save.

Each running instance gets a generic **Still doing this?** notification without
its activity name or notes. **Continue** keeps its original start and schedules
another prompt after the chosen interval. **Stop now** ends only that instance,
applying its normal auto-ignore and Auto-Note settings. **End earlier**, or
opening the notification, opens that record for review. Notification recording
actions require authentication.

Ignoring a prompt does not create repeated reminders. A timer first discovered
after its interval gets a full interval from that refresh rather than an
immediate prompt. Activity reminders use at most eight pending notification
slots and preserve existing mood, stress and other notifications. Turning them
off removes their requests. Recording from the app, widgets, controls or Siri
refreshes the schedule; exact saved identities protect restarted timers from
old actions.

## Validation

Run `python3 scripts/test-activity-backdating.py` with Swift available to execute
the actual Foundation helper and the same backdating tests used by native CI.
These cover lower-unit zeroing, unit names, invalid input, calendar boundaries,
daylight-saving transitions and days without a midnight.

`ActivityQuickRecorderTests` exercises SQLite persistence, atomic switching,
concurrent activities, stale buttons, auto-ignore and auto-note, timestamp and
source preservation, legacy display-time conversion, and save-failure rollback.
Run `python3 scripts/test-activity-day-review.py` for the actual day model,
contextual gap choices and persisted notification routes, and
`python3 scripts/test-activity-reminders.py` for the reminder preferences and
one-prompt planning rules. These scripts share
their production sources and test cases with native CI.

Native SQLite tests also exercise fresh gap checks, exact neighbor timestamps,
pending edits, fresh neighbor choices and recent ordering, reminder actions,
scheduling races and authorization settings. The UI suite covers filling a gap,
explicit contextual selection, searching all activities, ending one of several
running timers, and reviewing overlaps. `ActivitySplitServiceTests` exercises
atomic splitting, original metadata, short parts, stale or pending changes and
save-failure rollback. `ActivitySplitUITests` covers completed and running splits,
choosing the second activity and canceling.
`ActivitySplitUndoTests` checks exact original restoration, both-part conflicts,
unrelated pending edits, one-time receipts and failed-save rollback. Its UI cases
cover completed and running Undo and preservation of a later note edit.
Native and UI tests require macOS/iOS.
`ActivityMergeServiceTests` covers exact adjacency, raw metadata, verbatim notes,
tag unions, fresh and pending changes, atomic saves, Undo and stale actions.
`ActivityMergeUITests` covers preview/cancel, explicit neighbor choice, completed
and running merges, concurrent timers and Undo.
`ActivityBoundaryServiceTests` checks exact shared times, both-side metadata,
no-op and invalid requests, conflicts, atomic saves and Undo.
`ActivityBoundaryUITests` covers completed and running adjustments, lower-unit
zeroing, cancellation, explicit neighbor selection and Undo.
`ActivityCopyServiceTests` checks fresh copies, exact content/provenance,
same-activity overlaps, pending and stale data, atomic saves and independent Undo.
`ActivityCopyUITests` covers copying details with suggested End, manual overrides,
duplicate refusal, cancellation, allowed overlaps and Undo.
Physical widget,
Lock Screen, cold-launch and notification checks remain **not executed** in the
Linux workspace; use the [device smoke procedure](activity-widget-device-check.md)
and record results against the installed build.
