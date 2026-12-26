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

Reminders don't check whether a dose was already recorded, and they don't follow a
medication's set frequency. [Dose schedule](dose-schedule.md) compares recorded
doses with each frequency after the fact. A reminder isn't medical advice; follow
your prescriber's instructions for when to take a medication.

The code is in `Common/Common/Utils/MedicationReminderScheduler.swift` and
`Introspective/UI/RecordData/Medications/MedicationRemindersViewController.swift`.
Tests are in `MoodHealthTests/MedicationReminderTests.swift`.
