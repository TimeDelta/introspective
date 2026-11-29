import XCTest

final class ActivitySplitUndoUITests: UITest {
	private let calendar = Calendar.autoupdatingCurrent
	private var yesterday: Date {
		calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
	}
	private var review: XCUIElement { app.tables["activityDayReview"] }
	private var splitEditor: XCUIElement { app.tables["activitySplitEditor"] }
	private var undo: XCUIElement { app.buttons["undoActivityRecording"] }

	override func openInitialScreen() { openActivitiesScreen() }

	func testUndoCompletedSplitFromResultsRestoresOneOriginalRecordAndItsOuterTimes() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let end = time(11, 10, 27, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		let note = "Keep the original note"
		seed(activityDefinitions: [work, walk], activities: [.init(work, start: start, end: end, note: note)])
		runAllActivitiesQuery()
		tapResult(named: work.name)
		openSplit()
		chooseSecondActivity(walk)
		app.buttons["saveActivitySplit"].tap()
		waitForCount(1, in: results(named: work.name))
		waitForCount(1, in: results(named: walk.name))
		waitForCount(2, in: app.tables.cells.containing(.staticText, identifier: note))

		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(1, in: results(named: work.name))
		waitForCount(0, in: results(named: walk.name))
		waitForCount(1, in: app.tables.cells.containing(.staticText, identifier: note))
		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		tapResult(named: work.name)
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(end), of: app.tables.cells.staticTexts["end date"])
		waitForValue(note, of: app.textViews["activity note"])
	}

	func testUndoBackdatedRunningSplitRestoresOriginalInstanceAndLeavesOtherTimerRunning() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let musicStart = time(8, 30, 27, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		let note = "Original running note"
		seed(activityDefinitions: [work, walk, music], activities: [
			.init(work, start: start, note: note), .init(music, start: musicStart),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRunning."))
		let originalID = running(named: work.name).identifier
		let otherID = running(named: music.name).identifier
		openRunningEditor(named: work.name)
		openSplit()
		let before = Date()
		splitEditor.cells["activitySplitTime"].tap()
		app.buttons["5 minutes ago"].tap()
		let after = Date()
		let boundaryText = splitEditor.cells["activitySplitTime"].staticTexts.element(boundBy: 1).label
		let formatter = dateFormatter()
		if let boundary = formatter.date(from: boundaryText) {
			XCTAssertEqual(calendar.component(.second, from: boundary), 0)
			XCTAssertGreaterThanOrEqual(boundary, fiveMinutesAgo(before))
			XCTAssertLessThanOrEqual(boundary, fiveMinutesAgo(after))
		} else { XCTFail("Could not read the displayed split time") }
		chooseSecondActivity(walk)
		app.buttons["saveActivitySplit"].tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: rows("activityReviewRunning."))
		XCTAssertTrue(running(named: walk.name).exists)
		XCTAssertTrue(running(named: music.name).exists)
		XCTAssertFalse(running(named: work.name).exists)

		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(2, in: rows("activityReviewRunning."))
		waitForCount(0, in: rows("activityReviewRecord."))
		XCTAssertEqual(running(named: work.name).identifier, originalID)
		XCTAssertEqual(running(named: music.name).identifier, otherID)
		XCTAssertFalse(running(named: walk.name).exists)
		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		openRunningEditor(named: work.name)
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(note, of: app.textViews["activity note"])
		leaveEditor()
		openRunningEditor(named: music.name)
		waitForValue(dateString(musicStart), of: app.tables.cells.staticTexts["start date"])
	}

	func testUndoSplitAfterEditingSecondPartPreservesBothRecordsAndTheNewNote() {
		let day = yesterday
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		seed(activityDefinitions: [work, walk], activities: [
			.init(work, start: time(9, 10, 17, on: day), end: time(11, 10, 27, on: day), note: "Original"),
		])
		runAllActivitiesQuery()
		tapResult(named: work.name)
		openSplit()
		chooseSecondActivity(walk)
		app.buttons["saveActivitySplit"].tap()
		waitForCount(1, in: results(named: walk.name))
		tapResult(named: walk.name)
		let note = app.textViews["activity note"]
		XCTAssertTrue(waitForHittableElement(note))
		setTextFor(field: note, to: "Keep this later edit")
		waitForValue("Keep this later edit", of: note)
		app.navigationBars.buttons["Save"].tap()
		waitForCount(1, in: app.tables.cells.containing(.staticText, identifier: "Keep this later edit"))

		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		let alert = app.alerts["Could not undo activity"]
		XCTAssertTrue(waitForElement(alert))
		alert.buttons["OK"].tap()
		waitForCount(1, in: results(named: work.name))
		waitForCount(1, in: results(named: walk.name))
		waitForCount(1, in: app.tables.cells.containing(.staticText, identifier: "Original"))
		waitForCount(1, in: app.tables.cells.containing(.staticText, identifier: "Keep this later edit"))
		tapResult(named: walk.name)
		waitForValue("Keep this later edit", of: app.textViews["activity note"])
	}

	private func openReview() {
		app.navigationBars.buttons["Review activities"].tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func runAllActivitiesQuery() {
		app.tabBars.buttons["Explore"].tap()
		app.collectionViews.staticTexts["Query"].tap()
		skipInstructionsIfPresent(.query)
		app.tables.cells.allElementsBoundByIndex[0].tap()
		setPicker(to: "Activity")
		app.buttons["save button"].tap()
		app.buttons["Run"].tap()
	}
	private func results(named name: String) -> XCUIElementQuery {
		app.tables.cells.containing(.staticText, identifier: name)
	}
	private func tapResult(named name: String) {
		let row = results(named: name).firstMatch
		XCTAssertTrue(waitForHittableElement(row))
		row.tap()
	}
	private func openSplit() {
		let split = app.buttons["splitActivity"]
		XCTAssertTrue(waitForHittableElement(split))
		split.tap()
		XCTAssertTrue(waitForElement(splitEditor))
	}
	private func chooseSecondActivity(_ definition: ActivityDefinition) {
		splitEditor.cells["activitySplitDefinition"].tap()
		let chooser = app.tables["activitySplitDefinitions"]
		XCTAssertTrue(waitForElement(chooser))
		chooser.cells.containing(.staticText, identifier: definition.name).firstMatch.tap()
		XCTAssertTrue(waitForElement(splitEditor))
	}
	private func rows(_ prefix: String) -> XCUIElementQuery {
		review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
	}
	private func running(named name: String) -> XCUIElement {
		rows("activityReviewRunning.").containing(.staticText, identifier: name).firstMatch
	}
	private func openRunningEditor(named name: String) {
		let row = running(named: name)
		XCTAssertTrue(waitForHittableElement(row))
		row.tap()
		app.buttons["Edit record"].tap()
	}
	private func leaveEditor() {
		app.navigationBars.buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func time(_ hour: Int, _ minute: Int, _ second: Int, on day: Date) -> Date {
		calendar.date(bySettingHour: hour, minute: minute, second: second, of: day)!
	}
	private func dateFormatter() -> DateFormatter {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium; formatter.timeStyle = .medium
		return formatter
	}
	private func dateString(_ date: Date) -> String { dateFormatter().string(from: date) }
	private func fiveMinutesAgo(_ date: Date) -> Date {
		let shifted = calendar.date(byAdding: .minute, value: -5, to: date)!
		return calendar.dateInterval(of: .minute, for: shifted)!.start
	}
}
