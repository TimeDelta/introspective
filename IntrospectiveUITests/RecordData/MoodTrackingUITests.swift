import XCTest

final class MoodTrackingUITests: UITest {
	private func openTools() {
		app.tabBars.buttons["Record"].tap()
		app.navigationBars.buttons["Check-ins"].tap()
	}
	func testMoodWheelSavesAndEditsMultipleFeelingsWithIndependentLevels() {
		seed(moods: [Mood(7, "An overall rating", timestamp: Date().addingTimeInterval(-3600))])
		openTools()
		app.tables.staticTexts["Mood Wheel"].tap()
		let editor = app.scrollViews["moodWheelScroll"]
		XCTAssertTrue(waitForElement(editor))
		let save = app.buttons["saveMoodWheel"]
		XCTAssertFalse(save.isEnabled)
		let interest = app.buttons["moodWheelEmotion.interest"]
		let boredom = app.buttons["moodWheelEmotion.boredom"]
		XCTAssertTrue(waitForHittableElement(interest))
		interest.tap()
		XCTAssertTrue(waitForHittableElement(boredom))
		boredom.tap()
		let mild = app.buttons["moodWheelLevel.2"]
		reveal(mild, in: editor)
		mild.tap()
		let note = app.textViews["moodWheelNote"]
		reveal(note, in: editor)
		setTextFor(field: note, to: "Took a pause")
		XCTAssertTrue(waitForHittableElement(save))
		save.tap()

		let tools = app.navigationBars["Mood Check-ins"]
		XCTAssertTrue(waitForElement(tools))
		tools.buttons.firstMatch.tap()
		let historyButton = app.navigationBars.buttons["Mood History"]
		XCTAssertTrue(waitForHittableElement(historyButton))
		historyButton.tap()
		let history = app.tables["moodHistory"]
		XCTAssertTrue(waitForElement(history))
		XCTAssertTrue(waitForElement(history.staticTexts["An overall rating"]))
		let entry = history.cells["moodWheelHistoryEntry"].firstMatch
		reveal(entry, in: history)
		let title = NSPredicate(format: "label CONTAINS %@", "Interest 3/5 · Boredom 2/5")
		XCTAssertTrue(entry.staticTexts.matching(title).firstMatch.exists)
		XCTAssertTrue(entry.staticTexts["Took a pause"].exists)
		entry.tap()

		XCTAssertTrue(waitForElement(app.navigationBars["Edit Mood Check-in"]))
		let interestChip = app.buttons["moodWheelSelected.interest"]
		let boredomChip = app.buttons["moodWheelSelected.boredom"]
		reveal(interestChip, in: editor)
		waitForValue("Level 3 of 5", of: interestChip)
		waitForValue("Level 2 of 5", of: boredomChip)
		let remove = app.buttons["removeMoodWheel.interest"]
		reveal(remove, in: editor)
		remove.tap()
		XCTAssertTrue(waitForDisappearance(interestChip))
		waitForValue("Level 2 of 5", of: boredomChip)
		XCTAssertTrue(waitForHittableElement(save))
		save.tap()

		XCTAssertTrue(waitForElement(history))
		reveal(entry, in: history)
		XCTAssertTrue(entry.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Boredom 2/5")).firstMatch.exists)
		XCTAssertFalse(entry.staticTexts.matching(title).firstMatch.exists)
		XCTAssertEqual(history.cells.matching(identifier: "moodWheelHistoryEntry").count, 1)
	}
	private func reveal(_ element: XCUIElement, in container: XCUIElement) {
		for _ in 0..<4 {
			if element.exists && element.isHittable { return }
			container.swipeUp()
		}
		XCTAssertTrue(waitForHittableElement(element))
	}
	func testWeeklyComparisonDrillsIntoTheActualPeriodEntries() {
		let calendar = Calendar.current, now = Date()
		let recent = calendar.date(byAdding: .day, value: -1, to: now)!
		let previous = calendar.date(byAdding: .day, value: -8, to: now)!
		seed(moods: [Mood(2, "Recent period note", timestamp: recent), Mood(8, "Previous period note", timestamp: previous)])
		openTools(); app.tables.staticTexts["Weekly Review"].tap()
		XCTAssertTrue(app.tables["weeklyMoodReview"].waitForExistence(timeout: 5))
		// Resolve through the label instead of an eager cell array while the table updates.
		let recentLabel = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Recent: '")).firstMatch
		XCTAssertTrue(recentLabel.waitForExistence(timeout: 5)); recentLabel.tap()
		XCTAssertTrue(app.navigationBars["Period Check-ins"].waitForExistence(timeout: 5))
		XCTAssertTrue(app.tables.staticTexts["Recent period note"].exists)
		XCTAssertFalse(app.tables.staticTexts["Previous period note"].exists)
	}
	func testCreatePresetRecordItAndQueryItsSavedRatingAndNote() {
		openTools(); app.tables.staticTexts["Check-in Presets"].tap()
		app.navigationBars.buttons["Add"].tap()
		setTextFor(field: app.textFields["moodPresetName"], to: "Evening")
		setTextFor(field: app.textFields["moodPresetRating"], to: "7")
		setTextFor(field: app.textFields["moodPresetMinimum"], to: "1")
		setTextFor(field: app.textFields["moodPresetMaximum"], to: "10")
		setTextFor(field: app.textFields["moodPresetNote"], to: "Quiet evening", perCharacter: true)
		app.navigationBars.buttons["Save"].tap()
		let preset = app.tables.staticTexts["Evening"]
		XCTAssertTrue(preset.waitForExistence(timeout: 5)); preset.tap()
		runQueryForAll("Mood")
		XCTAssertEqual(app.tables.cells.staticTexts["mood"].value as? String, "7 (1-10)")
		XCTAssertEqual(app.tables.cells.staticTexts["note"].value as? String, "Quiet evening")
	}
	func testMoodWheelRecordsAMissedCheckInAtItsChosenTime() {
		let calendar = Calendar.autoupdatingCurrent
		let day = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: Date()))!
		let earlier = calendar.date(bySettingHour: 9, minute: 25, second: 0, of: day)!
		openTools()
		app.tables.staticTexts["Mood Wheel"].tap()
		let editor = app.scrollViews["moodWheelScroll"]
		XCTAssertTrue(waitForElement(editor))
		let neutral = app.buttons["moodWheelEmotion.neutral"]
		XCTAssertTrue(waitForHittableElement(neutral))
		neutral.tap()

		let time = app.segmentedControls["moodWheelTime"]
		reveal(time, in: editor)
		XCTAssertTrue(time.buttons["Now"].isSelected)
		time.buttons["Earlier"].tap()
		reveal(app.pickerWheels.firstMatch, in: editor)
		setDatePicker(to: earlier)
		let save = app.buttons["saveMoodWheel"]
		XCTAssertTrue(waitForHittableElement(save))
		save.tap()

		let tools = app.navigationBars["Mood Check-ins"]
		XCTAssertTrue(waitForElement(tools))
		tools.buttons.firstMatch.tap()
		let historyButton = app.navigationBars.buttons["Mood History"]
		XCTAssertTrue(waitForHittableElement(historyButton))
		historyButton.tap()
		let history = app.tables["moodHistory"]
		XCTAssertTrue(waitForElement(history))
		let entry = history.cells["moodWheelHistoryEntry"].firstMatch
		reveal(entry, in: history)
		let formatter = DateFormatter()
		formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
		formatter.dateStyle = .medium; formatter.timeStyle = .short
		let title = formatter.string(from: earlier) + " · Neutral"
		XCTAssertTrue(entry.staticTexts[title].exists)
	}

	func testRemindersStartDisabledAndTimeSelectionCanBeSavedWithoutPermission() {
		openTools(); app.tables.staticTexts["Reminders"].tap()
		XCTAssertTrue(app.tables["moodReminders"].waitForExistence(timeout: 5))
		XCTAssertEqual(app.switches["Enable reminders"].value as? String, "0")
		app.tables.staticTexts["Add time"].tap()
		XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
		app.navigationBars.buttons["Done"].tap()
		app.navigationBars.buttons["Save"].tap()
		XCTAssertTrue(app.navigationBars["Mood Check-ins"].waitForExistence(timeout: 5))
		app.tables.staticTexts["Reminders"].tap()
		XCTAssertEqual(app.switches["Enable reminders"].value as? String, "0")
		XCTAssertEqual(app.switches["Skip recorded days"].value as? String, "1")
	}
}
