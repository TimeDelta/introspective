//
//  FakeSampleUtil.swift
//  IntrospectiveTests
//

import Foundation

@testable import Attributes
@testable import Common
@testable import Samples

/// A sample helper that answers with the real `SampleUtilImpl` unless a test stubs an answer.
/// When several stubs match a call, the one added last wins.
final class FakeSampleUtil: SampleUtil {
	let realSampleUtil = SampleUtilImpl()

	private struct AggregationStub {
		let samples: [Sample]?
		let aggregationUnit: Calendar.Component
		let attribute: Attribute
		let result: [Date: [Sample]]
	}

	private var getOnlyStubs = [[Sample]]()
	private var sortByUnitStubs = [(aggregationUnit: Calendar.Component, result: [(date: Date, samples: [Sample])])]()
	private var sortByDateTypeStubs = [(dateType: DateType, order: ComparisonResult, result: [Sample])]()
	private var aggregationStubs = [AggregationStub]()

	// MARK: - Stubbing

	/// Stubs `getOnly(samples:from:to:)` for any arguments.
	func stubGetOnly(returning samples: [Sample]) {
		getOnlyStubs.append(samples)
	}

	/// Stubs `sort(samples:by:)` with a calendar unit, for any samples.
	func stubSort(by aggregationUnit: Calendar.Component, returning result: [(date: Date, samples: [Sample])]) {
		sortByUnitStubs.append((aggregationUnit: aggregationUnit, result: result))
	}

	/// Stubs `sort(samples:by:in:)` with a date type, for any samples.
	func stubSort(by dateType: DateType, in order: ComparisonResult, returning result: [Sample]) {
		sortByDateTypeStubs.append((dateType: dateType, order: order, result: result))
	}

	/// Stubs `aggregate(samples:by:for:)`. A `nil` sample list matches any samples.
	func stubAggregate(
		samples: [Sample]? = nil,
		by aggregationUnit: Calendar.Component,
		for attribute: Attribute,
		returning result: [Date: [Sample]]
	) {
		aggregationStubs.append(AggregationStub(samples: samples, aggregationUnit: aggregationUnit, attribute: attribute, result: result))
	}

	private func stubbedAggregation(_ samples: [Sample], _ aggregationUnit: Calendar.Component, _ attribute: Attribute) -> [Date: [Sample]]? {
		aggregationStubs.last { stub in
			stub.aggregationUnit == aggregationUnit
				&& stub.attribute.equalTo(attribute)
				&& (stub.samples.map { samplesAreEqual($0, samples) } ?? true)
		}?.result
	}

	private func samplesAreEqual(_ first: [Sample], _ second: [Sample]) -> Bool {
		first.count == second.count && zip(first, second).allSatisfy { $0.equalTo($1) }
	}

	private func castSamples<SampleType: Sample>(_ samples: [Sample]) -> [SampleType] {
		samples.map { $0 as! SampleType }
	}

	// MARK: - SampleUtil

	func getOnly(samples: [Sample], from startDate: Date?, to endDate: Date?) -> [Sample] {
		getOnlyStubs.last ?? realSampleUtil.getOnly(samples: samples, from: startDate, to: endDate)
	}

	func getOnly<SampleType: Sample>(samples: [SampleType], from startDate: Date?, to endDate: Date?) -> [SampleType] {
		if let stubbedSamples = getOnlyStubs.last { return castSamples(stubbedSamples) }
		return realSampleUtil.getOnly(samples: samples, from: startDate, to: endDate)
	}

	func sample(_ sample: Sample, occursOnOneOf daysOfWeek: Set<DayOfWeek>) -> Bool {
		realSampleUtil.sample(sample, occursOnOneOf: daysOfWeek)
	}

	func aggregate(samples: [Sample], by aggregationUnit: Calendar.Component, for attribute: Attribute) throws -> [Date: [Sample]] {
		if let stubbedResult = stubbedAggregation(samples, aggregationUnit, attribute) { return stubbedResult }
		return try realSampleUtil.aggregate(samples: samples, by: aggregationUnit, for: attribute)
	}

	func aggregate<SampleType: Sample>(
		samples: [SampleType],
		by aggregationUnit: Calendar.Component,
		for attribute: Attribute
	) throws -> [Date: [SampleType]] {
		if let stubbedResult = stubbedAggregation(samples.map { $0 as Sample }, aggregationUnit, attribute) {
			return stubbedResult.mapValues { castSamples($0) }
		}
		return try realSampleUtil.aggregate(samples: samples, by: aggregationUnit, for: attribute)
	}

	func sort(samples: [Sample], by aggregationUnit: Calendar.Component) throws -> [(date: Date, samples: [Sample])] {
		if let stub = sortByUnitStubs.last(where: { $0.aggregationUnit == aggregationUnit }) { return stub.result }
		return try realSampleUtil.sort(samples: samples, by: aggregationUnit)
	}

	func sort<SampleType: Sample>(
		samples: [SampleType],
		by aggregationUnit: Calendar.Component
	) throws -> [(date: Date, samples: [SampleType])] {
		if let stub = sortByUnitStubs.last(where: { $0.aggregationUnit == aggregationUnit }) {
			return stub.result.map { (date: $0.date, samples: castSamples($0.samples)) }
		}
		return try realSampleUtil.sort(samples: samples, by: aggregationUnit)
	}

	func sort(samples: [Sample], by dateType: DateType, in order: ComparisonResult) -> [Sample] {
		if let stub = sortByDateTypeStubs.last(where: { $0.dateType == dateType && $0.order == order }) { return stub.result }
		return realSampleUtil.sort(samples: samples, by: dateType, in: order)
	}

	func sort<SampleType: Sample>(samples: [SampleType], by dateType: DateType, in order: ComparisonResult) -> [SampleType] {
		if let stub = sortByDateTypeStubs.last(where: { $0.dateType == dateType && $0.order == order }) {
			return castSamples(stub.result)
		}
		return realSampleUtil.sort(samples: samples, by: dateType, in: order)
	}

	func convertOneDateSamplesToTwoDateSamples(
		_ samples: [Sample],
		samplesShouldNotBeJoined: (Sample, Sample) -> Bool,
		joinSamples: ([Sample], Date, Date) -> Sample
	) -> [Sample] {
		realSampleUtil.convertOneDateSamplesToTwoDateSamples(
			samples,
			samplesShouldNotBeJoined: samplesShouldNotBeJoined,
			joinSamples: joinSamples
		)
	}

	func convertOneDateSamplesToTwoDateSamples<SampleType: Sample>(
		_ samples: [SampleType],
		samplesShouldNotBeJoined: (SampleType, SampleType) -> Bool,
		joinSamples: ([SampleType], Date, Date) -> SampleType
	) -> [SampleType] {
		realSampleUtil.convertOneDateSamplesToTwoDateSamples(
			samples,
			samplesShouldNotBeJoined: samplesShouldNotBeJoined,
			joinSamples: joinSamples
		)
	}

	func closestInTimeTo<SampleType1: Sample, SampleType2: Sample>(sample: SampleType1, in samples: [SampleType2]) -> SampleType2 {
		realSampleUtil.closestInTimeTo(sample: sample, in: samples)
	}

	func closestInTimeTo(sample: Sample, in samples: [Sample]) -> Sample {
		realSampleUtil.closestInTimeTo(sample: sample, in: samples)
	}

	func distance(between sample1: Sample, and sample2: Sample, in unit: Calendar.Component) -> Int {
		realSampleUtil.distance(between: sample1, and: sample2, in: unit)
	}
}
