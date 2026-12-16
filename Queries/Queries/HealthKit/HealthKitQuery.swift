//
//  HealthKitQuery.swift
//  Introspective
//
//  Created by Bryan Nova on 8/29/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation
import HealthKit

import AttributeRestrictions
import Attributes
import BooleanAlgebra
import Common
import DependencyInjection
import Samples

public class HealthKitQuery<SampleType: HealthKitSample>: SampleQueryImpl<SampleType> {
	private final var stopFunction: (() -> Void)?
	private final var finishedQuery: Bool = false
	private let cancellationLock = NSLock()
	private var cancellationRequested = false
	private var generation = UUID()
	private var authorizationReceived = false
	private var receivedResult = false

	deinit { stopFunction?() }

	func initFromHKSample(_: HKSample) throws -> SampleType {
		fatalError("Must override")
	}

	final override func run() {
		guard readContext?.isCancelled != true else { return }
		cancellationLock.lock()
		let previousStop = stopFunction
		let token = UUID()
		generation = token
		cancellationRequested = false
		finishedQuery = false
		authorizationReceived = false
		receivedResult = false
		stopFunction = nil
		cancellationLock.unlock()
		previousStop?()
		if let catalogType = SampleType.self as? HealthCatalogSample.Type,
			!catalogType.catalogEntry.isAvailableOnCurrentOS {
			finish(nil, HealthCatalogError.unavailable(catalogType.catalogEntry.name), token: token)
			return
		}
		if let context = readContext, !context.beginHealthRead(for: SampleType.self, completion: { [weak self] result in
			self?.processReadResult(result, token: token)
		}) { return }
		injected(HealthKitUtil.self).requestReadAuthorization(for: SampleType.readPermissions) { [weak self] error in
			guard let self = self else { return }
			self.performRead { [weak self] in self?.beginQuery(afterAuthorization: error, token: token) }
		}
	}

	private func isCurrent(_ token: UUID) -> Bool {
		cancellationLock.lock(); defer { cancellationLock.unlock() }
		return generation == token && !cancellationRequested && !finishedQuery
	}

	private func claimResult(_ token: UUID) -> Bool {
		cancellationLock.lock(); defer { cancellationLock.unlock() }
		guard generation == token, !cancellationRequested, !finishedQuery, !receivedResult else { return false }
		receivedResult = true
		return true
	}

	private func claimAuthorization(_ token: UUID) -> Bool {
		cancellationLock.lock(); defer { cancellationLock.unlock() }
		guard generation == token, !cancellationRequested, !finishedQuery, !authorizationReceived else { return false }
		authorizationReceived = true
		return true
	}

	private func performRead(_ action: @escaping () -> Void) {
		if let readContext = readContext { readContext.perform(action) }
		else { action() }
	}

	private func beginQuery(afterAuthorization error: Error?, token: UUID) {
		guard claimAuthorization(token), readContext?.isCancelled != true else { return }
		if let error = error {
			if claimResult(token) { completeRead(.failure(error), token: token) }
			return
		}
		SampleType.initUnits()
		if let error = QueryReadScope.readFailure {
			if claimResult(token) { completeRead(.failure(error), token: token) }
			return
		}
		guard isCurrent(token), readContext?.isCancelled != true else { return }
		let capturedQuantityUnit: HKUnit?
		if let quantity = SampleType.self as? HealthKitQuantitySample.Type {
			let unit = quantity.unit
			capturedQuantityUnit = unit
			if readContext?.cachesHealthResults == true {
				readContext?.recordCapturedHealthUnit(unit.unitString, for: SampleType.self)
			}
		} else { capturedQuantityUnit = nil }
		let capturedPressureUnits: (systolic: HKUnit, diastolic: HKUnit)?
		if ObjectIdentifier(SampleType.self) == ObjectIdentifier(BloodPressure.self) {
			let units = (systolic: BloodPressure.systolicUnit, diastolic: BloodPressure.diastolicUnit)
			capturedPressureUnits = units
			if readContext?.cachesHealthResults == true {
				readContext?.recordCapturedHealthUnit(units.systolic.unitString, for: SampleType.self, attributeID: BloodPressure.systolic.id)
				readContext?.recordCapturedHealthUnit(units.diastolic.unitString, for: SampleType.self, attributeID: BloodPressure.diastolic.id)
			}
		} else { capturedPressureUnits = nil }
		// A shared read context caches one complete record set for each type.
		// A leaf's date filter must not truncate data needed by another leaf.
		// Blood pressure dates come from the readings inside each correlation, not the correlation.
		let dateBounds = readContext?.cachesHealthResults == true || capturedPressureUnits != nil
			? HealthDateBounds.unbounded
			: HealthDateBounds.of(expression, now: QueryReadScope.date ?? Date()).widened()
		let stop = injected(HealthKitUtil.self).getSamples(
			for: SampleType.self,
			from: dateBounds.earliest,
			to: dateBounds.latest,
			predicate: nil
		) { [weak self] samples, error in
			guard let self = self else { return }
			self.performRead { [weak self] in
				self?.processQueryResults(originalSamples: samples, error: error, token: token,
					quantityUnit: capturedQuantityUnit, pressureUnits: capturedPressureUnits)
			}
		}
		cancellationLock.lock()
		let shouldStop = generation != token || cancellationRequested
		if !shouldStop && !finishedQuery { stopFunction = stop }
		cancellationLock.unlock()
		if shouldStop { stop() }
	}

	public final override func stop() {
		super.stop()
		cancellationLock.lock()
		cancellationRequested = true
		let stop = stopFunction
		stopFunction = nil
		cancellationLock.unlock()
		stop?()
	}

	private func finish(_ result: SampleQueryResult<SampleType>?, _ error: Error?, token: UUID) {
		cancellationLock.lock()
		guard generation == token, !cancellationRequested, !finishedQuery else { cancellationLock.unlock(); return }
		finishedQuery = true
		stopFunction = nil
		cancellationLock.unlock()
		queryDone(result, error)
	}

	override func samplePassesFilters(_ sample: Sample) throws -> Bool {
		guard !stopped, readContext?.isCancelled != true else { return false }
		guard let expression = expression else {
			return true
		}
		// predicate not relevant until there's a HealthKit-specific way of building predicates
		return try expression.evaluate([.sample: sample])
	}

	private final func processQueryResults(originalSamples: [HKSample]?, error: Error?, token: UUID,
		quantityUnit: HKUnit?, pressureUnits: (systolic: HKUnit, diastolic: HKUnit)?) {
		guard claimResult(token), !stopped, readContext?.isCancelled != true else { return }
		if let error = error {
			completeRead(.failure(error), token: token)
			return
		}
		guard let originalSamples = originalSamples else {
			completeRead(.failure(NoHealthKitSamplesFoundQueryError(sampleType: SampleType.self)), token: token)
			return
		}

		var mappedSamples: [SampleType] = []
		mappedSamples.reserveCapacity(originalSamples.count)
		for sample in originalSamples {
			guard isCurrent(token), readContext?.isCancelled != true else { return }
			guard sample.sampleType == SampleType.sampleType else {
				completeRead(.failure(GenericError("Health returned a record for a different data type.")), token: token); return
			}
			if let units = pressureUnits {
				guard let correlation = sample as? HKCorrelation,
					let systolic = correlation.objects(for: BloodPressure.systolicQuantityType).first as? HKQuantitySample,
					let diastolic = correlation.objects(for: BloodPressure.diastolicQuantityType).first as? HKQuantitySample,
					systolic.quantity.is(compatibleWith: units.systolic), diastolic.quantity.is(compatibleWith: units.diastolic) else {
					completeRead(.failure(GenericError("The captured blood pressure record is missing a compatible pressure measurement.")), token: token); return
				}
				guard let mapped = BloodPressure(correlation, systolicUnit: units.systolic, diastolicUnit: units.diastolic) as? SampleType else {
					completeRead(.failure(GenericError("The captured blood pressure record has an unexpected type.")), token: token); return
				}
				mappedSamples.append(mapped)
			} else if SampleType.self is HealthCatalogSample.Type {
				// Catalog decoders validate the exact record and canonical unit.
				// Keep their throwing contract even for quantity conformers; the
				// legacy quantity initializer below cannot report decoding errors.
				do { mappedSamples.append(try initFromHKSample(sample)) }
				catch { completeRead(.failure(error), token: token); return }
			} else if let unit = quantityUnit {
				guard let quantity = sample as? HKQuantitySample,
					let type = SampleType.self as? HealthKitQuantitySample.Type,
					quantity.quantityType == type.quantityType,
					quantity.quantity.is(compatibleWith: unit),
					let mapped = type.init(quantity, unit: unit) as? SampleType else {
					completeRead(.failure(GenericError("The captured Health quantity has an unexpected type or unit.")), token: token); return
				}
				mappedSamples.append(mapped)
			} else {
				do { mappedSamples.append(try initFromHKSample(sample)) }
				catch { completeRead(.failure(error), token: token); return }
			}
		}
		completeRead(.samples(mappedSamples), token: token)
	}

	private func completeRead(_ result: QueryReadContext.HealthReadResult, token: UUID) {
		guard isCurrent(token), readContext?.isCancelled != true, !stopped else { return }
		if readContext?.completeHealthRead(for: SampleType.self, with: result) == true { return }
		processReadResult(result, token: token)
	}

	private func processReadResult(_ result: QueryReadContext.HealthReadResult, token: UUID) {
		guard isCurrent(token), readContext?.isCancelled != true, !stopped else { return }
		switch result {
		case let .failure(error): finish(nil, error, token: token)
		case let .samples(samples):
			guard let typed = samples as? [SampleType] else {
				finish(nil, GenericError("The captured Health data has an unexpected type."), token: token); return
			}
			filterCapturedSamples(typed, token: token)
		}
	}

	private func filterCapturedSamples(_ mappedSamples: [SampleType], token: UUID) {
		do {
			let filteredSamples = try mappedSamples.filter(samplePassesFilters)

			if isCurrent(token), !stopped, readContext?.isCancelled != true {
				let result = SampleQueryResult<SampleType>(filteredSamples)
				finish(result, nil, token: token)
			}
		} catch {
			finish(nil, error, token: token)
		}
	}
}

/// The dates that every sample matching a query's expression falls between, so the Health read
/// can skip the rest. Nil on a side means no bound. The exact filter still runs on every sample.
struct HealthDateBounds: Equatable {
	var earliest: Date?
	var latest: Date?

	static let unbounded = HealthDateBounds(earliest: nil, latest: nil)
	/// Time zone conversion can move a sample's date by up to 26 hours, so widen by two days.
	static let padding: TimeInterval = 2 * 24 * 60 * 60

	/// Both sides must hold for an AND, so the tighter bound on each side wins.
	func intersection(_ other: HealthDateBounds) -> HealthDateBounds {
		HealthDateBounds(
			earliest: [earliest, other.earliest].compactMap { $0 }.max(),
			latest: [latest, other.latest].compactMap { $0 }.min()
		)
	}

	/// Either side may hold for an OR, so a side is bounded only when both are.
	func union(_ other: HealthDateBounds) -> HealthDateBounds {
		HealthDateBounds(
			earliest: earliest.flatMap { mine in other.earliest.map { min(mine, $0) } },
			latest: latest.flatMap { mine in other.latest.map { max(mine, $0) } }
		)
	}

	func widened() -> HealthDateBounds {
		var widenedBounds = HealthDateBounds(
			earliest: earliest.map { $0.addingTimeInterval(-Self.padding) },
			latest: latest.map { $0.addingTimeInterval(Self.padding) }
		)
		// Conditions that no date can meet still read an empty window rather than an inverted one.
		if let start = widenedBounds.earliest, let end = widenedBounds.latest, start > end {
			widenedBounds.latest = start
		}
		return widenedBounds
	}

	/// Anything this doesn't recognize, including NOT, leaves the dates unbounded.
	static func of(_ expression: BooleanExpression?, now: Date) -> HealthDateBounds {
		guard let expression = expression else { return .unbounded }
		switch expression {
		case let andExpression as AndExpression:
			guard let left = andExpression.expression1, let right = andExpression.expression2 else { return .unbounded }
			return of(left, now: now).intersection(of(right, now: now))
		case let orExpression as OrExpression:
			guard let left = orExpression.expression1, let right = orExpression.expression2 else { return .unbounded }
			return of(left, now: now).union(of(right, now: now))
		case let group as BooleanExpressionGroup:
			return of(group.subExpression, now: now)
		case let restriction as DateAttributeRestriction:
			return restrictionBounds(restriction, now: now)
		default:
			return .unbounded
		}
	}

	private static func restrictionBounds(_ restriction: DateAttributeRestriction, now: Date) -> HealthDateBounds {
		let attribute = restriction.restrictedAttribute
		guard attribute.equalTo(CommonSampleAttributes.healthKitStartDate)
			|| attribute.equalTo(CommonSampleAttributes.healthKitEndDate)
			|| attribute.equalTo(CommonSampleAttributes.healthKitTimestamp)
		else { return .unbounded }
		let oneDay: TimeInterval = 24 * 60 * 60
		switch restriction {
		case let after as AfterDateAndTimeAttributeRestriction:
			return HealthDateBounds(earliest: after.date, latest: nil)
		case let after as AfterDateAttributeRestriction:
			return HealthDateBounds(earliest: after.date, latest: nil)
		case let before as BeforeDateAndTimeAttributeRestriction:
			return HealthDateBounds(earliest: nil, latest: before.date)
		case let before as BeforeDateAttributeRestriction:
			return HealthDateBounds(earliest: nil, latest: before.date)
		case let onDate as OnDateAttributeRestriction:
			// The stored date can be any time on that day.
			return HealthDateBounds(earliest: onDate.date.addingTimeInterval(-oneDay), latest: onDate.date.addingTimeInterval(oneDay))
		case let inThePast as InThePastXTimeUnitsDateAttributeRestriction:
			guard let start = Calendar.current.date(
				byAdding: inThePast.timeUnit,
				value: -inThePast.numberOfTimeUnits,
				to: now
			) else { return .unbounded }
			return HealthDateBounds(earliest: start, latest: now)
		default:
			return .unbounded
		}
	}
}
