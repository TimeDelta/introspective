# Introspective: A data-driven approach to introspection

## Contents
- [What is this?](#what-is-this)
- [Introduction](#introduction)
- [The dangers of doing this wrong](#the-dangers-of-doing-this-wrong)
- [Choosing the right recording method](#choosing-the-right-recording-method)
- [Features](#main-features)
- [Getting Started](#getting-started-with-contributing)
- [Dependencies](#dependencies)
- [Build Targets](#build-targets)
- [Tests](#tests)
- [Future Plans](#future-plans)
- [Privacy Policy](#privacy-policy)

## What is this?
Introspective is an iOS app that is focused on both mental and physical health. It is a new way to explore your health data. It allows you to write custom (easy-to-understand) queries against your data and create custom graphs that can show the relationship between different pieces of your health data. Self-tracking, as it is sometimes called, has a lot of potential value to offer. This tool helps you harness that value. It is available to download for free on the App Store at https://apps.apple.com/us/app/introspective/id1521706312

## Introduction
What if a doctor had actual data available to customize the care of each individual to their specific needs, even if the patient doesn’t know what their needs are? Self-tracking is a recent trend that has seen a lot of purported benefit anecdotally. This data has a tremendous amount of potential value in the form of helping behavior modification therapy, reducing reliance on population statistics, reducing reliance on medications and even for preventative care. Current patient doctor interactions, especially in the field of psychiatry, are driven by the patient’s memory. There has long been research available to show how fallible human memory is but until self-tracking, there was not a better way. Imagine going to the doctor and just showing them a dashboard on your phone instead of spending 5-10 minutes answering a standard questionnaire. Imagine an app that could help autistic children gain emotional independence. Imagine screening for bipolar, seasonal affective disorder and other mood disorders. Imagine monitoring mood journals for suicidal ideation. For psychiatry in particular, this data could also allow the doctor to spend more time with each patient by providing them with a sort of dashboard for checkup appointments based on a patient’s diagnoses instead of them having to spend 5-10 mins asking each ongoing patient every time how they’ve been feeling over the past x months, etc (Importantly, this data would not have to be transmitted to the doctor because the patient can bring the device and show it. That avoids sending the data to the provider, but it does not by itself settle every privacy obligation: HIPAA covers health care providers, health plans and their business associates, not a consumer app like this one, while the FTC's Health Breach Notification Rule applies to many health apps that HIPAA does not cover). This data can also be used for “augmented” introspection for an individual with lower than average emotional intelligence by automatically looking for trends in their mood across activities / days of the week, etc. and prompting them with questions of why they think the found correlations might be, as well as other appropriate questions. This would prep the patient to be thinking about things in between appointments. Not only would this be a better patient outcome, allowing them to have more independence and be better able to communicate their needs, but it would also reduce the amount of financial burden on insurance companies and the time burden on medical staff by increasing the efficiency of time spent by a therapist / counselor, allowing for both a reduction in the amount of time they need to spend with the patient and faster outcomes. The value of these and other preventative measures based on the tracked data is compounded even more when you consider the current shortage of doctors in the US and other countries.These are all possible.

## The dangers of doing this wrong
### Distorted data: tracking bias
### Normal biases
See https://commons.wikimedia.org/wiki/File:The_Cognitive_Bias_Codex_-_180%2B_biases,_designed_by_John_Manoogian_III_(jm3).png for other types of cognitive bias
### This is not a replacement for doctors or for the type of population studies done for medications, merely a supplement.

## Choosing the right recording method
There are many things to consider when choosing a recording method. For most people, your phone is going to be your new best friend. For those of you wanting to use a more analog approach, this section won’t be useful. If you’re still reading, you’ll want to find an app for recording (even if it’s just a spreadsheet in Numbers / Excel). The priorities I’ve fleshed out for choosing an app, their order and justifications for them are listed below.
1. Privacy - Without privacy, there is risk of degradation to the individual’s amount of honesty with themself when they look back on their data. Without honesty, this method is useless.
1. Exportability / Backup - This is critically important if you are using multiple apps for recording and want to have any hope of correlating different pieces of data together. Beyond that, I’ve also lost data multiple times before due to either a bug in an app or losing my phone, etc. It sucks, especially when you’re in the middle of an experiment. If an app allows you to export your data (as a CSV, to Apple Health, etc.), at least you won’t lose that data if you export it on a regular basis.
1. Importability - Similar reasoning to the exportability / backup but it’s really nice to be able to import lost data back into the app or data from a different app if needed in order to check data correlations.
1. Ease of recording - In my experience, if it’s not extremely easy (< 3-5 secs in my experience) to record something, you will be less likely to record it with high frequency. This makes it harder to build a habit and it makes the data less useful. I highly recommend taking the time to set up your phone’s personal assistant to understand custom voice commands for recording things. This makes my life so much easier and has even made it feel less rude to observers that I frequently use my phone during a conversation because they know that I’m tracking something medical instead of playing with my phone because I’m bored or something.
1. Ease of analyzing - I put this below ease of recording because (again speaking from experience), once you have the data, there is extra incentive to analyze the data in order to avoid having wasted your time. This doesn’t go that far, though, and I have actually decided to stop doing certain uncontrolled “look-back” analyses before because it was too difficult to get all the required data together in order to analyze it.
Of course, this ordering ignores what conditions you have and how they matter but the main point is to provide a starting point for your list of priorities. As such, you should modify this list to fit your needs. For example, you may need to prioritize ease of recording over everything else due to hand mobility issues.


## Main Features
### Pinned query dashboard

Open **Explore → Pinned Queries** to pin and reorder saved queries, review their
current counts and summaries, and open matching records. Queries refresh
on-device without changing their saved relative-date meaning. See
[Pinned queries](docs/pinned-queries.md) for summary definitions and behavior.

### Mood check-ins and weekly review
Compare adjacent weeks with day-balanced averages, distributions, coverage,
matched weekdays and dated context. Record reusable check-in presets, add modern
interactive Home/Lock Screen widgets, and choose optional local reminders.
Everything is processed on-device. See [Mood check-ins](docs/mood-check-ins.md)
for recording instructions, analytics definitions and reminder scheduling.

### Activity recording
Keep one-tap start/stop, use **Time / Switch** for backdated recording and
switching a selected running activity, or add configurable Activity widgets and
Lock Screen controls. Review a day from the Timeline to finish forgotten timers
and fill remembered gaps, and choose optional running-activity reminders.
See [Activity recording](docs/activity-recording.md).

### Dose schedule
Check each medication's recorded doses against its set frequency, one full day,
week or month at a time, over the last 4, 13 or 52 weeks. Extra doses in one
period don't make up for missed ones in another. See [Dose schedule](docs/dose-schedule.md).

### Medication reminders
Get a daily notification at up to four times you choose. The text never names a
medication, and tapping it opens Medications. You can also have a reminder skipped when a dose was
recorded in the 2 hours before it. See [Medication reminders](docs/medication-reminders.md).

### Custom queries
Explore your data in a unique way by querying for exactly the records in which you're interested. Specify complex conditions on any attribute for any supported data type by combining them using "and", "or", and condition groups (full boolean algebra support with grouping). Even better, you can limit your query further by looking at other data types within the query. For example, you can find all moods that were recorded within a half hour of socializing.

Use **Explain** to review the actual query tree, inspect independent condition
counts on demand, and diagnose empty results. **Why matched?** explains a selected
record against a fresh snapshot. All inspection stays on-device. See
[Query explanations](docs/query-explanations.md) for count and snapshot semantics.

### Metric context
Record dated context such as illness, travel, unusual exercise, or a device not
being worn, and read the specific limitations beside Activity Levels and Lost
Items. Entries can apply to one metric or all metrics, include an optional time
range and note, and be used in saved queries. See [Metric context](docs/metric-context.md)
for recording, editing and reviewing instructions.

### Custom graphs
Use custom queries to specify exactly which data points you want to graph. The following graphs are available:
  - Line Chart
  - Bar Chart
  - Scatter Plot

Use queries to find trends between two different types of data (i.e. how your heart rate affects your mood). **Explore → Mood Links** lists which activities, medications, sleep and steps tended to go with a higher or lower mood the same day or the next, adjusted for day-to-day carryover and for testing many links at once. See [Mood links](docs/mood-associations.md).
Show multiple values (i.e. avg mood, min mood) over time in the same graph.
Specify how to group data into a single value for each point (i.e. avg mood per hour).


### Apple Health integration
Open **Explore → Health Data** to search and inspect the available Apple Health
catalog: 221 public iOS 26.2 SDK descriptors, including 120 quantities, 69 categories
and specialized records. Dated types support custom queries and suitable graph
attributes; profile values and other dedicated-reader records have their own
inspection views. Types are filtered for the device's iOS version, with selected
type access requested when you read records. The expanded types are read-only
and processing stays on-device. See [Apple Health data catalog](docs/health-data-catalog.md)
for coverage, units, access limits and developer validation.

### Siri integration (Shortcuts app)
These actions are App Intents in [Introspective/AppIntents](Introspective/AppIntents/MigratedSiriIntents.swift).
  - Record mood (decimal)
  - Record mood (integer)
  - Start activities
  - Start activity
  - Start activity from end of last stopped activity
  - Start activity [number] [time-units] ago
  - Stop activities
  - Stop all activities
  - Stop last started activity
  - Take a medication using default dosage
  - Take a medication with specific dosage
  - Is [date] a weekday

### Data import / export
  - import activity data from "ATracker"
  - import medication history from "EasyPill"
  - import moods from "Wellness"
  - import from Introspective export
  - [export activities, medication history, moods, metric context, and lost-item events to CSV](docs/csv-exports.md)


### Data Types
The following list describes local records and some long-standing Apple Health
types. See the [Apple Health catalog](docs/health-data-catalog.md) for expanded
Health coverage; the Timeline supports a smaller registered set.

**?** = optional field
  - Activity (what you're doing and when you're doing it)
    - Definition (common to all instances of the activity so that you don't have to constantly type everything)
      - Name
      - Description **?**
      - Common Tags **?**
      - Source (the name of the app that generated this record - automatically recorded)
    - Start Time (with time zone)
    - When start time was set
    - End Time **?** (with time zone)
    - When end time was set
    - Additional Tags **?** (only appear on this instance of the activity)
    - Note **?**
    - Source (the name of the app that generated this record - automatically recorded)
  - Blood Pressure (from Apple Health app)
  - Body Mass Index (from Apple Health app)
  - Dietary Sugar (from Apple Health app)
  - Fatigue (with customizable scale)
    - Timestamp (with time zone)
    - Rating
    - Note **?**
    - Source (the name of the app that generated this record - automatically recorded)
  - Heart Rate (from Apple Health app)
  - Lean Body Mass (from Apple Health app)
  - Medication Dose
    - Medication Definition (common to all doses of this medication)
      - Name
      - Started On **?** (when did you start taking this medication)
      - Frequency **?** (how frequently are you supposed to take this medication)
      - Default Dosage **?** (use this dosage every time you quick take this medication)
      - Notes **?** (anything else you want to remember about this medication)
      - Source (the name of the app that generated this record - automatically recorded)
    - Timestamp (with time zone)
    - Dosage **?** (how much of this medication you took this time)
    - Source (the name of the app that generated this record - automatically recorded)
  - Mood (with customizable scale)
    - Timestamp (with time zone)
    - Rating
    - Note **?**
    - Source (the name of the app that generated this record - automatically recorded)
  - Resting Heart Rate (from Apple Health app)
  - Sexual Activity (from Apple Health app)
  - Sleep (from Apple Health app)
  - Steps (from Apple Health app)
  - Stress check-ins (overall stress and optional personal stressors)
    - Anchored ratings, explicit skipped/not-applicable answers, and optional notes
    - Historical review, before/after comparisons and appointment preparation
  - Weight (from Apple Health app)

See [Stress check-ins](docs/stress-check-ins.md) for the workflow and
[Timestamp precision](docs/timestamp-precision.md) for the date-picker rules
used when interpreting estimated times and forgetfulness proxies.

## Getting Started with contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the short version.

Introspective requires **iOS 18 or later**. Build the app, extensions and internal frameworks with the current Xcode release. Apple Health State of Mind exchange, local recording, queries and CSV exchange are available on supported iOS versions.

### Local analytics tests

Run `python3 scripts/test-mood-analytics.py` with an installed Swift toolchain on
Linux or macOS. It compiles the production Foundation sources and runs their
actual mood, stress and reminder-planning XCTest files without an iOS build.
UIKit, Core Data migrations, HealthKit and UI automation still require macOS/Xcode.

### Code Formatting
Code formatting is done via [SwiftFormat](https://github.com/nicklockwood/SwiftFormat). [Install it](https://github.com/nicklockwood/SwiftFormat#how-do-i-install-it) before contributing: a build phase formats all non-test code, and if SwiftFormat is missing the build prints an error and continues without formatting.
#### Links
- [Rule Descriptions](https://github.com/nicklockwood/SwiftFormat/blob/master/Rules.md)
- [Enabled Code Formatting Rules](config/enabled-code-format-rules.txt)
- [Disabled Code Formatting Rules](config/disabled-code-format-rules.txt)
- [Code Formatting Script](scripts/format-code)


### Setting up Git pre-commit hook (optional for build but needed to contribute)
1. Download [this Python script](https://github.com/TimeDelta/dotfiles/blob/master/osx_bin/xunique) and add it to your PATH.
1. In terminal, navigate to the root clone directory and run `cd .git/hooks`
1. Run `ln -s ../../scripts/pre-commit .`

The hook asks before committing when it thinks tests are missing. In clients with no terminal it only warns. Set `INTROSPECTIVE_REQUIRE_TESTS=1` to block such commits instead.


## Dependencies
Dependencies come from Swift Package Manager through the local package in [Dependencies](./Dependencies/Package.swift), which the workspace includes. Xcode resolves it when you open `Introspective.xcworkspace`. Remote packages are pinned to exact versions. Presentr, WSTagsField and SwiftHamcrest are copied into `Dependencies/Vendor` with their licenses, because they have no usable Swift package or carry changes for this app.


## Build Targets
The project has two build configurations. **Debug** honors the test launch arguments, which can reset the store and add a testing section to Settings; **Release** ignores them and is the configuration to ship. The workspace shares these schemes:
- **CI-CD**: Builds the app. CI uses it for the Release compilation check and adds test targets to it with the `scripts/prepare-*.rb` scripts.
- **DiscreteMoodWidget**: Debug the [DiscreteMoodWidget](DiscreteMoodWidget).
- **MoodCheckInWidget**: Debug the [MoodCheckInWidget](MoodCheckInWidget).
- **ActivityWidget**: Debug the [ActivityWidget](ActivityWidget).


## Tests
There are 3 different types of tests in this project:
- [UnitTest](IntrospectiveTests/UnitTests/UnitTest.swift) - There are many of these and each one is very quick and specific as to what it tests.
- [FunctionalTest](IntrospectiveTests/FunctionalTests/FunctionalTest.swift) - Functional tests use very little mocking and test the full stack from a specific class down.
- [UITest](IntrospectiveUITests/UITest.swift) - XCUITest scenarios exercise the visible application and its real persistence layer.

UI cases launch once with a fresh SQLite store. Editing, sorting, deletion, and
results cases can provide starting records before their first UI interaction:

```swift
let definition = ActivityDefinition(name: "Read", tags: ["restful"])
seed(activityDefinitions: [definition], activities: [.init(definition)])
// Exercise the editing/deletion action through app controls, then assert its result.
```

The shared schema is in [TestSupport](TestSupport/UITestFixtures.swift). The Debug
app consumes it only with `--ui-testing`, before screens fetch their data; records
are created by the real DAOs. Invalid fixtures fail launch rather than falling
back to an empty screen. Override `openInitialScreen()` for navigation in fixture
based classes so `setUp()` does not launch before records are configured.

Keep creation and recording scenarios using the UI creation helpers. Use
`waitForElement`, `waitForValue`, or `waitForCount` for asynchronous UI changes;
retain deliberate delays where elapsed time is the behavior under test. Stable
screen identifiers and navigation helpers live in `UITest.swift`. Native and
functional tests cover detailed state combinations and storyboard/control wiring
in process, alongside the complete UI suite. CI checks every UI scenario runs,
rejects skips, and publishes full-suite timings for comparison.

### Using coverage to plan tests

Each native, legacy, and UI job publishes `coverage.md` in its GitHub Actions
summary and `coverage-priorities.json` in its diagnostics artifact. The report
ranks production files and functions by uncovered executable lines, includes
source locations, and records the selected scheme's exclusions. Use it to choose
behavioral regressions for missing branches and edge cases; executing a line does
not demonstrate that its result was checked.

Treat failed, skipped, or incomplete suites as partial measurements. Sources
without instrumentation are listed separately from measured uncovered code.
Reports from different jobs or UI shards describe their own executions; do not
add or average their percentages. The JSON retains every entry beyond the short
ranked lists in the summary. Linux can validate the reporting helpers with
`python3 -m unittest discover -s scripts/tests -v`; actual coverage comes from Mac
CI running the application and test targets.


### Test Pre-requisites
Any time you need to run a FunctionalTest class that requires Health App integration on a new simulator, you will first need to:
1. Run the app in the Debug configuration on the target iPhone simulator
1. Go to the "Explore" tab in the app
1. Choose "Query"
1. Tap the only present TableViewCell
1. Choose a data type that exists in the Health App
1. Tap "Save"
1. Tap "Run"
1. Tap "Turn All Categories On"
1. Tap "Allow"
1. Close simulator

All FunctionalTest classes should now run properly on the target simulator.


### Fakes
Tests use hand-written fakes instead of generated mocks. They are in [IntrospectiveTests/Fakes](IntrospectiveTests/Fakes), and the view controller and table view cell fakes are in [IntrospectiveTests/CustomMocks](IntrospectiveTests/CustomMocks). [UnitTest](IntrospectiveTests/UnitTests/UnitTest.swift) registers a fake for every injected service. A fake returns what a test stubs and records the calls that tests check. Most fakes fall back to the real implementation when a test stubs nothing. Check recorded calls with `assertCalls`, and keep arguments such as alert handlers with `CapturedValues`. When you add a method to a protocol that tests inject, add it to that protocol's fake.

## Future Plans
Currently, this project uses a public [Trello board](https://trello.com/b/jmYSr5bx/introspective), though this may be migrated to something else in the future. Feel free to take a look.

## Privacy Policy
From the very beginning of this project, I decided that privacy and security were the number one priorities. Introspective has no account, analytics or network code, so it never sends your data to me or to any other server. Don't believe me? Look at the source code yourself.

Your data can still leave your phone through features of iOS and through choices you make:
- **Apple Health**: data that Introspective reads from or writes to Apple Health syncs through iCloud when Health sync is turned on.
- **Device backups**: iCloud and computer backups include Introspective's data.
- **Siri and Shortcuts**: Apple may process Siri requests, including the ones that record moods, activities and medications.
- **Exports**: a CSV export goes wherever you send it.
