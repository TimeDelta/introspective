//
//  MoodLinksDetailTests.swift
//  MoodHealthTests
//
//  Covers the days shown when a Mood Links result is opened.
//

import XCTest
import Common

final class MoodLinksDetailTests: XCTestCase {
	private var calendar: Calendar {
		var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(secondsFromGMT: 0)!; return value
	}
	private let firstDay = ISO8601DateFormatter().date(from: "2024-03-01T00:00:00Z")!

	private func day(_ index: Int, hour: Double = 0) -> Date { firstDay.addingTimeInterval(Double(index) * 86_400 + hour * 3_600) }

	/// Twenty days of moods, with a dose on every third day and the mood high the day after each dose.
	private func doseAnalysis() -> MoodAssociationAnalysis {
		let doseDays = (0 ..< 20).filter { $0 % 3 == 0 }
		let doses = doseDays.map { MoodAssociationDose(medicationID: "m", name: "Sertraline", date: day($0, hour: 9)) }
		let moods = (0 ..< 20).map {
			MoodReviewObservation(date: day($0, hour: 12), rating: doseDays.contains($0 - 1) ? 0.8 : 0.4, minimum: 0, maximum: 1)
		}
		return MoodAssociationAnalysis(moods: moods, activities: [], doses: doses,
			interval: DateInterval(start: day(0), end: day(20)), asOf: day(20), calendar: calendar)
	}

	func testPairedDaysMatchTheDaysTheCorrelationUsed() throws {
		let analysis = doseAnalysis()

		for association in analysis.associations {
			XCTAssertEqual(analysis.pairedDays(for: association).count, association.pairedDayCount, "\(association.lag)")
		}
	}

	func testNextDayPairsShowThePreviousDaysValueOnTheMoodDay() throws {
		let analysis = doseAnalysis()
		let nextDay = try XCTUnwrap(analysis.associations.first { $0.lag == .nextDay })

		let days = analysis.pairedDays(for: nextDay)

		XCTAssertEqual(days.first, MoodAssociationDay(moodDay: day(1), factorValue: 1, moodPosition: 0.8))
		XCTAssertEqual(days[1], MoodAssociationDay(moodDay: day(2), factorValue: 0, moodPosition: 0.4))
		XCTAssertEqual(days.map(\.moodDay), (1 ..< 20).map { day($0) })
	}

	func testAFactorTheAnalysisDoesntHaveHasNoDays() {
		let other = MoodAssociation(factor: MoodAssociationFactor(id: "activity:none", name: "None", kind: .activityMinutes),
			lag: .sameDay, pairedDayCount: 20, effectiveDayCount: 20, correlation: 0.5,
			confidenceInterval: 0 ... 1, pValue: 0.1, adjustedPValue: 0.1)

		XCTAssertTrue(doseAnalysis().pairedDays(for: other).isEmpty)
	}

	func testChartAxisSaysWhichDayTheValueIsFrom() {
		func title(_ kind: MoodAssociationFactorKind, _ lag: MoodAssociationLag) -> String {
			MoodAssociationsViewController.valueAxisTitle(for: MoodAssociation(
				factor: MoodAssociationFactor(id: "x", name: "Walk", kind: kind), lag: lag, pairedDayCount: 20,
				effectiveDayCount: 20, correlation: 0.5, confidenceInterval: 0 ... 1, pValue: 0.1, adjustedPValue: 0.1))
		}

		XCTAssertEqual(title(.activityMinutes, .sameDay), "Minutes of Walk")
		XCTAssertEqual(title(.activityMinutes, .nextDay), "Minutes of Walk the day before")
		XCTAssertEqual(title(.sleepHours, .sameDay), "Hours asleep the night before")
		XCTAssertEqual(title(.sleepHours, .nextDay), "Hours asleep two nights before")
		XCTAssertEqual(title(.restingHeartRate, .sameDay), "Resting heart rate (beats per minute)")
	}
}

final class MoodLinksDaysCSVTests: XCTestCase {
	func testCSVHasAHeaderAndOneRowPerDayInTheCalendarsTimeZone() {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "America/New_York")!
		let firstDay = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7))!
		let secondDay = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8))!
		let days = [
			MoodAssociationDay(moodDay: firstDay, factorValue: 1234.5, moodPosition: 0.25),
			MoodAssociationDay(moodDay: secondDay, factorValue: 0, moodPosition: 2.0 / 3.0),
		]

		XCTAssertEqual(days.csv(factorColumn: "Steps", calendar: calendar), """
			Mood date,Steps,Mood (0 to 1)
			2026-03-07,1234.5,0.25
			2026-03-08,0,0.666667

			""")
	}

	func testCSVQuotesAColumnNameWithACommaOrQuote() {
		let csv = [MoodAssociationDay]().csv(factorColumn: "Minutes of \"Run, fast\"", calendar: .current)

		XCTAssertEqual(csv, "Mood date,\"Minutes of \"\"Run, fast\"\"\",Mood (0 to 1)\n")
	}
}
