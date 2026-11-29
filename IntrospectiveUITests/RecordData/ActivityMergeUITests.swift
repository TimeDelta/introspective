import XCTest
import CoreGraphics

final class ActivityMergeUITests: UITest {
	private let calendar = Calendar.autoupdatingCurrent
	private var yesterday: Date {
		calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
	}
	private var review: XCUIElement { app.tables["activityDayReview"] }
	private var mergeEditor: XCUIElement { app.tables["activityMergeEditor"] }
	private var undo: XCUIElement { app.buttons["undoActivityRecording"] }

	override func openInitialScreen() { openActivitiesScreen() }

	func testMergingCompletedRecordsKeepsBothNotesAndTagsAndUndoRestoresEachOriginal() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let boundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let end = time(11, 10, 37, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let firstNote = "First note", secondNote = "Second note"
		let combinedNote = firstNote + "\n\n" + secondNote
		seed(activityDefinitions: [work], activities: [
			.init(work, start: start, end: boundary, note: firstNote, tags: ["Focus", "Shared"]),
			.init(work, start: boundary, end: end, note: secondNote, tags: ["Indoor", "Shared"]),
		])
		openReview()
		waitForCount(2, in: records(named: work.name))
		let firstID = records(named: work.name).element(boundBy: 0).identifier
		let secondID = records(named: work.name).element(boundBy: 1).identifier
		openMerge(for: review.cells[firstID])
		XCTAssertTrue(mergeEditor.cells["activityMergeNotes"].staticTexts[combinedNote].exists)
		let tagsPreview = mergeEditor.cells["activityMergeTags"].staticTexts.element(boundBy: 1).label
		for tag in ["Focus", "Indoor", "Shared"] { XCTAssertTrue(tagsPreview.contains(tag)) }

		app.buttons["saveActivityMerge"].tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(1, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, firstID)
		XCTAssertFalse(review.cells[secondID].exists)
		tapReviewRow(review.cells[firstID])
		assertEditor(start: start, end: end, note: combinedNote, tags: ["Focus", "Indoor", "Shared"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(2, in: records(named: work.name))
		waitForCount(0, in: app.buttons.matching(identifier: "undoActivityRecording"))
		XCTAssertEqual(records(named: work.name).element(boundBy: 0).identifier, firstID)
		let restoredSecondID = records(named: work.name).element(boundBy: 1).identifier
		XCTAssertNotEqual(restoredSecondID, secondID)
		tapReviewRow(review.cells[firstID])
		assertEditor(start: start, end: boundary, note: firstNote, tags: ["Focus", "Shared"])
		leaveEditor()
		tapReviewRow(review.cells[restoredSecondID])
		assertEditor(start: boundary, end: end, note: secondNote, tags: ["Indoor", "Shared"])
	}

	func testMergingIntoRunningRecordAndUndoPreservesTheConcurrentTimer() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let boundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let musicStart = time(8, 0, 37, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		seed(activityDefinitions: [work, music], activities: [
			.init(work, start: start, end: boundary, note: "Earlier work"),
			.init(work, start: boundary, note: "Current work"),
			.init(music, start: musicStart, note: "Independent music"),
		])
		openReview()
		waitForCount(2, in: rows("activityReviewRunning."))
		waitForCount(1, in: records(named: work.name))
		let firstID = records(named: work.name).firstMatch.identifier
		let secondID = running(named: work.name).identifier
		let musicID = running(named: music.name).identifier
		openMerge(for: review.cells[firstID])
		app.buttons["saveActivityMerge"].tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(0, in: rows("activityReviewRecord."))
		waitForCount(2, in: rows("activityReviewRunning."))
		let mergedID = running(named: work.name).identifier
		XCTAssertEqual(mergedID, firstID.replacingOccurrences(of: "activityReviewRecord.", with: "activityReviewRunning."))
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		openRunningEditor(named: work.name)
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue("Earlier work\n\nCurrent work", of: app.textViews["activity note"])
		leaveEditor()
		XCTAssertTrue(waitForHittableElement(undo))
		undo.tap()

		waitForCount(1, in: records(named: work.name))
		waitForCount(2, in: rows("activityReviewRunning."))
		XCTAssertEqual(records(named: work.name).firstMatch.identifier, firstID)
		XCTAssertNotEqual(running(named: work.name).identifier, secondID)
		XCTAssertNotEqual(running(named: work.name).identifier, mergedID)
		XCTAssertEqual(running(named: music.name).identifier, musicID)
		tapReviewRow(review.cells[firstID])
		waitForValue(dateString(start), of: app.tables.cells.staticTexts["start date"])
		waitForValue(dateString(boundary), of: app.tables.cells.staticTexts["end date"])
		waitForValue("Earlier work", of: app.textViews["activity note"])
		leaveEditor()
		openRunningEditor(named: work.name)
		waitForValue(dateString(boundary), of: app.tables.cells.staticTexts["start date"])
		waitForValue("Current work", of: app.textViews["activity note"])
		leaveEditor()
		openRunningEditor(named: music.name)
		waitForValue(dateString(musicStart), of: app.tables.cells.staticTexts["start date"])
		waitForValue("Independent music", of: app.textViews["activity note"])
	}

	func testLeavingMergePreviewWithoutSavingKeepsBothRecordsAndTheirSeparateTags() {
		let day = yesterday
		let start = time(9, 10, 17, on: day)
		let boundary = time(10, 10, 27, on: day)
		let end = time(11, 10, 37, on: day)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		seed(activityDefinitions: [work], activities: [
			.init(work, start: start, end: boundary, note: "Same note", tags: ["First"]),
			.init(work, start: boundary, end: end, note: "Same note", tags: ["Second"]),
		])
		openReview()
		waitForCount(2, in: records(named: work.name))
		let firstID = records(named: work.name).element(boundBy: 0).identifier
		let secondID = records(named: work.name).element(boundBy: 1).identifier
		openMerge(for: review.cells[firstID])
		XCTAssertTrue(mergeEditor.cells["activityMergeNotes"].staticTexts["Same note"].exists)

		app.navigationBars["Merge Activities"].buttons.element(boundBy: 0).tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).element(boundBy: 0).identifier, firstID)
		XCTAssertEqual(records(named: work.name).element(boundBy: 1).identifier, secondID)
		XCTAssertFalse(undo.exists)
		tapReviewRow(review.cells[firstID])
		assertEditor(start: start, end: boundary, note: "Same note", tags: ["First"])
		leaveEditor()
		tapReviewRow(review.cells[secondID])
		assertEditor(start: boundary, end: end, note: "Same note", tags: ["Second"])
	}

	func testChoosingPreviousNeighborMergesOnlyThatPairAndLeavesTheNextRecordUnchanged() {
		let day = yesterday
		let start = time(9, 10, 17, on: day).addingTimeInterval(0.125)
		let firstBoundary = time(10, 10, 27, on: day).addingTimeInterval(0.375)
		let secondBoundary = time(11, 10, 37, on: day).addingTimeInterval(0.625)
		let end = time(12, 10, 47, on: day).addingTimeInterval(0.875)
		let work = ActivityDefinition(name: "Work", autoNote: false)
		seed(activityDefinitions: [work], activities: [
			.init(work, start: start, end: firstBoundary, note: "Previous note", tags: ["Previous"]),
			.init(work, start: firstBoundary, end: secondBoundary, note: "Middle note", tags: ["Middle"]),
			.init(work, start: secondBoundary, end: end, note: "Next note", tags: ["Next"]),
		])
		openReview()
		waitForCount(3, in: records(named: work.name))
		let firstID = records(named: work.name).element(boundBy: 0).identifier
		let middleID = records(named: work.name).element(boundBy: 1).identifier
		let nextID = records(named: work.name).element(boundBy: 2).identifier
		showMergeAction(for: review.cells[middleID])
		let choices = app.tables["activityMergeChoices"]
		XCTAssertTrue(waitForElement(choices))
		waitForCount(2, in: choices.cells)
		let previous = choices.cells.containing(.staticText, identifier: "Merge with previous").firstMatch
		let next = choices.cells.containing(.staticText, identifier: "Merge with next").firstMatch
		XCTAssertTrue(previous.exists); XCTAssertTrue(next.exists)
		XCTAssertTrue(previous.staticTexts.element(boundBy: 1).label.contains("Previous note"))
		XCTAssertTrue(next.staticTexts.element(boundBy: 1).label.contains("Next note"))
		XCTAssertFalse(mergeEditor.exists)
		// Leaving the chooser does not infer or save either possible pair.
		app.navigationBars["Choose Adjacent Record"].buttons.element(boundBy: 0).tap()
		XCTAssertTrue(waitForElement(review))
		waitForCount(3, in: records(named: work.name))
		XCTAssertTrue(review.cells[firstID].exists)
		XCTAssertTrue(review.cells[middleID].exists)
		XCTAssertTrue(review.cells[nextID].exists)
		showMergeAction(for: review.cells[middleID])
		XCTAssertTrue(waitForElement(choices))
		XCTAssertTrue(waitForHittableElement(previous))
		previous.tap()
		XCTAssertTrue(waitForElement(mergeEditor))
		XCTAssertTrue(mergeEditor.cells["activityMergeNotes"].staticTexts["Previous note\n\nMiddle note"].exists)
		XCTAssertFalse(mergeEditor.cells["activityMergeNotes"].staticTexts["Next note"].exists)

		app.buttons["saveActivityMerge"].tap()

		XCTAssertTrue(waitForElement(review))
		waitForCount(2, in: records(named: work.name))
		XCTAssertEqual(records(named: work.name).element(boundBy: 0).identifier, firstID)
		XCTAssertFalse(review.cells[middleID].exists)
		XCTAssertEqual(records(named: work.name).element(boundBy: 1).identifier, nextID)
		tapReviewRow(review.cells[firstID])
		assertEditor(start: start, end: secondBoundary, note: "Previous note\n\nMiddle note", tags: ["Previous", "Middle"])
		leaveEditor()
		tapReviewRow(review.cells[nextID])
		assertEditor(start: secondBoundary, end: end, note: "Next note", tags: ["Next"])
	}

	private func openReview() {
		app.navigationBars.buttons["Review activities"].tap()
		XCTAssertTrue(waitForElement(review))
	}
	private func openMerge(for row: XCUIElement) {
		showMergeAction(for: row)
		XCTAssertTrue(waitForElement(mergeEditor))
	}
	private func showMergeAction(for row: XCUIElement) {
		reveal(row)
		let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
		let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
		start.press(forDuration: 0.05, thenDragTo: end)
		let action = review.buttons["Merge activity records"]
		XCTAssertTrue(waitForHittableElement(action))
		action.tap()
	}
	private func records(named name: String) -> XCUIElementQuery {
		rows("activityReviewRecord.").containing(.staticText, identifier: name)
	}
	private func running(named name: String) -> XCUIElement {
		rows("activityReviewRunning.").containing(.staticText, identifier: name).firstMatch
	}
	private func rows(_ prefix: String) -> XCUIElementQuery {
		review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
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
	private func dateString(_ date: Date) -> String {
		let formatter = DateFormatter()
		formatter.dateStyle = .medium; formatter.timeStyle = .medium
		return formatter.string(from: date)
	}
}
