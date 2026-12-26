import XCTest
import Foundation
import Common

final class DoseScheduleAnalysisTests: XCTestCase {
	private var calendar: Calendar {
		var value = Calendar(identifier: .gregorian)
		value.timeZone = TimeZone(secondsFromGMT: 0)!
		value.firstWeekday = 2
		return value
	}
	/// A Monday.
	private let firstDay = ISO8601DateFormatter().date(from: "2024-03-04T00:00:00Z")!

	private func day(_ index: Int, hour: Double = 0) -> Date {
		firstDay.addingTimeInterval(Double(index) * 86_400 + hour * 3_600)
	}

	private func doses(perDay counts: [Int]) -> [Date] {
		counts.enumerated().flatMap { index, count in (0 ..< count).map { day(index, hour: 8 + Double($0)) } }
	}

	private func medication(_ name: String, times: Double?, unit: Calendar.Component?, startedOn: Date? = nil,
		doses: [Date]) -> DoseScheduleMedication {
		DoseScheduleMedication(id: name, name: name, timesPerTimeUnit: times, timeUnit: unit, startedOn: startedOn,
			doseDates: doses)
	}

	func testDailyScheduleCapsEachDaySoExtraDosesDoNotHideMissedOnes() throws {
		let lithium = medication("Lithium", times: 2, unit: .day, doses: doses(perDay: [2, 2, 1, 2, 3, 2, 2, 1]))
		let analysis = DoseScheduleAnalysis(medications: [lithium], interval: DateInterval(start: day(0), end: day(8)),
			asOf: day(7, hour: 10), calendar: calendar)

		let summary = try XCTUnwrap(analysis.summaries.first)
		XCTAssertEqual(summary.periodUnit, .day)
		XCTAssertEqual(summary.periods.count, 7)
		XCTAssertEqual(summary.periods.first?.interval.start, day(6), "Newest period first")
		XCTAssertEqual(summary.expectedDoses, 14)
		XCTAssertEqual(summary.recordedDoses, 14)
		XCTAssertEqual(summary.countedDoses, 13)
		XCTAssertEqual(summary.extraDoses, 1)
		XCTAssertEqual(summary.shortPeriods, 1)
		XCTAssertEqual(try XCTUnwrap(summary.fractionTaken), 13.0 / 14.0, accuracy: 1e-12)
		XCTAssertEqual(summary.currentPeriod?.recordedDoses, 1, "Today's dose is shown but not counted")
		XCTAssertEqual(DoseScheduleText.headline(for: summary),
			"Recorded 13 of 14 expected doses (93%) over 7 full days.")
		XCTAssertEqual(DoseScheduleText.details(for: summary),
			"1 day had fewer than 2 doses. 1 extra dose beyond the schedule. This day so far: 1 of 2.")
	}

	func testPeriodHoldingTheStartDateIsLeftOutWhenTheMedicationStartedPartwayThrough() throws {
		let started = medication("Sertraline", times: 1, unit: .day, startedOn: day(2, hour: 9),
			doses: doses(perDay: [0, 0, 1, 1, 1, 1, 1]))
		let analysis = DoseScheduleAnalysis(medications: [started], interval: DateInterval(start: day(0), end: day(8)),
			asOf: day(7, hour: 10), calendar: calendar)

		let summary = try XCTUnwrap(analysis.summaries.first)
		XCTAssertEqual(summary.periods.map(\.interval.start), [day(6), day(5), day(4), day(3)])
		XCTAssertEqual(summary.fractionTaken, 1)
		XCTAssertEqual(summary.shortPeriods, 0)
		XCTAssertEqual(DoseScheduleText.details(for: summary), "This day so far: 0 of 1.")
	}

	func testWeeklyScheduleUsesCalendarWeeks() throws {
		let weekly = medication("Vitamin D", times: 3, unit: .weekOfYear, doses: [
			day(0), day(2), day(4),
			day(8), day(10),
			day(14), day(15), day(16), day(17),
			day(21), day(23), day(25),
			day(28),
		])
		let analysis = DoseScheduleAnalysis(medications: [weekly], interval: DateInterval(start: day(0), end: day(30)),
			asOf: day(29, hour: 12), calendar: calendar)

		let summary = try XCTUnwrap(analysis.summaries.first)
		XCTAssertEqual(summary.periodUnit, .week)
		XCTAssertEqual(summary.periods.map(\.interval.start), [day(21), day(14), day(7), day(0)])
		XCTAssertEqual(summary.countedDoses, 11)
		XCTAssertEqual(summary.extraDoses, 1)
		XCTAssertEqual(summary.shortPeriods, 1)
		XCTAssertEqual(summary.currentPeriod?.recordedDoses, 1)
		XCTAssertEqual(DoseScheduleText.headline(for: summary),
			"Recorded 11 of 12 expected doses (92%) over 4 full weeks.")
	}

	func testFewerThanOneDosePerPeriodIsCappedOverTheWholeWindow() throws {
		let everyOtherDay = medication("Iron", times: 0.5, unit: .day, doses: doses(perDay: [1, 0, 1, 0, 1, 0]))
		let analysis = DoseScheduleAnalysis(medications: [everyOtherDay],
			interval: DateInterval(start: day(0), end: day(7)), asOf: day(6, hour: 1), calendar: calendar)

		let summary = try XCTUnwrap(analysis.summaries.first)
		XCTAssertEqual(summary.periods.count, 6)
		XCTAssertEqual(summary.expectedDoses, 3)
		XCTAssertEqual(summary.countedDoses, 3)
		XCTAssertEqual(summary.fractionTaken, 1)
		XCTAssertNil(summary.shortPeriods, "A day with no dose isn't short when one is due every other day")
		XCTAssertEqual(DoseScheduleText.headline(for: summary),
			"Recorded 3 of 3 expected doses (100%) over 6 full days.")
	}

	func testHourlyFrequencyIsCheckedPerDay() throws {
		let everyEightHours = medication("Antibiotic", times: 0.125, unit: .hour, doses: doses(perDay: [3, 2]))
		let analysis = DoseScheduleAnalysis(medications: [everyEightHours],
			interval: DateInterval(start: day(0), end: day(3)), asOf: day(2, hour: 1), calendar: calendar)

		let summary = try XCTUnwrap(analysis.summaries.first)
		XCTAssertEqual(summary.periodUnit, .day)
		XCTAssertEqual(summary.expectedPerPeriod, 3)
		XCTAssertEqual(summary.countedDoses, 5)
		XCTAssertEqual(summary.shortPeriods, 1)
	}

	func testMedicationsWithoutACheckableFrequencyAreListedSeparatelyAndLeastOnScheduleComesFirst() {
		let analysis = DoseScheduleAnalysis(medications: [
			medication("Zinc", times: 1, unit: .day, doses: doses(perDay: [1, 1])),
			medication("Allergy spray", times: nil, unit: nil, doses: []),
			medication("Booster", times: 1, unit: .year, doses: []),
			medication("Aspirin", times: 1, unit: .day, doses: doses(perDay: [1, 0])),
			medication("New", times: 1, unit: .day, startedOn: day(1, hour: 9), doses: []),
		], interval: DateInterval(start: day(0), end: day(3)), asOf: day(2, hour: 1), calendar: calendar)

		XCTAssertEqual(analysis.summaries.map(\.name), ["Aspirin", "Zinc", "New"])
		XCTAssertEqual(analysis.unscheduled, ["Allergy spray"])
		XCTAssertEqual(analysis.unsupported, ["Booster"])
		XCTAssertEqual(DoseScheduleText.headline(for: analysis.summaries[2]),
			"No full day since this medication started.")
	}
}
