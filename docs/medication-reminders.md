# Medication reminders

Medication reminders are optional daily notifications. Open **Record Data >
Medications** and tap the bell to set them.

- **Times:** one to four daily times, shared by every medication. Each time is a
  local wall-clock time, so a reminder set for 8:00 AM fires at 8:00 AM after a
  daylight-saving change or a time-zone change.
- **Text:** every reminder reads "Medication reminder: Time for your scheduled
  medications. Tap to record a dose." It never names a medication, because
  notifications can show on a locked screen.
- **Tapping a reminder** opens the Medications list, where you record the dose.
- **Scheduling:** each time is one repeating local notification, so reminders keep
  coming without opening the app and use at most four of the 64 pending
  notifications iOS allows an app. Mood and stress reminders can use 56 of those
  slots. Activity reminders take whatever is left, up to 8, so with every kind of
  reminder on and four medication times, activity reminders get 4 slots.

- **Skip after a recorded dose:** off by default. When it's on, a dose of any
  medication recorded in the 2 hours before a reminder time skips that day's
  reminder. A dose at 11:00 PM skips a 12:30 AM reminder the next day. Because the
  times are shared, a dose of one medication skips the reminder for all of them.
- **How a skip is scheduled:** iOS can't skip one day of a repeating notification,
  so a skipped time is scheduled as one-time notifications for the following days,
  in the slots the other times leave free: four days with one time, one day with
  four. The app puts the repeating notification back the next time it opens after
  the skipped time, and checks again whenever a dose is saved, changed or deleted.
  If the app isn't opened before those days run out, that time's reminders stop
  until the app is opened again. Medication reminders still use at most four
  notification slots.

Reminders don't follow a medication's set frequency. [Dose schedule](dose-schedule.md) compares recorded
doses with each frequency after the fact. A reminder isn't medical advice; follow
your prescriber's instructions for when to take a medication.

The code is in `Common/Common/Utils/MedicationReminderScheduler.swift`,
`Samples/Samples/Utils/MedicationReminderService.swift` and
`Introspective/UI/RecordData/Medications/MedicationRemindersViewController.swift`.
Tests are in `MoodHealthTests/MedicationReminderTests.swift`.
