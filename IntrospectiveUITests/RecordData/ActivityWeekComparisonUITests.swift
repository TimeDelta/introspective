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
		seed(activityDefinitions: [work, music], activities: [
			.init(work, start: try time(9, on: recentDay), end: try time(11, on: recentDay)),
			.init(work, start: try time(10, on: recentDay), end: try time(12, on: recentDay)),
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
		XCTAssertTrue(waitForElement(writing))
		XCTAssertTrue(waitForElement(previousMusic))

		let formatter = DateComponentsFormatter()
		formatter.allowedUnits = [.hour, .minute, .second]
		formatter.unitsStyle = .abbreviated
		formatter.maximumUnitCount = 2
		let threeHours = try XCTUnwrap(formatter.string(from: 3 * 3600))
		let oneHour = try XCTUnwrap(formatter.string(from: 3600))

		XCTAssertTrue(containsText("\(threeHours) recorded", in: comparison.cells["activityWeekComparisonRecent"]))
		XCTAssertTrue(containsText("\(oneHour) recorded", in: comparison.cells["activityWeekComparisonPrior"]))
		XCTAssertTrue(containsText("Recent week · \(threeHours)", in: writing))
		XCTAssertTrue(containsText("Previous week · No entries", in: writing))
		XCTAssertTrue(containsText("Recent week · No entries", in: previousMusic))
		XCTAssertTrue(containsText("Previous week · \(oneHour)", in: previousMusic))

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
		let writingRecords = review.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityReviewRecord."))
			.containing(.staticText, identifier: work.name)
		waitForCount(2, in: writingRecords)
	}

	private func containsText(_ text: String, in cell: XCUIElement) -> Bool {
		cell.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
	}
}
