import XCTest
import CoreGraphics

final class ActivityCopyUITests: UITest {
	private let calendar = Calendar.autoupdatingCurrent
	private var yesterday: Date {
		calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
	}
	private var review: XCUIElement { app.tables["activityDayReview"] }
	private var copyEditor: XCUIElement { app.tables["activityCopyEditor"] }
	private var save: XCUIElement { app.buttons["saveActivityCopy"] }
	private var undo: XCUIElement { app.buttons["undoActivityRecording"] }

	override func openInitialScreen() { openActivitiesScreen() }

	func testCopyReusesTheCompletedRecordsDetailsAndDurationAndUndoRemovesOnlyTheCopy() {
		let day = yesterday
		let sourceStart = time(9, 0, 17, on: day).addingTimeInterval(0.125)
		let sourceEnd = time(10, 0, 27, on: day).addingTimeInterval(0.875)
		let destinationStart = time(11, 0, 0, on: day)
		let destinationEnd = destinationStart.addingTimeInterval(sourceEnd.timeIntervalSince(sourceStart))
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let note = "Repeat these details"
		seed(activityDefinitions: [work], activities: [
			.init(work, start: sourceStart, end: sourceEnd, note: note, tags: ["Focus", "Indoor"]),
		])
		openReview()
		waitForCount(1, in: records(named: work.name))
		let sourceID = records(named: work.name).firstMatch.identifier
		openCopy(for: review.cells[sourceID])
		XCTAssertFalse(save.isEnabled)
		XCTAssertTrue(copyEditor.cells["activityCopySource"].staticTexts.matching(NSPredicate(format: "label CONTAINS %@", work.name)).firstMatch.exists)
		chooseStart(destinationStart)
		XCTAssertTrue(copyEditor.cells["activityCopyEnd"].staticTexts[dateString(destinationEnd)].exists)
		XCTAssertTrue(save.isEnabled)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).element(boundBy: 0).identifier, sourceID)
		let copyID = records(named: work.name).element(boundBy: 1).identifier
		XCTAssertNotEqual(copyID, sourceID)
		tapReviewRow(review.cells[sourceID])
		assertEditor(start: sourceStart, end: sourceEnd, note: note, tags: ["Focus", "Indoor"])
		leaveEditor()
		tapReviewRow(review.cells[copyID])
		assertEditor(start: destinationStart, end: destinationEnd, note: note, tags: ["Focus", "Indoor"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(1, in: records(named: work.name))
		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, sourceID)
		XCTAssertFalse(review.cells[copyID].exists)
		tapReviewRow(review.cells[sourceID])
		assertEditor(start: sourceStart, end: sourceEnd, note: note, tags: ["Focus", "Indoor"])
	}

	func testCopyCannotDuplicateTheOriginalIntervalOfTheSameActivity() {
		let day = yesterday
		let sourceStart = time(9, 0, 0, on: day)
		let sourceEnd = time(10, 0, 0, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		seed(activityDefinitions: [work], activities: [
			.init(work, start: sourceStart, end: sourceEnd, note: "Original", tags: ["Original tag"]),
		])
		openReview()
		waitForCount(1, in: records(named: work.name))
		let sourceID = records(named: work.name).firstMatch.identifier
		openCopy(for: review.cells[sourceID])
		chooseStart(sourceStart)
		XCTAssertTrue(copyEditor.cells["activityCopyEnd"].staticTexts[dateString(sourceEnd)].exists)
		XCTAssertTrue(save.isEnabled)

		save.tap()

		let alert = app.alerts["Could not copy activity"]
		XCTAssertTrue(waitForElement(alert))
		XCTAssertTrue(alert.staticTexts["This time overlaps another record of this activity. Choose a separate interval for the copy."].exists)
		alert.buttons["OK"].tap()
		XCTAssertTrue(copyEditor.exists)
		app.navigationBars["Copy Activity"].buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, sourceID)
		XCTAssertFalse(undo.exists)
		tapReviewRow(review.cells[sourceID])
		assertEditor(start: sourceStart, end: sourceEnd, note: "Original", tags: ["Original tag"])
	}

	func testLeavingTheCopyPreviewWithoutSavingKeepsOnlyTheOriginalRecord() {
		let day = yesterday
		let sourceStart = time(9, 10, 17, on: day)
		let sourceEnd = time(10, 10, 27, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		seed(activityDefinitions: [work], activities: [
			.init(work, start: sourceStart, end: sourceEnd, note: "Unchanged source", tags: ["Keep"]),
		])
		openReview()
		waitForCount(1, in: records(named: work.name))
		let sourceID = records(named: work.name).firstMatch.identifier
		openCopy(for: review.cells[sourceID])
		XCTAssertFalse(save.isEnabled)
		chooseStart(time(11, 0, 0, on: day))
		chooseEnd(time(12, 30, 0, on: day))
		XCTAssertTrue(save.isEnabled)

		app.navigationBars["Copy Activity"].buttons.element(boundBy: 0).tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, sourceID)
		XCTAssertFalse(undo.exists)
		tapReviewRow(review.cells[sourceID])
		assertEditor(start: sourceStart, end: sourceEnd, note: "Unchanged source", tags: ["Keep"])
	}

	func testCopyMayOverlapADifferentActivityWithoutChangingThatRecord() {
		let day = yesterday
		let sourceStart = time(9, 0, 0, on: day), sourceEnd = time(10, 0, 0, on: day)
		let destinationStart = time(11, 0, 0, on: day), destinationEnd = time(12, 0, 0, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		seed(activityDefinitions: [work, music], activities: [
			.init(work, start: sourceStart, end: sourceEnd, note: "Work details", tags: ["Focus"]),
			.init(music, start: destinationStart, end: destinationEnd, note: "Independent music", tags: ["Music tag"]),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRecord."))
		let sourceID = records(named: work.name).firstMatch.identifier
		let musicID = records(named: music.name).firstMatch.identifier
		openCopy(for: review.cells[sourceID])
		chooseStart(destinationStart)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(3, in: rows("activityReviewRecord."))
		waitForCount(2, in: records(named: work.name))
		XCTAssertEqual(records(named: music.name).firstMatch.identifier, musicID)
		tapReviewRow(review.cells[musicID])
		assertEditor(start: destinationStart, end: destinationEnd, note: "Independent music", tags: ["Music tag"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(2, in: rows("activityReviewRecord."))
		waitForCount(1, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, sourceID)
		XCTAssertEqual(records(named: music.name).firstMatch.identifier, musicID)
		tapReviewRow(review.cells[musicID])
		assertEditor(start: destinationStart, end: destinationEnd, note: "Independent music", tags: ["Music tag"])
	}

	func testCopyToAnotherDayShowsTheDestinationAndUndoKeepsTheOriginalOnItsOwnDay() {
		let destinationDay = yesterday
		let sourceDay = calendar.date(byAdding: .day, value: -1, to: destinationDay)!
		let sourceStart = time(9, 0, 17, on: sourceDay).addingTimeInterval(0.125)
		let sourceEnd = time(10, 0, 27, on: sourceDay).addingTimeInterval(0.875)
		let destinationStart = time(11, 0, 0, on: destinationDay)
		let destinationEnd = destinationStart.addingTimeInterval(sourceEnd.timeIntervalSince(sourceStart))
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let note = "Details copied across days"
		seed(activityDefinitions: [work], activities: [
			.init(work, start: sourceStart, end: sourceEnd, note: note, tags: ["Repeat"]),
		])
		openReview()
		app.buttons["Previous day"].tap()
		waitForCount(1, in: records(named: work.name))
		let sourceID = records(named: work.name).firstMatch.identifier
		openCopy(for: review.cells[sourceID])
		chooseStart(destinationStart)

		save.tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: records(named: work.name))
		let copyID = records(named: work.name).firstMatch.identifier
		XCTAssertNotEqual(copyID, sourceID)
		XCTAssertFalse(review.cells[sourceID].exists)
		XCTAssertTrue(app.segmentedControls["activityReviewDay"].buttons["Yesterday"].isSelected)
		tapReviewRow(review.cells[copyID])
		assertEditor(start: destinationStart, end: destinationEnd, note: note, tags: ["Repeat"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(0, in: rows("activityReviewRecord."))
		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		app.buttons["Previous day"].tap()
		waitForCount(1, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, sourceID)
		tapReviewRow(review.cells[sourceID])
		assertEditor(start: sourceStart, end: sourceEnd, note: note, tags: ["Repeat"])
	}

	private func openReview() {
		app.navigationBars.buttons["Review activities"].tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func openCopy(for row: XCUIElement) {
		reveal(row)
		let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
		let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
		start.press(forDuration: 0.05, thenDragTo: end)
		let action = review.buttons["Copy activity record"]
		XCTAssertTrue(waitForHittableElement(action))
		action.tap()
		XCTAssertTrue(waitForElement(copyEditor))
	}
	private func chooseStart(_ date: Date) {
		copyEditor.cells["activityCopyStart"].tap()
		app.buttons["Choose time…"].tap()
		setDatePicker(to: date)
		app.buttons["save button"].tap()
		XCTAssertTrue(waitForElement(copyEditor))
		XCTAssertTrue(copyEditor.cells["activityCopyStart"].staticTexts[dateString(date)].exists)
	}
	private func chooseEnd(_ date: Date) {
		copyEditor.cells["activityCopyEnd"].tap()
		app.buttons["Choose time…"].tap()
		setDatePicker(to: date)
		app.buttons["save button"].tap()
		XCTAssertTrue(waitForElement(copyEditor))
		XCTAssertTrue(copyEditor.cells["activityCopyEnd"].staticTexts[dateString(date)].exists)
	}
	private func rows(_ prefix: String) -> XCUIElementQuery {
		review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
	}
	private func records(named name: String) -> XCUIElementQuery {
		rows("activityReviewRecord.").containing(.staticText, identifier: name)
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
	private func dateString(_ date: Date) -> String {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium; formatter.timeStyle = .medium
		return formatter.string(from: date)
	}
}
