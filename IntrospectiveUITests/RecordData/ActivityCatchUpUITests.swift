import XCTest

/// Seed the records so these scenarios exercise catch-up, without spending the
/// runner's time creating definitions or typing unrelated setup through the UI.
final class ActivityCatchUpUITests: UITest {
	private let calendar = Calendar.autoupdatingCurrent
	private var yesterday: Date {
		calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
	}
	private var review: XCUIElement { app.tables["activityDayReview"] }

	override func openInitialScreen() { openActivitiesScreen() }

	func testStartingActivitiesFromYesterdayReviewKeepsTheDateAndUndoRemovesOnlyTheLatestTimer() {
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		seed(activityDefinitions: [work, music])
		openReview()
		XCTAssertTrue(app.segmentedControls["activityReviewDay"].buttons["Yesterday"].isSelected)
		let dateButton = app.buttons["chooseActivityReviewDate"]
		XCTAssertTrue(waitForElement(dateButton))
		let selectedDate = dateButton.value as? String
		XCTAssertNotNil(selectedDate)
		let start = app.buttons["startActivityFromReview"]
		XCTAssertTrue(waitForHittableElement(start))
		start.tap()

		let chooser = app.tables["activityReviewStartTargets"]
		XCTAssertTrue(waitForElement(chooser))
		waitForCount(2, in: chooser.cells)
		let search = app.searchFields["activityDefinitionSearch"]
		XCTAssertTrue(waitForHittableElement(search))
		search.tap()
		search.typeText("wor")
		waitForCount(1, in: chooser.cells)
		let workChoice = chooser.cells.containing(.staticText, identifier: work.name).firstMatch
		XCTAssertTrue(waitForHittableElement(workChoice))
		workChoice.tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: rows("activityReviewRunning."))
		waitForCount(0, in: rows("activityReviewRecord."))
		let workID = running(named: work.name).identifier
		XCTAssertEqual(dateButton.value as? String, selectedDate)

		XCTAssertTrue(waitForHittableElement(start))
		start.tap()
		XCTAssertTrue(waitForElement(chooser))
		waitForCount(1, in: chooser.cells)
		XCTAssertFalse(chooser.cells.staticTexts[work.name].exists)
		let musicChoice = chooser.cells.containing(.staticText, identifier: music.name).firstMatch
		XCTAssertTrue(waitForHittableElement(musicChoice))
		musicChoice.tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: rows("activityReviewRunning."))
		XCTAssertTrue(running(named: music.name).exists)
		XCTAssertEqual(running(named: work.name).identifier, workID)
		XCTAssertEqual(dateButton.value as? String, selectedDate)

		let undo = app.buttons["undoActivityRecording"]
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()
		waitForCount(1, in: rows("activityReviewRunning."))
		waitForCount(0, in: rows("activityReviewRecord."))
		XCTAssertEqual(running(named: work.name).identifier, workID)
		XCTAssertFalse(running(named: music.name).exists)
		XCTAssertEqual(dateButton.value as? String, selectedDate)
	}

	func testJumpToUnrecordedIntervalsReachesAnOffscreenGap() {
		let day = yesterday
		let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let halfHour: TimeInterval = 30 * 60
		let activities = (0..<16).map { index in
			UITestFixtures.Activity(work, start: day.addingTimeInterval(Double(index) * halfHour),
				end: day.addingTimeInterval(Double(index + 1) * halfHour))
		}
		seed(activityDefinitions: [work], activities: activities)
		openReview()

		let reviewDate = app.buttons["chooseActivityReviewDate"]
		XCTAssertTrue(waitForElement(reviewDate))
		let dayFormatter = DateFormatter()
		dayFormatter.dateStyle = .long
		let expectedDay = dayFormatter.string(from: day)
		if reviewDate.value as? String != expectedDay {
			// A launch across midnight advances Review's default yesterday by one day.
			XCTAssertEqual(reviewDate.value as? String, dayFormatter.string(from: nextDay))
			let previousDay = app.buttons["Previous day"]
			XCTAssertTrue(waitForHittableElement(previousDay))
			previousDay.tap()
		}
		waitForValue(expectedDay, of: reviewDate)

		let jump = app.buttons["jumpToActivityReviewGaps"]
		XCTAssertTrue(waitForHittableElement(jump))
		waitForValue("1 unrecorded interval", of: jump)
		let gap = rows("activityReviewGap.").firstMatch
		XCTAssertFalse(gap.exists && gap.isHittable)
		jump.tap()
		XCTAssertTrue(waitForHittableElement(gap))
		gap.tap()

		let editor = app.tables["activityGapEditor"]
		XCTAssertTrue(waitForElement(editor))
		let gapStart = day.addingTimeInterval(Double(activities.count) * halfHour)
		XCTAssertTrue(waitForElement(editor.cells["activityGapStart"].staticTexts[dateString(gapStart)]))
		XCTAssertTrue(waitForElement(editor.cells["activityGapEnd"].staticTexts[dateString(nextDay)]))
	}

	func testRecordPastActivityOnAFullyCoveredDayKeepsTheOriginalAndRunningTimerAndCanUndo() {
		let day = yesterday
		let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
		let rememberedStart = time(9, 0, 0, on: day)
		let rememberedEnd = time(9, 30, 0, on: day)
		let musicStart = time(8, 0, 17, on: day).addingTimeInterval(0.125)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		let reading = ActivityDefinition(name: "Reading", autoNote: true)
		let note = "Read chapter two"
		seed(activityDefinitions: [work, music, reading], activities: [
			.init(work, start: day, end: nextDay),
			.init(music, start: musicStart),
		])
		openReview()
		let reviewDate = app.buttons["chooseActivityReviewDate"]
		XCTAssertTrue(waitForElement(reviewDate))
		let dayFormatter = DateFormatter()
		dayFormatter.dateStyle = .long; dayFormatter.timeStyle = .none
		let expectedDay = dayFormatter.string(from: day)
		if reviewDate.value as? String != expectedDay {
			// A launch across midnight advances Review's default yesterday by one day.
			XCTAssertEqual(reviewDate.value as? String, dayFormatter.string(from: nextDay))
			let previous = app.buttons["Previous day"]
			XCTAssertTrue(waitForHittableElement(previous))
			previous.tap()
		}
		waitForValue(expectedDay, of: reviewDate)
		waitForCount(0, in: rows("activityReviewGap."))
		waitForCount(1, in: rows("activityReviewRecord."))
		waitForCount(1, in: rows("activityReviewRunning."))
		let originalID = record(named: work.name).identifier
		let musicID = running(named: music.name).identifier

		let recordPast = app.buttons["recordPastActivityFromReview"]
		XCTAssertTrue(waitForHittableElement(recordPast), "A fully recorded day must still allow a past activity")
		recordPast.tap()
		let editor = app.tables["activityPastEditor"]
		XCTAssertTrue(waitForElement(editor))
		let save = app.navigationBars["Record Past Activity"].buttons["Save"]
		XCTAssertFalse(save.isEnabled)
		XCTAssertTrue(editor.cells["activityPastDefinition"].staticTexts["Choose an activity"].exists)
		XCTAssertTrue(editor.cells["activityPastStart"].staticTexts["Choose a time"].exists)
		XCTAssertTrue(editor.cells["activityPastEnd"].staticTexts["Choose a time"].exists)
		editor.cells["activityPastDefinition"].tap()
		let chooser = app.tables["activityPastDefinitions"]
		XCTAssertTrue(waitForElement(chooser))
		let readingChoice = chooser.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityPastChoice."))
			.containing(.staticText, identifier: reading.name).firstMatch
		XCTAssertTrue(waitForHittableElement(readingChoice))
		readingChoice.tap()
		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityPastDefinition"].staticTexts[reading.name].exists)
		XCTAssertFalse(save.isEnabled, "Choosing an activity must not invent its past interval")

		editor.cells["activityPastStart"].tap()
		setDatePicker(to: rememberedStart)
		app.buttons["save button"].tap()
		XCTAssertTrue(waitForElement(editor.cells["activityPastStart"].staticTexts[dateString(rememberedStart)]))
		XCTAssertTrue(editor.cells["activityPastEnd"].staticTexts["Choose a time"].exists)
		XCTAssertFalse(save.isEnabled, "Both past boundaries must be chosen before saving")
		let noteField = editor.textViews["activityRecordingNote"]
		if !noteField.isHittable { editor.swipeUp() }
		XCTAssertTrue(waitForHittableElement(noteField))
		setTextFor(field: noteField, to: note)
		let endRow = editor.cells["activityPastEnd"]
		if !endRow.isHittable { editor.swipeDown() }
		XCTAssertTrue(waitForHittableElement(endRow))
		endRow.tap()
		setDatePicker(to: rememberedEnd)
		app.buttons["save button"].tap()
		XCTAssertTrue(waitForElement(editor.cells["activityPastEnd"].staticTexts[dateString(rememberedEnd)]))
		XCTAssertTrue(waitForHittableElement(save))
		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForValue(expectedDay, of: reviewDate)
		waitForCount(2, in: rows("activityReviewRecord."))
		waitForCount(1, in: rows("activityReviewRunning."))
		XCTAssertEqual(record(named: work.name).identifier, originalID)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		let createdID = record(named: reading.name).identifier
		XCTAssertNotEqual(createdID, originalID)
		let withPreview = rows("activityReviewRecord.").matching(identifier: createdID)
			.containing(NSPredicate(format: "label CONTAINS %@", note)).firstMatch
		tapReviewRow(withPreview)
		waitForValue(dateString(rememberedStart), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(rememberedEnd), of: app.tables.cells.staticTexts["end date"])
		waitForValue(note, of: app.textViews["activity note"])
		app.navigationBars.buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
		let undo = app.buttons["undoActivityRecording"]
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(1, in: rows("activityReviewRecord."))
		waitForCount(1, in: rows("activityReviewRunning."))
		XCTAssertFalse(review.cells[createdID].exists)
		XCTAssertTrue(waitForDisappearance(undo))
		XCTAssertEqual(record(named: work.name).identifier, originalID)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
	}

	func testNeighborChoicesRequireSaveAndKeepTheGapBoundaries() {
		let fixture = seedGapChoices()
		openReview()
		tapReviewRow(rows("activityReviewGap.").firstMatch)
		let editor = app.tables["activityGapEditor"]
		XCTAssertTrue(waitForElement(editor))
		XCTAssertFalse(app.navigationBars["Record Past Activity"].buttons["Save"].isEnabled)
		editor.cells["activityGapDefinition"].tap()

		let before = choice("neighbor", named: fixture.before.name)
		let after = choice("neighbor", named: fixture.after.name)
		XCTAssertTrue(waitForElement(before))
		waitForCount(2, in: choiceRows("neighbor"))
		XCTAssertTrue(before.staticTexts["Before this gap"].exists)
		XCTAssertTrue(after.staticTexts["After this gap"].exists)
		before.tap()

		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityGapDefinition"].staticTexts[fixture.before.name].exists)
		XCTAssertTrue(editor.cells["activityGapStart"].staticTexts[dateString(fixture.start)].exists)
		XCTAssertTrue(editor.cells["activityGapEnd"].staticTexts[dateString(fixture.end)].exists)
		XCTAssertTrue(app.navigationBars["Record Past Activity"].buttons["Save"].isEnabled)
		// Choosing a neighbor only fills the form. Leave without Save and verify
		// both original records and the unrecorded interval remain.
		app.navigationBars["Record Past Activity"].buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: rows("activityReviewGap."))
		waitForCount(2, in: rows("activityReviewRecord."))
	}

	func testRecentChoicesDeduplicateAndSearchStillFindsAnUnusedActivity() {
		let fixture = seedGapChoices()
		openReview()
		tapReviewRow(rows("activityReviewGap.").firstMatch)
		let editor = app.tables["activityGapEditor"]
		XCTAssertTrue(waitForElement(editor))
		editor.cells["activityGapDefinition"].tap()
		let chooser = app.tables["activityGapDefinitions"]
		XCTAssertTrue(waitForElement(chooser))
		// Two saved uses produce one Recent row. Neighbor suggestions already
		// have their own context, so neither is repeated in this section.
		waitForCount(1, in: choiceRows("recent"))
		XCTAssertFalse(choice("recent", named: fixture.before.name).exists)
		XCTAssertFalse(choice("recent", named: fixture.after.name).exists)
		choice("recent", named: fixture.recent.name).tap()
		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityGapDefinition"].staticTexts[fixture.recent.name].exists)

		editor.cells["activityGapDefinition"].tap()
		XCTAssertTrue(waitForElement(chooser))
		chooser.swipeDown()
		let search = app.searchFields.firstMatch
		XCTAssertTrue(waitForHittableElement(search))
		search.tap(); search.typeText("un")
		waitForCount(1, in: choiceRows("all"))
		waitForCount(0, in: choiceRows("neighbor"))
		waitForCount(0, in: choiceRows("recent"))
		choice("all", named: fixture.unused.name).tap()
		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityGapDefinition"].staticTexts[fixture.unused.name].exists)
		app.navigationBars["Record Past Activity"].buttons["Save"].tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(0, in: rows("activityReviewGap."))
		waitForCount(3, in: rows("activityReviewRecord."))
		tapReviewRow(record(named: fixture.unused.name))
		waitForValue(dateString(fixture.start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(fixture.end), of: app.tables.cells.staticTexts["end date"])
	}

	func testFillingUnknownInterval_preservesExactNeighborTimes() {
		let day = yesterday
		let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
		let gapStart = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let gapEnd = time(9, 30, 27, on: day).addingTimeInterval(0.875)
		let before = ActivityDefinition(name: "Before", autoNote: false)
		let after = ActivityDefinition(name: "After", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		seed(activityDefinitions: [before, after, walk], activities: [
			.init(before, start: day, end: gapStart),
			.init(after, start: gapEnd, end: nextDay),
		])
		openReview()
		waitForCount(1, in: rows("activityReviewGap."))
		waitForCount(2, in: rows("activityReviewRecord."))
		let beforeID = record(named: before.name).identifier
		let afterID = record(named: after.name).identifier

		tapReviewRow(rows("activityReviewGap.").firstMatch)
		let editor = app.tables["activityGapEditor"]
		XCTAssertTrue(waitForElement(editor))
		editor.cells["activityGapDefinition"].tap()
		app.tables["activityGapDefinitions"].cells.staticTexts[walk.name].tap()
		app.navigationBars["Record Past Activity"].buttons["Save"].tap()

		XCTAssertTrue(waitForElement(review))
		// Rounding either boundary inward would leave a fractional gap; rounding
		// outward would overlap a neighbor and be rejected by the writer.
		waitForCount(0, in: rows("activityReviewGap."))
		waitForCount(3, in: rows("activityReviewRecord."))
		tapReviewRow(record(named: walk.name))
		waitForValue(dateString(gapStart), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(gapEnd), of: app.tables.cells.staticTexts["end date"])

		// Undo remains available after inspecting the saved record.
		let back = app.navigationBars.buttons.element(boundBy: 0)
		XCTAssertTrue(waitForHittableElement(back))
		back.tap()
		XCTAssertTrue(waitForElement(review))
		let undo = app.buttons["undoActivityRecording"]
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(1, in: rows("activityReviewGap."))
		waitForCount(2, in: rows("activityReviewRecord."))
		XCTAssertTrue(waitForDisappearance(undo))
		XCTAssertEqual(record(named: before.name).identifier, beforeID)
		XCTAssertEqual(record(named: after.name).identifier, afterID)
		XCTAssertFalse(record(named: walk.name).exists)
		// The original fractional neighbors recreate the same complete gap.
		tapReviewRow(rows("activityReviewGap.").firstMatch)
		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityGapStart"].staticTexts[dateString(gapStart)].exists)
		XCTAssertTrue(editor.cells["activityGapEnd"].staticTexts[dateString(gapEnd)].exists)
	}

	func testGapDurationPresetsUseOriginalBoundariesAndSaveOnlyTheChosenPart() {
		let day = yesterday, nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
		let gapStart = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let gapEnd = gapStart.addingTimeInterval(12 * 60 + 0.75)
		let lastFiveStart = gapEnd.addingTimeInterval(-5 * 60)
		let before = ActivityDefinition(name: "Before", autoNote: false)
		let after = ActivityDefinition(name: "After", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		seed(activityDefinitions: [before, after, walk], activities: [
			.init(before, start: day, end: gapStart), .init(after, start: gapEnd, end: nextDay),
		])
		openReview()
		let dateButton = app.buttons["chooseActivityReviewDate"]
		XCTAssertTrue(waitForElement(dateButton))
		let dayFormatter = DateFormatter()
		dayFormatter.dateStyle = .long; dayFormatter.timeStyle = .none
		let expectedDate = dayFormatter.string(from: day)
		if dateButton.value as? String != expectedDate {
			// A launch across midnight advances the default yesterday by one day.
			XCTAssertEqual(dateButton.value as? String, dayFormatter.string(from: nextDay))
			let previous = app.buttons["Previous day"]
			XCTAssertTrue(waitForHittableElement(previous))
			previous.tap()
		}
		waitForValue(expectedDate, of: dateButton)
		waitForCount(1, in: rows("activityReviewGap."))
		waitForCount(2, in: rows("activityReviewRecord."))
		let beforeID = record(named: before.name).identifier, afterID = record(named: after.name).identifier
		tapReviewRow(rows("activityReviewGap.").firstMatch)
		let editor = app.tables["activityGapEditor"]
		XCTAssertTrue(waitForElement(editor))
		XCTAssertTrue(editor.cells["activityGapPart"].staticTexts["Use part of this gap"].exists)
		func assertEndpoints(_ start: Date, _ end: Date) {
			XCTAssertTrue(waitForElement(editor.cells["activityGapStart"].staticTexts[dateString(start)]))
			XCTAssertTrue(waitForElement(editor.cells["activityGapEnd"].staticTexts[dateString(end)]))
		}
		func usePart(_ title: String) {
			let part = editor.cells["activityGapPart"]
			XCTAssertTrue(waitForHittableElement(part))
			part.tap()
			let action = app.buttons[title]
			XCTAssertTrue(waitForHittableElement(action))
			XCTAssertFalse(app.buttons["First 15 minutes"].exists)
			XCTAssertFalse(app.buttons["Last 15 minutes"].exists)
			action.tap()
		}
		assertEndpoints(gapStart, gapEnd)
		usePart("First 5 minutes")
		assertEndpoints(gapStart, gapStart.addingTimeInterval(5 * 60))
		usePart("Last 5 minutes")
		assertEndpoints(lastFiveStart, gapEnd)
		usePart("Whole gap")
		assertEndpoints(gapStart, gapEnd)
		usePart("Last 5 minutes")
		assertEndpoints(lastFiveStart, gapEnd)
		XCTAssertFalse(app.navigationBars["Record Past Activity"].buttons["Save"].isEnabled)

		editor.cells["activityGapDefinition"].tap()
		let walkChoice = app.tables["activityGapDefinitions"].cells.staticTexts[walk.name]
		XCTAssertTrue(waitForHittableElement(walkChoice))
		walkChoice.tap()
		XCTAssertTrue(waitForElement(editor))
		let save = app.navigationBars["Record Past Activity"].buttons["Save"]
		XCTAssertTrue(waitForHittableElement(save))
		save.tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(3, in: rows("activityReviewRecord."))
		waitForCount(1, in: rows("activityReviewGap."))
		XCTAssertEqual(record(named: before.name).identifier, beforeID)
		XCTAssertEqual(record(named: after.name).identifier, afterID)
		tapReviewRow(record(named: walk.name))
		waitForValue(dateString(lastFiveStart), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(gapEnd), of: app.tables.cells.staticTexts["end date"])
		let back = app.navigationBars.buttons.element(boundBy: 0)
		XCTAssertTrue(waitForHittableElement(back))
		back.tap()
		XCTAssertTrue(waitForElement(review))
		tapReviewRow(rows("activityReviewGap.").firstMatch)
		XCTAssertTrue(waitForElement(editor))
		assertEndpoints(gapStart, lastFiveStart)
	}

	func testEndingForgottenTimerEarlier_preservesOtherRunningActivity() {
		let day = yesterday
		let workStart = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let musicStart = time(8, 0, 37, on: day)
		// Keep wheel edits between the fractional minimum and noon. Crossing 12
		// can carry AM/PM and clamp an intermediate value before UIKit settles.
		let actualEnd = time(10, 30, 0, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		seed(activityDefinitions: [work, music], activities: [
			.init(work, start: workStart), .init(music, start: musicStart),
		])
		openReview()
		tapReviewRow(running(named: work.name))
		app.buttons["End earlier…"].tap()
		setDatePicker(to: actualEnd)
		app.buttons["save button"].tap()

		waitForCount(1, in: rows("activityReviewRunning."))
		XCTAssertTrue(running(named: music.name).exists)
		XCTAssertFalse(running(named: work.name).exists)
		let timeFormatter = DateFormatter()
		timeFormatter.timeStyle = .medium
		XCTAssertTrue(running(named: music.name).staticTexts[
			"Started \(timeFormatter.string(from: musicStart)) · Still running"].exists)
		tapReviewRow(record(named: work.name))
		waitForValue(dateString(workStart), of: app.tables.cells.staticTexts["start date"])
		// The edited end must keep zero seconds, even though the original start
		// and the picker's untouched initial value have finer precision.
		waitForValue(dateString(actualEnd), of: app.tables.cells.staticTexts["end date"])
	}

	func testSwitchingRunningTimerFromReviewNow_preservesConcurrentTimerAndCanUndo() {
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		let lunch = ActivityDefinition(name: "Lunch Break", autoNote: false)
		let reading = ActivityDefinition(name: "Reading", autoNote: false)
		let start = Date().addingTimeInterval(-28 * 3600)
		seed(activityDefinitions: [work, music, lunch, reading], activities: [
			.init(work, start: start), .init(music, start: start.addingTimeInterval(60)),
		])
		openReview()
		XCTAssertTrue(app.segmentedControls["activityReviewDay"].buttons["Yesterday"].isSelected)
		waitForCount(2, in: rows("activityReviewRunning."))
		let workID = running(named: work.name).identifier
		let musicID = running(named: music.name).identifier
		let originalIDs = Set([workID, musicID])
		tapReviewRow(running(named: work.name))
		let switchNow = app.buttons["Switch now…"]
		XCTAssertTrue(waitForHittableElement(switchNow))
		switchNow.tap()

		let chooser = app.tables["activityReviewSwitchTargets"]
		XCTAssertTrue(waitForElement(chooser))
		waitForCount(2, in: chooser.cells)
		XCTAssertFalse(chooser.cells.staticTexts[work.name].exists)
		XCTAssertFalse(chooser.cells.staticTexts[music.name].exists)
		let search = app.searchFields["activityDefinitionSearch"]
		XCTAssertTrue(waitForHittableElement(search))
		search.tap()
		search.typeText("unch")
		waitForCount(1, in: chooser.cells)
		let lunchChoice = chooser.cells.containing(.staticText, identifier: lunch.name).firstMatch
		XCTAssertTrue(waitForHittableElement(lunchChoice))
		let earliest = Date()
		lunchChoice.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: rows("activityReviewRunning."))
		waitForCount(1, in: rows("activityReviewRecord."))
		let latest = Date()
		XCTAssertFalse(running(named: work.name).exists)
		XCTAssertTrue(running(named: lunch.name).exists)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		XCTAssertEqual(record(named: work.name).identifier,
			workID.replacingOccurrences(of: "activityReviewRunning.", with: "activityReviewRecord."))
		tapReviewRow(record(named: work.name))
		let endDate = app.tables.cells.staticTexts["end date"]
		XCTAssertTrue(waitForElement(endDate))
		let boundary = endDate.value as? String
		let nowSeconds = Int(floor(earliest.timeIntervalSince1970))...Int(floor(latest.timeIntervalSince1970))
		XCTAssertTrue(nowSeconds.map { dateString(Date(timeIntervalSince1970: TimeInterval($0))) }.contains(boundary ?? ""))
		app.navigationBars.buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
		tapReviewRow(running(named: lunch.name))
		app.buttons["Edit record"].tap()
		let startDate = app.tables.cells.staticTexts["start date"]
		XCTAssertTrue(waitForElement(startDate))
		XCTAssertEqual(startDate.value as? String, boundary, "The source ends exactly when the chosen destination starts")
		app.navigationBars.buttons.element(boundBy: 0).tap()

		let undo = app.buttons["undoActivityRecording"]
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()
		waitForCount(2, in: rows("activityReviewRunning."))
		waitForCount(0, in: rows("activityReviewRecord."))
		XCTAssertEqual(Set(rows("activityReviewRunning.").allElementsBoundByIndex.map { $0.identifier }), originalIDs)
		XCTAssertFalse(running(named: lunch.name).exists)
	}

	func testTimelineReview_keepsYesterdayOverlapsWhenChangingDays() {
		let day = yesterday
		let now = Date()
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		let firstWorkNote = "First session\n  Planning next week."
		let secondWorkNote = "Second session\n  Drafting the report."
		seed(activityDefinitions: [work, music, walk], activities: [
			.init(work, start: time(9, 0, 13, on: day), end: time(12, 0, 23, on: day), note: firstWorkNote),
			.init(work, start: time(12, 30, 13, on: day), end: time(13, 0, 23, on: day), note: secondWorkNote),
			.init(music, start: time(10, 0, 17, on: day), end: time(11, 0, 27, on: day)),
			.init(walk, start: calendar.startOfDay(for: now), end: now),
		])
		XCTAssertTrue(goToTabIfNotSelected("Explore"))
		let timeline = app.collectionViews.cells.containing(.staticText, identifier: "Timeline").firstMatch
		XCTAssertTrue(waitForHittableElement(timeline))
		timeline.tap()
		app.navigationBars.buttons["Review Activities"].tap()
		XCTAssertTrue(waitForElement(review))
		let days = app.segmentedControls["activityReviewDay"]
		XCTAssertTrue(days.buttons["Today"].isSelected)
		days.buttons["Yesterday"].tap()
		XCTAssertTrue(days.buttons["Yesterday"].isSelected)
		XCTAssertTrue(record(named: work.name).exists)
		XCTAssertTrue(record(named: music.name).exists)
		let workRows = rows("activityReviewRecord.").containing(.staticText, identifier: work.name)
		waitForCount(2, in: workRows)
		let originalWorkIDs = Set(workRows.allElementsBoundByIndex.map { $0.identifier })

		days.buttons["Today"].tap()
		XCTAssertTrue(waitForElement(record(named: walk.name)))
		XCTAssertFalse(record(named: work.name).exists)
		XCTAssertFalse(app.buttons["Next day"].isEnabled)
		days.buttons["Yesterday"].tap()

		XCTAssertTrue(waitForElement(record(named: work.name)))
		XCTAssertTrue(record(named: music.name).exists)
		// Review leaves both original overlapping intervals untouched.
		tapReviewRow(record(named: music.name))
		waitForValue(dateString(time(10, 0, 17, on: day)), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(time(11, 0, 27, on: day)), of: app.tables.cells.staticTexts["end date"])
		let back = app.navigationBars.buttons.element(boundBy: 0)
		XCTAssertTrue(waitForHittableElement(back))
		back.tap()
		XCTAssertTrue(waitForElement(review))

		// Saved-note previews distinguish separate sessions of the same activity.
		// Normalizing their display must leave the original note text untouched.
		waitForCount(2, in: workRows)
		XCTAssertEqual(Set(workRows.allElementsBoundByIndex.map { $0.identifier }), originalWorkIDs)
		let firstWork = workRows.containing(NSPredicate(format: "label CONTAINS %@", "First session Planning next week.")).firstMatch
		let secondWork = workRows.containing(NSPredicate(format: "label CONTAINS %@", "Second session Drafting the report.")).firstMatch
		XCTAssertTrue(waitForElement(firstWork))
		XCTAssertTrue(waitForElement(secondWork))
		XCTAssertNotEqual(firstWork.identifier, secondWork.identifier)
		tapReviewRow(secondWork)
		waitForValue(dateString(time(12, 30, 13, on: day)), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(time(13, 0, 23, on: day)), of: app.tables.cells.staticTexts["end date"])
		waitForValue(secondWorkNote, of: app.textViews["activity note"])
	}

	private func openReview() {
		app.navigationBars.buttons["Review activities"].tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func seedGapChoices() -> (start: Date, end: Date, before: ActivityDefinition,
		after: ActivityDefinition, recent: ActivityDefinition, unused: ActivityDefinition) {
		let day = yesterday, today = calendar.date(byAdding: .day, value: 1, to: day)!
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let end = time(9, 30, 27, on: day).addingTimeInterval(0.875)
		let before = ActivityDefinition(name: "Before", autoNote: false)
		let after = ActivityDefinition(name: "After", autoNote: false)
		let recent = ActivityDefinition(name: "Recent", autoNote: false)
		let unused = ActivityDefinition(name: "Unused", autoNote: false)
		let recordedAt = Date()
		seed(activityDefinitions: [before, after, recent, unused], activities: [
			.init(before, start: day, end: start), .init(after, start: end, end: today),
			.init(recent, start: today, end: recordedAt), .init(recent, start: today, end: recordedAt),
		])
		return (start, end, before, after, recent, unused)
	}
	private func choiceRows(_ kind: String) -> XCUIElementQuery {
		app.tables["activityGapDefinitions"].cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityGapChoice.\(kind)."))
	}
	private func choice(_ kind: String, named name: String) -> XCUIElement {
		choiceRows(kind).containing(.staticText, identifier: name).firstMatch
	}
	private func rows(_ prefix: String) -> XCUIElementQuery {
		review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
	}
	private func record(named name: String) -> XCUIElement {
		rows("activityReviewRecord.").containing(.staticText, identifier: name).firstMatch
	}
	private func running(named name: String) -> XCUIElement {
		rows("activityReviewRunning.").containing(.staticText, identifier: name).firstMatch
	}
	private func tapReviewRow(_ row: XCUIElement) {
		XCTAssertTrue(waitForElement(row))
		for _ in 0..<3 {
			if row.isHittable { break }
			review.swipeUp()
		}
		XCTAssertTrue(row.isHittable, "Review row could not be scrolled into view")
		row.tap()
	}
	private func time(_ hour: Int, _ minute: Int, _ second: Int, on day: Date) -> Date {
		calendar.date(bySettingHour: hour, minute: minute, second: second, of: day)!
	}
	private func dateString(_ date: Date) -> String {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium; formatter.timeStyle = .medium
		return formatter.string(from: date)
	}
}
