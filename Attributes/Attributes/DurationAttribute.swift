//
//  DurationAttribute.swift
//  Introspective
//
//  Created by Bryan Nova on 11/28/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation

import Common

public final class DurationAttribute: AttributeBase<TimeDuration>, ComparableAttribute, GraphableAttribute, @unchecked Sendable {
	public final override var typeName: String {
		"Duration"
	}

	// MARK: - Initializers

	public override init(
		id: Int16,
		name: String = "Duration",
		pluralName: String? = "Durations",
		description: String? = nil,
		variableName: String? = nil,
		optional: Bool = false
	) {
		super.init(
			id: id,
			name: name,
			pluralName: pluralName,
			description: description,
			variableName: variableName,
			optional: optional
		)
	}

	// MARK: - Attribute Functions

	public final override func isValid(value: Any?) -> Bool {
		(value == nil && optional) || value as? TimeDuration != nil
	}

	public final override func convertToDisplayableString(from value: Any?) throws -> String {
		if optional && value == nil { return "" }
		if !optional && value == nil { throw UnsupportedValueError(attribute: self, is: nil) }
		guard let castedValue = value as? TimeDuration else {
			throw TypeMismatchError(attribute: self, wasA: type(of: value))
		}
		return castedValue.description
	}

	public final override func typedValuesAreEqual(_ first: TimeDuration, _ second: TimeDuration) -> Bool {
		first == second
	}

	// MARK: - GraphableAttribute Functions

	public final func graphableValueFor(_ value: Any) throws -> Double {
		guard let duration = value as? TimeDuration else {
			throw GenericError("Passed \(String(describing: value)) to graphableValueFor()")
		}
		return duration.inUnit(.hour)
	}
}
