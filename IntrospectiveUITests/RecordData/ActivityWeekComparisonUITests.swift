import XCTest

final class ActivityWeekComparisonUITests: UITest {
	override func openInitialScreen() { openActivitiesScreen() }

	func testComparisonCountsOverlappingRecordsOnceAndShowsAnUnrecordedActivityWeek() throws {
		let calendar = Calendar.autoupdatingCurrent
		let today = calendar.startOfDay(for: Date())
		let recentDay = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: today))
		let priorDay = try XCTUnwrap(calendar.date(byAdding: .day, value: -8, to: today))
		func time(_ hour: Int, on day: Date) throws -> Date {
			try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day))
		}

		let work = ActivityDefinition(name: "Writing", autoNote: false)
		let music = ActivityDefinition(name: "Music", autoNote: false)
		let reading = ActivityDefinition(name: "Reading", autoNote: false)
		seed(activityDefinitions: [work, music, reading], activities: [
			.init(work, start: try time(9, on: recentDay), end: try time(11, on: recentDay)),
			.init(work, start: try time(10, on: recentDay), end: try time(12, on: recentDay)),
			// This other definition stays inside Writing's union, preserving the weekly totals.
			.init(reading, start: try time(10, on: recentDay), end: try time(11, on: recentDay)),
			.init(music, start: try time(13, on: priorDay), end: try time(14, on: priorDay)),
		])

		app.navigationBars.buttons["Review activities"].tap()
		let review = app.tables["activityDayReview"]
		XCTAssertTrue(waitForElement(review))
		XCTAssertTrue(app.segmentedControls["activityReviewDay"].buttons["Yesterday"].isSelected)
		let compare = app.navigationBars.buttons["compareActivityWeeks"]
		XCTAssertTrue(waitForHittableElement(compare))
		compare.tap()

		let comparison = app.tables["activityWeekComparison"]
		XCTAssertTrue(waitForElement(comparison))
		let writing = comparison.cells.containing(.staticText, identifier: work.name).firstMatch
		let previousMusic = comparison.cells.containing(.staticText, identifier: music.name).firstMatch
		XCTAssertTrue(waitForElement(previousMusic))

		let formatter = DateComponentsFormatter()
		formatter.allowedUnits = [.hour, .minute, .second]
		formatter.unitsStyle = .abbreviated
		formatter.maximumUnitCount = 2
		let threeHours = try XCTUnwrap(formatter.string(from: 3 * 3600))
		let oneHour = try XCTUnwrap(formatter.string(from: 3600))

		XCTAssertTrue(containsText("\(threeHours) recorded", in: comparison.cells["activityWeekComparisonRecent"]))
		XCTAssertTrue(containsText("\(oneHour) recorded", in: comparison.cells["activityWeekComparisonPrior"]))
		XCTAssertTrue(containsText("Recent week · No entries", in: previousMusic))
		XCTAssertTrue(containsText("Previous week · \(oneHour)", in: previousMusic))

		if !writing.isHittable { comparison.swipeUp() }
		XCTAssertTrue(waitForElement(writing))
		XCTAssertTrue(containsText("Recent week · \(threeHours)", in: writing))
		XCTAssertTrue(containsText("Previous week · No entries", in: writing))
		XCTAssertTrue(waitForHittableElement(writing))
		writing.tap()
		let details = app.tables["activityWeekDetails"]
		XCTAssertTrue(waitForElement(details))
		let yesterday = details.cells["activityWeekDetail.recent.0"]
		let recordedDay = details.cells["activityWeekDetail.recent.1"]
		XCTAssertTrue(containsText("No entries", in: yesterday))
		XCTAssertTrue(containsText(threeHours, in: recordedDay))

		XCTAssertTrue(waitForHittableElement(recordedDay))
		recordedDay.tap()
		XCTAssertTrue(waitForElement(review))
		let records = review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityReviewRecord."))
		let writingRecords = records.containing(.staticText, identifier: work.name)
		let readingRecords = records.containing(.staticText, identifier: reading.name)
		let gaps = review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityReviewGap."))
		let summary = app.staticTexts["activityReviewSummary"]
		let showAll = app.buttons["showAllActivityReviewActivities"]
		waitForCount(2, in: writingRecords)
		waitForCount(0, in: readingRecords)
		waitForCount(0, in: gaps)
		XCTAssertTrue(waitForElement(summary))
		XCTAssertTrue(summary.label.contains("Showing Writing"))
		XCTAssertTrue(waitForHittableElement(showAll))

		let writingRecordIDs = Set(writingRecords.allElementsBoundByIndex.map { $0.identifier })
		XCTAssertEqual(writingRecordIDs.count, 2)

		// Focus remains explicit on an empty date; gaps for all activities would be misleading here.
		app.segmentedControls["activityReviewDay"].buttons["Yesterday"].tap()
		waitForCount(0, in: records)
		waitForCount(0, in: gaps)
		XCTAssertTrue(summary.label.contains("Showing Writing"))
		XCTAssertTrue(summary.label.contains("No entries on this date"))
		XCTAssertTrue(waitForHittableElement(showAll))
		app.buttons["Previous day"].tap()
		waitForCount(2, in: writingRecords)
		waitForCount(0, in: readingRecords)
		XCTAssertTrue(summary.label.contains("Showing Writing"))

		showAll.tap()
		waitForCount(1, in: readingRecords)
		waitForCount(2, in: writingRecords)
		waitForCount(2, in: gaps)
		XCTAssertEqual(Set(writingRecords.allElementsBoundByIndex.map { $0.identifier }), writingRecordIDs)
		XCTAssertFalse(summary.label.contains("Showing Writing"))
		XCTAssertTrue(waitForDisappearance(showAll))
	}

	private func containsText(_ text: String, in cell: XCUIElement) -> Bool {
		cell.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
	}
}
