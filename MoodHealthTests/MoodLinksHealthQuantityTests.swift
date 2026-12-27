//
//  MoodLinksHealthQuantityTests.swift
//  MoodHealthTests
//
//  Covers the Apple Health quantities that Mood Links reads as one value per day.
//

import HealthKit
import XCTest
import DependencyInjection
import Common
import Samples

/// Answers Mood Links' Health reads: no sleep or steps, and fixed daily values for each quantity type.
private final class DailyQuantityProvider: HealthKitUtil, HealthDailyStatisticsReading, InjectionProvider {
	let types: [Any.Type] = [HealthKitUtil.self]
	var valuesByIdentifier = [String: [Date: Double]]()
	private(set) var requests = [(identifier: String, unit: HKUnit, options: HKStatisticsOptions)]()

	func get<Value>(_ type: Value.Type) throws -> Value { self as! Value }
	func setTimeZoneIfApplicable(for date: inout Date, from sample: HKSample) {}
	func calculate(_ calculation: HKStatisticsOptions, _ type: HealthKitQuantitySample.Type,
		from startDate: Date, to endDate: Date, callback: @escaping (Double?, Error?) -> Void) {
		callback(nil, nil)
	}
	func getSamples(for type: HealthKitSample.Type, from startDate: Date?, to endDate: Date?,
		predicate: NSPredicate?, callback: @escaping ([HKSample]?, Error?) -> Void) -> (() -> Void) {
		callback([], nil); return {}
	}
	func preferredUnitFor(_ typeId: HKQuantityTypeIdentifier) -> HKUnit? { nil }
	func getAuthorization(callback: @escaping (Error?) -> Void) { callback(nil) }
	func dailyStatistics(for quantityType: HKQuantityType, unit: HKUnit, options: HKStatisticsOptions,
		from startDate: Date, to endDate: Date, calendar: Calendar, callback: @escaping ([Date: Double]) -> Void) {
		requests.append((quantityType.identifier, unit, options))
		callback(valuesByIdentifier[quantityType.identifier] ?? [:])
	}
}

final class MoodLinksHealthQuantityTests: XCTestCase {
	private var provider: DailyQuantityProvider!
	private let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "America/New_York")!
		return calendar
	}()

	override func setUp() {
		super.setUp()
		provider = DailyQuantityProvider()
		DependencyInjector.register([provider])
	}

	func testNewHealthFactorsAreMeasuredSoMissingDaysAreNeverZero() {
		for kind in [MoodAssociationFactorKind.exerciseMinutes, .restingHeartRate, .heartRateVariability] {
			XCTAssertTrue(kind.isMeasured, "\(kind)")
		}
		XCTAssertFalse(MoodAssociationFactorKind.activityMinutes.isMeasured)
		XCTAssertFalse(MoodAssociationFactorKind.medicationDoses.isMeasured)
	}

	func testMoodLinksAsksToReadEachNewHealthType() {
		let identifiers = Set(MoodAssociationService.healthReadPermissions.map(\.identifier))

		for identifier in [HKQuantityTypeIdentifier.appleExerciseTime, .restingHeartRate, .heartRateVariabilitySDNN] {
			XCTAssertTrue(identifiers.contains(identifier.rawValue), identifier.rawValue)
		}
	}

	func testEachDailyValueBecomesAMeasurementOfItsFactor() {
		let asOf = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 18))!
		let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18))!
		provider.valuesByIdentifier = [
			HKQuantityTypeIdentifier.appleExerciseTime.rawValue: [day: 34],
			HKQuantityTypeIdentifier.restingHeartRate.rawValue: [day: 58.5],
			HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue: [day: 41.2],
		]
		let loaded = expectation(description: "Health measurements loaded")
		var measurements = [MoodAssociationMeasurement]()

		MoodAssociationService.loadHealthMeasurements(lastDays: 7, asOf: asOf, calendar: calendar) {
			measurements = $0
			loaded.fulfill()
		}
		wait(for: [loaded], timeout: 5)

		XCTAssertEqual(Set(measurements.map(\.factor.id)), [
			MoodAssociationHealth.exercise.id,
			MoodAssociationHealth.restingHeartRate.id,
			MoodAssociationHealth.heartRateVariability.id,
		])
		XCTAssertEqual(measurements.first { $0.factor == MoodAssociationHealth.restingHeartRate }?.value, 58.5)
		XCTAssertTrue(measurements.allSatisfy { $0.day == day })
		XCTAssertEqual(provider.requests.map(\.identifier), [
			HKQuantityTypeIdentifier.appleExerciseTime.rawValue,
			HKQuantityTypeIdentifier.restingHeartRate.rawValue,
			HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue,
		])
		XCTAssertEqual(provider.requests.map(\.options), [.cumulativeSum, .discreteAverage, .discreteAverage])
		XCTAssertEqual(provider.requests.map(\.unit), [.minute(), HKUnit(from: "count/min"), .secondUnit(with: .milli)])
	}

	func testScreenDescribesTheNewFactorsInPlainWords() {
		func summary(_ factor: MoodAssociationFactor, _ lag: MoodAssociationLag, _ correlation: Double) -> String {
			MoodAssociationsViewController.summary(for: MoodAssociation(factor: factor, lag: lag, pairedDayCount: 30,
				effectiveDayCount: 30, correlation: correlation, confidenceInterval: -0.5 ... 0.5, pValue: 0.01,
				adjustedPValue: 0.02))
		}

		XCTAssertEqual(summary(MoodAssociationHealth.exercise, .sameDay, 0.4),
			"More exercise went with a higher mood the same day")
		XCTAssertEqual(summary(MoodAssociationHealth.restingHeartRate, .nextDay, -0.4),
			"A higher resting heart rate went with a lower mood the next day")
		XCTAssertEqual(summary(MoodAssociationHealth.heartRateVariability, .sameDay, 0.4),
			"Higher heart rate variability went with a higher mood the same day")
	}
}
