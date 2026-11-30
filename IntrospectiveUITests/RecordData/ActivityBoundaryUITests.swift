import XCTest
import CoreGraphics

final class ActivityBoundaryUITests: UITest {
	private let calendar = Calendar.autoupdatingCurrent
	private var yesterday: Date {
		calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
	}
	private var review: XCUIElement { app.tables["activityDayReview"] }
	private var boundaryEditor: XCUIElement { app.tables["activityBoundaryEditor"] }
	private var save: XCUIElement { app.buttons["saveActivityBoundary"] }
	private var undo: XCUIElement { app.buttons["undoActivityRecording"] }

	override func openInitialScreen() { openActivitiesScreen() }

	func testMovingCompletedBoundaryKeepsBothRecordsContentAndOuterTimesAndUndoRestoresIt() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let boundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let end = time(11, 10, 37, on: day).addingTimeInterval(0.875)
		let chosen = time(10, 30, 0, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let lunch = ActivityDefinition(name: "Lunch", autoNote: false)
		seed(activityDefinitions: [work, lunch], activities: [
			.init(work, start: start, end: boundary, note: "Work note", tags: ["Focus"]),
			.init(lunch, start: boundary, end: end, note: "Lunch note", tags: ["Food"]),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRecord."))
		let workID = record(named: work.name).identifier
		let lunchID = record(named: lunch.name).identifier
		openBoundary(for: review.cells[workID])
		XCTAssertFalse(save.isEnabled)
		XCTAssertTrue(boundaryEditor.cells["activityBoundaryTime"].staticTexts[dateString(boundary)].exists)
		chooseTime(chosen)
		XCTAssertTrue(save.isEnabled)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: rows("activityReviewRecord."))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(record(named: lunch.name).identifier, lunchID)
		tapReviewRow(review.cells[workID])
		assertEditor(start: start, end: chosen, note: "Work note", tags: ["Focus"])
		leaveEditor()
		tapReviewRow(review.cells[lunchID])
		assertEditor(start: chosen, end: end, note: "Lunch note", tags: ["Food"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		waitForCount(2, in: rows("activityReviewRecord."))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(record(named: lunch.name).identifier, lunchID)
		tapReviewRow(review.cells[workID])
		assertEditor(start: start, end: boundary, note: "Work note", tags: ["Focus"])
		leaveEditor()
		tapReviewRow(review.cells[lunchID])
		assertEditor(start: boundary, end: end, note: "Lunch note", tags: ["Food"])
	}

	func testMovingRunningBoundaryFiveMinutesAgoZerosSecondsAndLeavesAnotherTimerUnchanged() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let boundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let musicStart = time(8, 0, 37, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let lunch = ActivityDefinition(name: "Lunch", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		seed(activityDefinitions: [work, lunch, music], activities: [
			.init(work, start: start, end: boundary, note: "Work note", tags: ["Focus"]),
			.init(lunch, start: boundary, note: "Current lunch", tags: ["Food"]),
			.init(music, start: musicStart, note: "Independent music"),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRunning."))
		let workID = record(named: work.name).identifier
		let lunchID = running(named: lunch.name).identifier
		let musicID = running(named: music.name).identifier
		openBoundary(for: review.cells[workID])
		let before = Date()
		boundaryEditor.cells["activityBoundaryTime"].tap()
		app.buttons["5 minutes ago"].tap()
		let after = Date()
		XCTAssertTrue(waitForElement(boundaryEditor))
		let chosenText = boundaryEditor.cells["activityBoundaryTime"].staticTexts.element(boundBy: 1).label
		if let chosen = dateFormatter().date(from: chosenText) {
			XCTAssertEqual(calendar.component(.second, from: chosen), 0)
			XCTAssertGreaterThanOrEqual(chosen, fiveMinutesAgo(before))
			XCTAssertLessThanOrEqual(chosen, fiveMinutesAgo(after))
		} else { XCTFail("Could not read the displayed shared time") }
		XCTAssertTrue(save.isEnabled)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: rows("activityReviewRecord."))
		waitForCount(2, in: rows("activityReviewRunning."))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(running(named: lunch.name).identifier, lunchID)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		tapReviewRow(review.cells[workID])
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(chosenText, of: app.tables.cells.staticTexts["end date"])
		waitForValue("Work note", of: app.textViews["activity note"])
		leaveEditor()
		openRunningEditor(named: lunch.name)
		waitForValue(chosenText, of: app.tables.cells.staticTexts["start date"])
		waitForValue("Current lunch", of: app.textViews["activity note"])
		leaveEditor()
		openRunningEditor(named: music.name)
		waitForValue(dateString(musicStart), of: app.tables.cells.staticTexts["start date"])
		waitForValue("Independent music", of: app.textViews["activity note"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(running(named: lunch.name).identifier, lunchID)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		tapReviewRow(review.cells[workID])
		assertEditor(start: start, end: boundary, note: "Work note", tags: ["Focus"])
		leaveEditor()
		openRunningEditor(named: lunch.name)
		waitForValue(dateString(boundary), of: app.tables.cells.staticTexts["start date"])
		waitForValue("Current lunch", of: app.textViews["activity note"])
	}

	func testLeavingTheChangedBoundaryPreviewWithoutSavingKeepsTheOriginalTimes() {
		let day = yesterday
		let start = time(9, 10, 17, on: day)
		let boundary = time(10, 10, 27, on: day)
		let end = time(11, 10, 37, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let lunch = ActivityDefinition(name: "Lunch", autoNote: false)
		seed(activityDefinitions: [work, lunch], activities: [
			.init(work, start: start, end: boundary, note: "Original work"),
			.init(lunch, start: boundary, end: end, note: "Original lunch"),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRecord."))
		let workID = record(named: work.name).identifier
		let lunchID = record(named: lunch.name).identifier
		openBoundary(for: review.cells[workID])
		XCTAssertFalse(save.isEnabled)
		chooseTime(time(10, 30, 0, on: day))
		XCTAssertTrue(save.isEnabled)

		app.navigationBars["Adjust Shared Time"].buttons.element(boundBy: 0).tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: rows("activityReviewRecord."))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(record(named: lunch.name).identifier, lunchID)
		XCTAssertFalse(undo.exists)
		tapReviewRow(review.cells[workID])
		waitForValue(dateString(boundary), of: app.tables.cells.staticTexts["end date"])
		leaveEditor()
		tapReviewRow(review.cells[lunchID])
		waitForValue(dateString(boundary), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(end), of: app.tables.cells.staticTexts["end date"])
		waitForValue("Original lunch", of: app.textViews["activity note"])
	}

	func testChoosingThePreviousBoundaryChangesOnlyThatSharedTime() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let firstBoundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let secondBoundary = time(11, 10, 37, on: day).addingTimeInterval(0.625)
		let end = time(12, 10, 47, on: day).addingTimeInterval(0.875)
		let chosen = time(10, 30, 0, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let lunch = ActivityDefinition(name: "Lunch", autoNote: false)
		let walk = ActivityDefinition(name: "Walk", autoNote: false)
		seed(activityDefinitions: [work, lunch, walk], activities: [
			.init(work, start: start, end: firstBoundary, note: "Work note"),
			.init(lunch, start: firstBoundary, end: secondBoundary, note: "Lunch note"),
			.init(walk, start: secondBoundary, end: end, note: "Walk note"),
		])
		openReview()
		waitForCount(3, in: rows("activityReviewRecord."))
		let workID = record(named: work.name).identifier
		let lunchID = record(named: lunch.name).identifier
		let walkID = record(named: walk.name).identifier
		showBoundaryAction(for: review.cells[lunchID])
		let choices = app.tables["activityBoundaryChoices"]
		XCTAssertTrue(waitForElement(choices))
		waitForCount(2, in: choices.cells)
		let previous = choices.cells.containing(.staticText, identifier: "Previous boundary").firstMatch
		let next = choices.cells.containing(.staticText, identifier: "Next boundary").firstMatch
		XCTAssertTrue(previous.exists); XCTAssertTrue(next.exists)
		XCTAssertFalse(boundaryEditor.exists)
		XCTAssertTrue(waitForHittableElement(previous))
		previous.tap()
		XCTAssertTrue(waitForElement(boundaryEditor))
		XCTAssertTrue(boundaryEditor.cells["activityBoundaryTime"].staticTexts[dateString(firstBoundary)].exists)
		chooseTime(chosen)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(3, in: rows("activityReviewRecord."))
		XCTAssertEqual(record(named: work.name).identifier, workID)
		XCTAssertEqual(record(named: lunch.name).identifier, lunchID)
		XCTAssertEqual(record(named: walk.name).identifier, walkID)
		tapReviewRow(review.cells[workID])
		waitForValue(dateString(chosen), of: app.tables.cells.staticTexts["end date"])
		leaveEditor()
		tapReviewRow(review.cells[lunchID])
		waitForValue(dateString(chosen), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(secondBoundary), of: app.tables.cells.staticTexts["end date"])
		waitForValue("Lunch note", of: app.textViews["activity note"])
		leaveEditor()
		tapReviewRow(review.cells[walkID])
		waitForValue(dateString(secondBoundary), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(end), of: app.tables.cells.staticTexts["end date"])
		waitForValue("Walk note", of: app.textViews["activity note"])
	}

	private func openReview() {
		app.navigationBars.buttons["Review activities"].tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func openBoundary(for row: XCUIElement) {
		showBoundaryAction(for: row)
		XCTAssertTrue(waitForElement(boundaryEditor))
	}
	private func showBoundaryAction(for row: XCUIElement) {
		reveal(row)
		let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
		let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
		start.press(forDuration: 0.05, thenDragTo: end)
		let action = review.buttons["Adjust shared activity time"]
		XCTAssertTrue(waitForHittableElement(action))
		action.tap()
	}
	private func chooseTime(_ date: Date) {
		boundaryEditor.cells["activityBoundaryTime"].tap()
		app.buttons["Choose time…"].tap()
		setDatePicker(to: date)
		app.buttons["save button"].tap()
		XCTAssertTrue(waitForElement(boundaryEditor))
		XCTAssertTrue(boundaryEditor.cells["activityBoundaryTime"].staticTexts[dateString(date)].exists)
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
	private func reveal(_ row: XCUIElement) {
		XCTAssertTrue(waitForElement(row))
		if !row.isHittable { review.swipeDown() }
		for _ in 0..<3 {
			if row.isHittable { break }
			review.swipeUp()
		}
		XCTAssertTrue(row.isHittable, "Review row could not be scrolled into view")
	}
	private func tapReviewRow(_ row: XCUIElement) { reveal(row); row.tap() }
	private func openRunningEditor(named name: String) {
		tapReviewRow(running(named: name))
		app.buttons["Edit record"].tap()
	}
	private func assertEditor(start: Date, end: Date, note: String, tags: Set<String>) {
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(end), of: app.tables.cells.staticTexts["end date"])
		waitForValue(note, of: app.textViews["activity note"])
		let field = app.textFields["activity tags"]
		XCTAssertTrue(waitForElement(field))
		let actual = Set((field.value as? String ?? "").split(separator: ";").map(String.init))
		XCTAssertEqual(actual, tags)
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
