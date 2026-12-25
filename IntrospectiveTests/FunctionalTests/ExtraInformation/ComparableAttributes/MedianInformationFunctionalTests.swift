//
//  MedianInformationFunctionalTests.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 3/14/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import XCTest
import SwiftDate
@testable import Introspective
@testable import Attributes
@testable import Common
@testable import SampleGroupInformation
@testable import Samples

class MedianInformationFunctionalTests: FunctionalTest {

	private typealias Me = MedianInformationFunctionalTests
	private static let restrictedAttribute = DoubleAttribute(id: 0, name: "abc")

	// MARK: - compute()

	func testGivenEmptySampleArray_compute_returnsNoSampleMessage() throws {
		// given
		let samples = [Sample]()
		let information = MedianInformation<Double>(Me.restrictedAttribute)

		// when
		let value = try information.compute(forSamples: samples)

		// then
		XCTAssertEqual(value, information.noSamplesMessage)
	}

	func testGivenNonEmptySampleArrayAndStartDateRestrictionThatFilterOutAllSamples_compute_returnsNoSampleMessage() throws {
		// given
		let samples = SampleCreatorTestUtil.createSamples(withValues: [1.0], for: Me.restrictedAttribute)
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		information.startDate = Date() + 1.days

		// when
		let value = try information.compute(forSamples: samples)

		// then
		XCTAssertEqual(value, information.noSamplesMessage)
	}

	func testGivenDoubleAttribute_compute_returnsCorrectValue() throws {
		// given
		let medianValue = 5.0
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [
				medianValue,
				medianValue - 1,
				medianValue + 1],
			for: Me.restrictedAttribute)
		let information = MedianInformation<Double>(Me.restrictedAttribute)

		// when
		let value = try information.compute(forSamples: samples)

		// then
		XCTAssertEqual(value, String(medianValue))
	}

	func testGivenDurationAttribute_compute_returnsCorrectValue() throws {
		// given
		let medianValue = TimeDuration([.hour: 1])
		let attribute = DurationAttribute(id: 0, name: "name")
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [
				medianValue,
				medianValue - TimeDuration([.minute: 1]),
				medianValue + TimeDuration([.minute: 1])],
			for: attribute)
		let information = MedianInformation<TimeDuration>(attribute)

		// when
		let value = try information.compute(forSamples: samples)

		// then
		XCTAssertEqual(value, medianValue.description)
	}

	func testGivenFrequencyAttribute_compute_returnsCorrectValue() throws {
		// given
		let medianValue = Frequency(1, .hour)!
		let attribute = FrequencyAttribute(id: 0, name: "name")
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [
				medianValue,
				medianValue - Frequency(1, .minute)!,
				medianValue + Frequency(1, .minute)!],
			for: attribute)
		let information = MedianInformation<Frequency>(attribute)

		// when
		let value = try information.compute(forSamples: samples)

		// then
		XCTAssertEqual(value, medianValue.description)
	}

	// MARK: - computeGraphable()

	func testGivenEmptySampleArray_computeGraphable_throwsDisplayableError() throws {
		// given
		let samples = [Sample]()
		let information = MedianInformation<Double>(Me.restrictedAttribute)

		// when
		XCTAssertThrowsError(try information.computeGraphable(forSamples: samples)) { error in
			// then
			XCTAssert(error is GenericDisplayableError)
		}
	}

	func testGivenNonEmptySampleArrayAndStartDateRestrictionThatFilterOutAllSamples_computeGraphable_throwsDisplayableError() throws {
		// given
		let samples = SampleCreatorTestUtil.createSamples(withValues: [1], for: Me.restrictedAttribute)
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		information.startDate = Date() + 1.days

		// when
		XCTAssertThrowsError(try information.computeGraphable(forSamples: samples)) { error in
			// then
			XCTAssert(error is GenericDisplayableError)
		}
	}

	func testGivenNonEmptySampleArray_computeGraphable_returnsCorrectValue() throws {
		// given
		let medianValue = 5.0
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [
				medianValue,
				medianValue - 1,
				medianValue + 1],
			for: Me.restrictedAttribute)
		let information = MedianInformation<Double>(Me.restrictedAttribute)

		// when
		let value = try information.computeGraphable(forSamples: samples)

		// then
		XCTAssertEqual(value, String(medianValue))
	}

	func testGivenDosages_computeGraphable_returnsMedianDosageAsNumberInFirstDosageUnit() throws {
		// given
		let dosageAttribute = DosageAttribute(id: 0)
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [Dosage(20, "mg"), Dosage(0.03, "g"), Dosage(10, "mg")],
			for: dosageAttribute)
		let information = MedianInformation<Dosage>(dosageAttribute)

		// when
		let value = try information.computeGraphable(forSamples: samples)

		// then
		XCTAssertEqual(value, String(20.0))
	}

	func testGivenDurations_computeGraphable_returnsMedianDurationInHours() throws {
		// given
		let durationAttribute = DurationAttribute(id: 0)
		let samples = SampleCreatorTestUtil.createSamples(
			withValues: [TimeDuration(1.hours), TimeDuration(2.hours), TimeDuration(3.hours)],
			for: durationAttribute)
		let information = MedianInformation<TimeDuration>(durationAttribute)

		// when
		let value = try information.computeGraphable(forSamples: samples)

		// then
		XCTAssertEqual(value, String(2.0))
	}

	// MARK: - equalTo()

	func testGivenTwoInformationObjectsOfDifferentTypesWithSameRestrictedAttribute_equalTo_returnsFalse() throws {
		// given
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		let otherInformation = MaximumInformation<Double>(Me.restrictedAttribute)

		// when
		let areEqual = information.equalTo(otherInformation)

		// then
		XCTAssertFalse(areEqual)
	}

	func testGivenTwoInformationObjectsOfSameTypeWithDifferentRestrictedAttributes_equalTo_returnsFalse() throws {
		// given
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		let otherAttribute = DoubleAttribute(id: 0, name: Me.restrictedAttribute.name + "some other stuff")
		let otherInformation = MedianInformation<Double>(otherAttribute)

		// when
		let areEqual = information.equalTo(otherInformation)

		// then
		XCTAssertFalse(areEqual)
	}

	func testGivenTwoMedianInformationObjectsWithDifferentGenericTypesAndSameRestrictedAttribute_equalTo_returnsFalse() throws {
		// given
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		let otherInformation = MedianInformation<Int>(Me.restrictedAttribute)

		// when
		let areEqual = information.equalTo(otherInformation)

		// then
		XCTAssertFalse(areEqual)
	}

	func testGivenTwoMedianInformationObjectsWithSameGenericTypesAndSameRestrictedAttribute_equalTo_returnsTrue() throws {
		// given
		let information = MedianInformation<Double>(Me.restrictedAttribute)
		let otherInformation = MedianInformation<Double>(Me.restrictedAttribute)

		// when
		let areEqual = information.equalTo(otherInformation)

		// then
		XCTAssert(areEqual)
	}
}
