import Foundation
import XCTest
import Common

final class ActivityWeekComparisonTests: XCTestCase {
	private func calendar(_ zone: String = "UTC") throws -> Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
		return calendar
	}

	private func date(_ text: String) throws -> Date {
		try XCTUnwrap(ISO8601DateFormatter().date(from: text))
	}

	private func weeks() throws -> ActivityComparisonWeeks {
		try ActivityComparisonWeeks(endingOn: date("2024-07-21T12:00:00Z"),
			asOf: date("2024-07-22T17:00:00Z"), calendar: calendar())
	}

	private func record(_ id: String, definition: String, name: String = "Work",
		start: Date, end: Date? = nil) -> ActivityReviewRecord {
		ActivityReviewRecord(id: id, definitionID: definition, name: name, start: start, end: end)
	}

	func testSelectedHistoricalDayIsIncludedAndTodayOrFutureSelectionsStopAtToday() throws {
		let now = try date("2024-07-22T17:00:00Z")
		let comparisonWeeks = try weeks()
		XCTAssertEqual(comparisonWeeks.recent.start, try date("2024-07-15T00:00:00Z"))
		XCTAssertEqual(comparisonWeeks.recent.end, try date("2024-07-22T00:00:00Z"))
		XCTAssertEqual(comparisonWeeks.prior.start, try date("2024-07-08T00:00:00Z"))
		XCTAssertEqual(comparisonWeeks.prior.end, comparisonWeeks.recent.start)
		for day in [now, try date("2024-07-24T00:00:00Z")] {
			XCTAssertEqual(try ActivityComparisonWeeks(endingOn: day, asOf: now, calendar: calendar()), comparisonWeeks)
		}
		let historical = try ActivityComparisonWeeks(endingOn: date("2024-07-14T23:00:00Z"), asOf: now, calendar: calendar())
		XCTAssertEqual(historical.recent, comparisonWeeks.prior)
	}

	func testWeeksUseLocalDayBoundariesAcrossSpringFallAndSkippedMidnight() throws {
		let cases: [(day: String, start: String, end: String, hours: Double, zone: String)] = [
			("2024-03-10T16:00:00Z", "2024-03-04T05:00:00Z", "2024-03-11T04:00:00Z", 167, "America/New_York"),
			("2024-11-03T17:00:00Z", "2024-10-28T04:00:00Z", "2024-11-04T05:00:00Z", 169, "America/New_York"),
			("2018-11-03T17:00:00Z", "2018-10-28T03:00:00Z", "2018-11-04T03:00:00Z", 168, "America/Sao_Paulo"),
		]
		for value in cases {
			let end = try date(value.end)
			let result = try ActivityComparisonWeeks(endingOn: date(value.day),
				asOf: end.addingTimeInterval(12 * 3600), calendar: calendar(value.zone))
			XCTAssertEqual(result.recent.start, try date(value.start), value.zone)
			XCTAssertEqual(result.recent.end, end, value.zone)
			XCTAssertEqual(result.recent.duration, value.hours * 3600, value.zone)
			XCTAssertEqual(result.prior.duration, 168 * 3600, value.zone)
			XCTAssertEqual(result.prior.end, result.recent.start, value.zone)
		}
	}

	func testDurationUnionsOverlapsPerDefinitionAndAcrossAllActivitiesIndependently() throws {
		let comparisonWeeks = try weeks()
		let start = comparisonWeeks.recent.start
		func timed(_ id: String, definition: String, _ hours: Range<Int>) -> ActivityReviewRecord {
			record(id, definition: definition, start: start.addingTimeInterval(Double(hours.lowerBound) * 3600),
				end: start.addingTimeInterval(Double(hours.upperBound) * 3600))
		}
		let records = [timed("later", definition: "a", 3..<4), timed("nested", definition: "a", 1..<2),
			timed("first", definition: "a", 0..<3), timed("bridge", definition: "a", 2..<3),
			timed("other", definition: "b", 2..<5)]
		let result = ActivityWeekComparison(weeks: comparisonWeeks, records: records)
		XCTAssertEqual(result.rows.map(\.definitionID), ["a", "b"], "Matching names must not combine distinct definitions")
		let expectedDurations: [TimeInterval] = [4 * 3600, 3 * 3600]
		XCTAssertEqual(result.rows.map(\.recentDuration), expectedDurations)
		XCTAssertEqual(result.rows.map(\.priorDuration), [0, 0])
		XCTAssertEqual(result.recentRecorded, 5 * 3600)
		XCTAssertEqual(result.priorRecorded, 0)
	}

	func testCrossWeekAndRunningRecordsAreClippedUsingExactStoredInstants() throws {
		let comparisonWeeks = try weeks()
		let crossing = record("crossing", definition: "crossing", start: comparisonWeeks.prior.start.addingTimeInterval(-10),
			end: comparisonWeeks.recent.start.addingTimeInterval(3600.125))
		let running = record("running", definition: "running", start: comparisonWeeks.recent.end.addingTimeInterval(-1800.875))
		let result = ActivityWeekComparison(weeks: comparisonWeeks, records: [running, crossing])
		XCTAssertEqual(result.rows.map(\.definitionID), ["crossing", "running"])
		XCTAssertEqual(result.rows.map(\.recentDuration), [3600.125, 1800.875])
		XCTAssertEqual(result.rows.map(\.priorDuration), [comparisonWeeks.prior.duration, 0])
		XCTAssertEqual(result.recentRecorded, 5401)
		XCTAssertEqual(result.priorRecorded, comparisonWeeks.prior.duration)
	}

	func testInvalidDatesAndRecordsOutsideBothWeeksAddNoRecordedTime() throws {
		let comparisonWeeks = try weeks()
		let start = comparisonWeeks.prior.start
		let end = comparisonWeeks.recent.end
		let records = [record("before", definition: "before", start: start.addingTimeInterval(-10), end: start),
			record("after", definition: "after", start: end, end: end.addingTimeInterval(10)),
			record("future", definition: "future", start: end.addingTimeInterval(10)),
			record("empty", definition: "empty", start: start, end: start),
			record("reversed", definition: "reversed", start: end, end: start),
			record("bad end", definition: "bad end", start: start, end: Date(timeIntervalSinceReferenceDate: .infinity)),
			record("bad start", definition: "bad start", start: Date(timeIntervalSinceReferenceDate: .nan), end: end)]
		let result = ActivityWeekComparison(weeks: comparisonWeeks, records: records)
		XCTAssertTrue(result.rows.isEmpty)
		XCTAssertEqual(result.recentRecorded, 0)
		XCTAssertEqual(result.priorRecorded, 0)
	}

	func testPriorOnlyActivitiesAreShownAndEqualDurationsSortDeterministically() throws {
		let comparisonWeeks = try weeks()
		let prior = comparisonWeeks.prior.start
		let recent = comparisonWeeks.recent.start
		let records = [record("p3", definition: "third", name: "Zebra", start: prior, end: prior.addingTimeInterval(60)),
			record("p2", definition: "b", name: "Alice", start: prior, end: prior.addingTimeInterval(60)),
			record("p1", definition: "a", name: "Alice", start: prior, end: prior.addingTimeInterval(60)),
			record("new", definition: "new", name: "New", start: recent, end: recent.addingTimeInterval(30)),
			record("old", definition: "old", name: "Old", start: prior, end: prior.addingTimeInterval(90))]
		let result = ActivityWeekComparison(weeks: comparisonWeeks, records: records)
		XCTAssertEqual(result.rows.map(\.definitionID), ["new", "old", "a", "b", "third"])
		XCTAssertEqual(result.rows.map(\.recentDuration), [30, 0, 0, 0, 0])
		XCTAssertEqual(result.rows.map(\.priorDuration), [0, 90, 60, 60, 60])
		XCTAssertEqual(result, ActivityWeekComparison(weeks: comparisonWeeks, records: Array(records.reversed())))
	}

	func testInvalidReferenceDatesThrowBeforeCalendarArithmetic() throws {
		let now = try date("2024-07-22T17:00:00Z")
		let calendar = try calendar()
		for value in [Double.nan, Double.infinity, -Double.infinity, Double.greatestFiniteMagnitude] {
			let invalid = Date(timeIntervalSinceReferenceDate: value)
			XCTAssertThrowsError(try ActivityComparisonWeeks(endingOn: invalid, asOf: now, calendar: calendar))
			XCTAssertThrowsError(try ActivityComparisonWeeks(endingOn: now, asOf: invalid, calendar: calendar))
		}
	}
}
