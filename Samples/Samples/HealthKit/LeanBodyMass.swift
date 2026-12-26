//
//  LeanBodyMass.swift
//  Introspective
//
//  Created by Bryan Nova on 9/4/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation
import HealthKit

import Attributes
import Common
import DependencyInjection

public final class LeanBodyMass: HealthKitQuantitySample {
	private typealias Me = LeanBodyMass

	// MARK: - HealthKit Stuff

	public static let quantityType: HKQuantityType = HKQuantityType.quantityType(forIdentifier: .leanBodyMass)!
	public static let sampleType: HKSampleType = quantityType
	public static let readPermissions: Set<HKObjectType>  = Set([sampleType])
	public static let writePermissions: Set<HKSampleType>  = Set([sampleType])
	/// The app never changes this; tests change it to check that samples keep the unit they were built with.
	nonisolated(unsafe) public static var unit: HKUnit = HKUnit(from: .pound)
	public final var unitString: String {
		valueUnit.unitString
	}

	public static func initUnits() {
		unit = injected(HealthKitUtil.self).preferredUnitFor(.leanBodyMass) ?? HKUnit(from: .pound)
	}

	// MARK: - Display Information

	public static let name: String = "Lean Body Mass"
	public static let description: String = "Lean body mass is the weight of your body minus your body fat"

	// MARK: - Attributes

	public static let leanBodyMass = DoubleAttribute(
		id: 0,
		name: "Lean body mass",
		pluralName: "Lean body masses",
		variableName: HKPredicateKeyPathQuantity
	)
	public static let attributes: [Attribute] = [CommonSampleAttributes.healthKitTimestamp, leanBodyMass]
	public static let defaultDependentAttribute: Attribute = leanBodyMass
	public static let defaultIndependentAttribute: Attribute = CommonSampleAttributes.healthKitTimestamp
	public final var attributes: [Attribute] { Me.attributes }
	public static let dateAttributes: [DateType: DateAttribute] = [
		.start: CommonSampleAttributes.healthKitTimestamp,
	]

	// MARK: - Instance Variables

	public private(set) var sourceIdentifier: UUID? = nil
	public private(set) var originalHealthSample: HKSample? = nil
	private var valueUnit: HKUnit = Me.unit

	public final var attributedName: String = Me.name
	public final var description: String = Me.description
	public final var timestamp: Date
	public final var leanBodyMass: Double

	// MARK: - Initializers

	public init(_ value: Double = Double(), _ timestamp: Date = Date()) {
		leanBodyMass = value
		self.timestamp = timestamp
	}

	public required convenience init(_ sample: HKQuantitySample) {
		self.init(sample, unit: Me.unit)
	}

	/// Use a captured read unit instead of mutable global unit preferences.
	public required init(_ sample: HKQuantitySample, unit: HKUnit) {
		sourceIdentifier = sample.uuid
		originalHealthSample = sample
		valueUnit = unit
		leanBodyMass = sample.quantity.doubleValue(for: unit)
		timestamp = sample.startDate
		injected(HealthKitUtil.self).setTimeZoneIfApplicable(for: &timestamp, from: sample)
	}

	// MARK: - HealthKitSample Functions

	public func hkSample() -> HKSample {
		let quantity = HKQuantity(unit: valueUnit, doubleValue: quantityValue())
		return HKQuantitySample(
			type: Me.quantityType,
			quantity: quantity,
			start: timestamp,
			end: timestamp,
			metadata: [HKMetadataKeyTimeZone: TimeZone.autoupdatingCurrent.identifier]
		)
	}

	// MARK: - HealthKitQuantitySample Functions

	public func quantityValue() -> Double {
		leanBodyMass
	}

	// MARK: - Sample Functions

	public final func dates() -> [DateType: Date] {
		[.start: timestamp]
	}

	// MARK: - Attributed Functions

	public final func value(of attribute: Attribute) throws -> Any? {
		if attribute.equalTo(Me.leanBodyMass) {
			return leanBodyMass
		}
		if attribute.equalTo(CommonSampleAttributes.healthKitTimestamp) {
			return timestamp
		}
		throw UnknownAttributeError(attribute: attribute, for: self)
	}

	public final func set(attribute: Attribute, to value: Any?) throws {
		if attribute.equalTo(Me.leanBodyMass) {
			guard let castedValue = value as? Double else {
				throw TypeMismatchError(attribute: attribute, of: self, wasA: type(of: value))
			}
			leanBodyMass = castedValue
			return
		}
		if attribute.equalTo(CommonSampleAttributes.healthKitTimestamp) {
			guard let castedValue = value as? Date else {
				throw TypeMismatchError(attribute: attribute, of: self, wasA: type(of: value))
			}
			timestamp = castedValue
			return
		}
		throw UnknownAttributeError(attribute: attribute, for: self)
	}
}

// MARK: - Equatable

extension LeanBodyMass: Equatable {
	public static func == (lhs: LeanBodyMass, rhs: LeanBodyMass) -> Bool {
		lhs.equalTo(rhs)
	}

	public final func equalTo(_ otherAttributed: Attributed) -> Bool {
		if !(otherAttributed is LeanBodyMass) { return false }
		let other = otherAttributed as! LeanBodyMass
		return equalTo(other)
	}

	public final func equalTo(_ otherSample: Sample) -> Bool {
		if !(otherSample is LeanBodyMass) { return false }
		let other = otherSample as! LeanBodyMass
		return equalTo(other)
	}

	public final func equalTo(_ other: LeanBodyMass) -> Bool {
		timestamp == other.timestamp && leanBodyMass == other.leanBodyMass
	}
}

// MARK: - Debug

extension LeanBodyMass: CustomDebugStringConvertible {
	public final var debugDescription: String {
		"LeanBodyMass of \(leanBodyMass) at " + timestamp.debugDescription
	}
}
