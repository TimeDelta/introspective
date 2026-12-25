import XCTest
import Foundation
import Common

/// Expected numbers come from an independent numpy and scipy computation of the same definitions
/// (Pearson r, Bartlett's effective sample size, Student's t, Fisher's z and Benjamini–Hochberg).
final class MoodAssociationAnalyticsTests: XCTestCase {
	private var calendar: Calendar {
		var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(secondsFromGMT: 0)!; return value
	}
	private let firstDay = ISO8601DateFormatter().date(from: "2024-03-01T00:00:00Z")!
	private let walkMinutes: [Double] = [57, 38, 41, 54, 35, 47, 50, 13, 3, 18, 17, 53, 55, 0, 30, 50, 8, 48, 7, 28, 49, 18, 20, 16, 43, 15, 60, 27, 29, 30]
	private let moodPositions: [Double] = [0.72, 0.44, 0.51, 0.42, 0.42, 0.37, 0.61, 0.28, 0.29, 0.34, 0.33, 0.27, 0.62, 0.36, 0.39, 0.41, 0.34, 0.39, 0.29, 0.52, 0.48, 0.45, 0.48, 0.29, 0.49, 0.43, 0.61, 0.39, 0.46, 0.63]

	private func day(_ index: Int, hour: Double = 0) -> Date { firstDay.addingTimeInterval(Double(index) * 86_400 + hour * 3_600) }
	private func interval(days: Int) -> DateInterval { DateInterval(start: day(0), end: day(days)) }
	private func moods(_ positions: [Double]) -> [MoodReviewObservation] {
		positions.enumerated().map { MoodReviewObservation(date: day($0.offset, hour: 12), rating: $0.element, minimum: 0, maximum: 1) }
	}
	private func walks(_ minutes: [Double]) -> [ActivityReviewRecord] {
		minutes.enumerated().compactMap { index, minutes in
			guard minutes > 0 else { return nil }
			return ActivityReviewRecord(id: "walk-\(index)", definitionID: "walk", name: "Walk",
				start: day(index, hour: 8), end: day(index, hour: 8).addingTimeInterval(minutes * 60))
		}
	}

	func testSameDayAndNextDayAssociationsMatchAnIndependentComputation() throws {
		let analysis = MoodAssociationAnalysis(moods: moods(moodPositions), activities: walks(walkMinutes), doses: [],
			interval: interval(days: 30), asOf: day(30), calendar: calendar)
		XCTAssertEqual(analysis.trackedDayCount, 30)
		XCTAssertEqual(analysis.moodDayCount, 30)
		XCTAssertEqual(analysis.associations.count, 2)
		let sameDay = analysis.associations[0], nextDay = analysis.associations[1]
		XCTAssertEqual(sameDay.lag, .sameDay)
		XCTAssertEqual(sameDay.factor, MoodAssociationFactor(id: "activity:walk", name: "Walk", kind: .activityMinutes))
		XCTAssertEqual(sameDay.pairedDayCount, 30)
		XCTAssertEqual(sameDay.effectiveDayCount, 29.452600140242126, accuracy: 1e-9)
		XCTAssertEqual(sameDay.correlation, 0.5769272629133962, accuracy: 1e-9)
		XCTAssertEqual(sameDay.pValue, 0.0009527098958872978, accuracy: 1e-9)
		XCTAssertEqual(sameDay.adjustedPValue, 0.0019054197917745955, accuracy: 1e-9)
		XCTAssertEqual(sameDay.confidenceInterval.lowerBound, 0.26990990407541915, accuracy: 1e-9)
		XCTAssertEqual(sameDay.confidenceInterval.upperBound, 0.777462293905915, accuracy: 1e-9)
		XCTAssertEqual(nextDay.lag, .nextDay)
		XCTAssertEqual(nextDay.pairedDayCount, 29)
		XCTAssertEqual(nextDay.effectiveDayCount, 28.470846802234057, accuracy: 1e-9)
		XCTAssertEqual(nextDay.correlation, 0.05746475472453377, accuracy: 1e-9)
		XCTAssertEqual(nextDay.pValue, 0.7694306653941427, accuracy: 1e-9)
		XCTAssertEqual(nextDay.adjustedPValue, 0.7694306653941427, accuracy: 1e-9)
		XCTAssertEqual(nextDay.confidenceInterval.lowerBound, -0.319261548148999, accuracy: 1e-9)
		XCTAssertEqual(nextDay.confidenceInterval.upperBound, 0.41850722189093004, accuracy: 1e-9)
		XCTAssertTrue(analysis.untestedFactors.isEmpty)
	}

	func testStudentTPValuesMatchScipy() {
		XCTAssertEqual(MoodAssociationStatistics.twoSidedStudentTPValue(t: 2, degreesOfFreedom: 10), 0.07338803477074037, accuracy: 1e-12)
		XCTAssertEqual(MoodAssociationStatistics.twoSidedStudentTPValue(t: -1, degreesOfFreedom: 5.5), 0.35925337481312025, accuracy: 1e-12)
		XCTAssertEqual(MoodAssociationStatistics.twoSidedStudentTPValue(t: 3.5, degreesOfFreedom: 30), 0.0014768074376442532, accuracy: 1e-12)
		XCTAssertEqual(MoodAssociationStatistics.twoSidedStudentTPValue(t: 0, degreesOfFreedom: 12), 1, accuracy: 1e-12)
	}

	func testBenjaminiHochbergKeepsTheInputOrderAndIsMonotone() {
		let adjusted = MoodAssociationStatistics.benjaminiHochberg([0.01, 0.04, 0.03, 0.2])
		XCTAssertEqual(adjusted.count, 4)
		XCTAssertEqual(adjusted[0], 0.04, accuracy: 1e-12)
		XCTAssertEqual(adjusted[1], 0.16 / 3, accuracy: 1e-12)
		XCTAssertEqual(adjusted[2], 0.16 / 3, accuracy: 1e-12)
		XCTAssertEqual(adjusted[3], 0.2, accuracy: 1e-12)
		XCTAssertEqual(MoodAssociationStatistics.benjaminiHochberg([]), [])
	}

	func testEffectiveSampleSizeShrinksWithSharedCarryoverAndNeverGrows() {
		XCTAssertEqual(MoodAssociationStatistics.effectiveSampleSize(pairedCount: 40, firstCarryover: 0.5, secondCarryover: 0.5),
			40 * 0.75 / 1.25, accuracy: 1e-12)
		XCTAssertEqual(MoodAssociationStatistics.effectiveSampleSize(pairedCount: 40, firstCarryover: 0.5, secondCarryover: -0.5), 40)
		XCTAssertEqual(MoodAssociationStatistics.effectiveSampleSize(pairedCount: 40, firstCarryover: 0, secondCarryover: 0.9), 40)
	}

	func testActivityCrossingMidnightCountsItsMinutesOnEachDay() throws {
		// 30 minutes before midnight and 90 after, on every day, so both days hold a value.
		let positions = (0 ..< 20).map { 0.3 + 0.02 * Double($0 % 7) }
		var records = [ActivityReviewRecord]()
		for index in 0 ..< 20 {
			let start = day(index + 1).addingTimeInterval(-Double(30 + index) * 60)
			records.append(ActivityReviewRecord(id: "late-\(index)", definitionID: "late", name: "Late reading",
				start: start, end: day(index + 1).addingTimeInterval(90 * 60)))
		}
		let analysis = MoodAssociationAnalysis(moods: moods(positions), activities: records, doses: [],
			interval: interval(days: 20), asOf: day(20), calendar: calendar)
		let sameDay = try XCTUnwrap(analysis.associations.first { $0.lag == .sameDay })
		// Day 0 holds 30 minutes; each later day holds 90 minutes from the night before plus 30 + index of its own.
		var expectedMinutes = [30.0]
		for index in 1 ..< 20 { expectedMinutes.append(90 + Double(30 + index)) }
		let expected = try XCTUnwrap(MoodAssociationStatistics.pearsonCorrelation(expectedMinutes, positions))
		XCTAssertEqual(sameDay.correlation, expected, accuracy: 1e-12)
	}

	func testNextDayPairsEachDaysDosesWithTheFollowingDaysMood() throws {
		let doseDays = (0 ..< 20).filter { $0 % 3 == 0 }
		let doses = doseDays.map { MoodAssociationDose(medicationID: "m", name: "Sertraline", date: day($0, hour: 9)) }
		// Mood is high exactly on the day after a dose.
		let positions = (0 ..< 20).map { doseDays.contains($0 - 1) ? 0.8 : 0.4 }
		let analysis = MoodAssociationAnalysis(moods: moods(positions), activities: [], doses: doses,
			interval: interval(days: 20), asOf: day(20), calendar: calendar)
		let nextDay = try XCTUnwrap(analysis.associations.first { $0.lag == .nextDay })
		XCTAssertEqual(nextDay.factor.kind, .medicationDoses)
		XCTAssertEqual(nextDay.pairedDayCount, 19)
		XCTAssertEqual(nextDay.correlation, 1, accuracy: 1e-12)
		XCTAssertEqual(nextDay.pValue, 0, accuracy: 1e-12)
	}

	func testFactorsWithTooFewDaysOrNoVariationAreListedAsUntested() {
		let positions = (0 ..< 10).map { 0.3 + 0.05 * Double($0 % 4) }
		let short = MoodAssociationAnalysis(moods: moods(positions), activities: walks(Array(walkMinutes.prefix(10))), doses: [],
			interval: interval(days: 10), asOf: day(10), calendar: calendar)
		XCTAssertTrue(short.associations.isEmpty)
		XCTAssertEqual(short.untestedFactors.map { $0.name }, ["Walk"])

		let steady = MoodAssociationAnalysis(moods: moods(moodPositions), activities: walks([Double](repeating: 20, count: 30)), doses: [],
			interval: interval(days: 30), asOf: day(30), calendar: calendar)
		XCTAssertTrue(steady.associations.isEmpty)
		XCTAssertEqual(steady.untestedFactors.map { $0.name }, ["Walk"])
	}

	func testDaysWithNothingRecordedAreLeftOutRatherThanCountedAsZero() throws {
		// Records exist only on even days; odd days hold nothing and must not become zero-minute days.
		let evenDays = (0 ..< 40).filter { $0 % 2 == 0 }
		let observations = evenDays.map { MoodReviewObservation(date: day($0, hour: 12), rating: moodPositions[$0 % 30], minimum: 0, maximum: 1) }
		let records = evenDays.compactMap { index -> ActivityReviewRecord? in
			let minutes = walkMinutes[index % 30]
			guard minutes > 0 else { return nil }
			return ActivityReviewRecord(id: "walk-\(index)", definitionID: "walk", name: "Walk",
				start: day(index, hour: 8), end: day(index, hour: 8).addingTimeInterval(minutes * 60))
		}
		let analysis = MoodAssociationAnalysis(moods: observations, activities: records, doses: [],
			interval: interval(days: 40), asOf: day(40), calendar: calendar)
		XCTAssertEqual(analysis.trackedDayCount, 20)
		let sameDay = try XCTUnwrap(analysis.associations.first { $0.lag == .sameDay })
		XCTAssertEqual(sameDay.pairedDayCount, 20)
		XCTAssertNil(analysis.associations.first { $0.lag == .nextDay }, "No two tracked days are consecutive")
	}

	func testRatingsOutsideTheirScaleAndFutureRecordsAreIgnored() {
		var observations = moods(moodPositions)
		observations.append(MoodReviewObservation(date: day(3, hour: 13), rating: 7, minimum: 0, maximum: 1))
		observations.append(MoodReviewObservation(date: day(31, hour: 1), rating: 1, minimum: 0, maximum: 1))
		let analysis = MoodAssociationAnalysis(moods: observations, activities: walks(walkMinutes), doses: [],
			interval: interval(days: 32), asOf: day(30), calendar: calendar)
		XCTAssertEqual(analysis.moodDayCount, 30)
		XCTAssertEqual(analysis.associations.first?.correlation ?? 0, 0.5769272629133962, accuracy: 1e-9)
	}

	func testScreenDescribesDirectionLagAndAdjustedNumbersInPlainWords() {
		let walk = MoodAssociationFactor(id: "activity:walk", name: "Walk", kind: .activityMinutes)
		let association = MoodAssociation(factor: walk, lag: .nextDay, pairedDayCount: 30, effectiveDayCount: 28,
			correlation: -0.4123, confidenceInterval: -0.68 ... -0.05, pValue: 0.02, adjustedPValue: 0.0456)
		XCTAssertEqual(MoodAssociationsViewController.summary(for: association),
			"More time on Walk went with a lower mood the next day")
		let details = MoodAssociationsViewController.details(for: association)
		XCTAssertTrue(details.contains("30 days"), details)
		XCTAssertTrue(details.contains("adjusted p"), details)

		let dose = MoodAssociationFactor(id: "medication:m", name: "Sertraline", kind: .medicationDoses)
		let strong = MoodAssociation(factor: dose, lag: .sameDay, pairedDayCount: 40, effectiveDayCount: 40,
			correlation: 0.6, confidenceInterval: 0.36 ... 0.77, pValue: 0.00001, adjustedPValue: 0.00002)
		XCTAssertEqual(MoodAssociationsViewController.summary(for: strong),
			"More doses of Sertraline went with a higher mood the same day")
		XCTAssertTrue(MoodAssociationsViewController.details(for: strong).contains("< 0.001"))
	}

	func testSleepFromTwoSourcesCountsOnceOnTheMorningItEnded() throws {
		// A watch and a phone both record the night from 23:00 to 07:00; the phone also logs a separate nap.
		let night = DateInterval(start: day(0, hour: 23), end: day(1, hour: 7))
		let phoneNight = DateInterval(start: day(0, hour: 23.5), end: day(1, hour: 6.5))
		let nap = DateInterval(start: day(1, hour: 14), end: day(1, hour: 15))
		let hours = MoodAssociationHealth.dailySleepHours(asleep: [phoneNight, night, nap], calendar: calendar)
		XCTAssertEqual(hours.count, 1)
		let morning = try XCTUnwrap(hours.first)
		XCTAssertEqual(morning.day, day(1))
		XCTAssertEqual(morning.value, 9, accuracy: 1e-12)
		XCTAssertEqual(morning.factor, MoodAssociationHealth.sleep)
	}

	func testMeasuredFactorsUseOnlyDaysWithAMeasurementAndAreNeverZeroFilled() throws {
		// Moods on all 30 days; Health measured steps on only 20 of them.
		let measuredDays = (0 ..< 30).filter { $0 % 3 != 1 }
		let steps = measuredDays.map {
			MoodAssociationMeasurement(factor: MoodAssociationHealth.steps, day: day($0, hour: 12), value: walkMinutes[$0] * 100)
		}
		let analysis = MoodAssociationAnalysis(moods: moods(moodPositions), activities: [], doses: [], measurements: steps,
			interval: interval(days: 30), asOf: day(30), calendar: calendar)
		let sameDay = try XCTUnwrap(analysis.associations.first { $0.lag == .sameDay })
		XCTAssertEqual(sameDay.factor.kind, .steps)
		XCTAssertEqual(sameDay.pairedDayCount, measuredDays.count)
		let expected = try XCTUnwrap(MoodAssociationStatistics.pearsonCorrelation(
			measuredDays.map { walkMinutes[$0] * 100 }, measuredDays.map { moodPositions[$0] }))
		XCTAssertEqual(sameDay.correlation, expected, accuracy: 1e-12)
		XCTAssertEqual(analysis.trackedDayCount, 30, "Health measurements don't make a day tracked; the moods do")
	}

	func testHealthMeasurementsAloneDoNotMakeARecordedFactorZeroForThatDay() throws {
		// Steps exist on every day, but the walk activity and moods only on even days.
		let evenDays = (0 ..< 40).filter { $0 % 2 == 0 }
		let observations = evenDays.map { MoodReviewObservation(date: day($0, hour: 12), rating: moodPositions[$0 % 30], minimum: 0, maximum: 1) }
		let records = evenDays.map { index in
			ActivityReviewRecord(id: "walk-\(index)", definitionID: "walk", name: "Walk",
				start: day(index, hour: 8), end: day(index, hour: 8).addingTimeInterval((walkMinutes[index % 30] + 1) * 60))
		}
		let steps = (0 ..< 40).map { MoodAssociationMeasurement(factor: MoodAssociationHealth.steps, day: day($0), value: Double(1_000 + $0)) }
		let analysis = MoodAssociationAnalysis(moods: observations, activities: records, doses: [], measurements: steps,
			interval: interval(days: 40), asOf: day(40), calendar: calendar)
		XCTAssertEqual(analysis.trackedDayCount, 20)
		let walk = try XCTUnwrap(analysis.associations.first { $0.factor.kind == .activityMinutes && $0.lag == .sameDay })
		XCTAssertEqual(walk.pairedDayCount, 20)
	}
}
