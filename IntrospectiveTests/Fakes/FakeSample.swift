//
//  FakeSample.swift
//  IntrospectiveTests
//

import Foundation

@testable import Attributes
@testable import Samples

/// A hand-written stand-in for a sample whose attribute values a test sets directly.
/// Reading an attribute that the test did not set throws `UnknownAttributeError`.
final class FakeSample: Sample {
	private static let placeholderAttribute = TextAttribute(id: 0, name: "Fake attribute")

	static let name = "Fake sample"
	static let attributes: [Attribute] = []
	static let defaultDependentAttribute: Attribute = placeholderAttribute
	static let defaultIndependentAttribute: Attribute = placeholderAttribute
	static let dateAttributes: [DateType: DateAttribute] = [:]

	var description = "Fake sample"
	var attributedName: String { Self.name }
	var attributes: [Attribute] { stubbedValues.map { $0.attribute } }

	private var stubbedValues = [(attribute: Attribute, value: Any?)]()

	func stubValue(_ value: Any?, for attribute: Attribute) {
		stubbedValues.removeAll { $0.attribute.equalTo(attribute) }
		stubbedValues.append((attribute: attribute, value: value))
	}

	func value(of attribute: Attribute) throws -> Any? {
		guard let stubbedValue = stubbedValues.first(where: { $0.attribute.equalTo(attribute) }) else {
			throw UnknownAttributeError(attribute: attribute, for: self)
		}
		return stubbedValue.value
	}

	func set(attribute: Attribute, to value: Any?) throws {
		stubValue(value, for: attribute)
	}

	func dates() -> [DateType: Date] {
		[:]
	}

	func equalTo(_ otherAttributed: Attributed) -> Bool {
		guard let otherSample = otherAttributed as? FakeSample else { return false }
		return otherSample === self
	}
}
