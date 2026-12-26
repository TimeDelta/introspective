//
//  AttributeErrors.swift
//  Introspective
//
//  Created by Bryan Nova on 1/5/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation

/// Unchecked only because the class is open to subclasses in this file; every stored property is a constant
/// of a Sendable type. Errors keep the attributed object's name rather than the object, which may be a
/// Core Data object bound to one context's queue.
public class AttributeError: Error, @unchecked Sendable {
	final fileprivate let attribute: Attribute

	fileprivate init(_ attribute: Attribute) {
		self.attribute = attribute
	}
}

public final class TypeMismatchError: AttributeError, @unchecked Sendable {
	private final let attributedName: String?
	private final let valueTypeName: String
	public final var localizedDescription: String {
		if let attributedName = attributedName {
			return "Type mismatch for '\(attribute.name)' of '\(attributedName)': was a \(valueTypeName)"
		}
		return "Type mismatch for attribute named '\(attribute.name)': was a \(valueTypeName)"
	}

	public init(attribute: Attribute, of attributedObject: Attributed? = nil, wasA valueType: Any.Type) {
		valueTypeName = String(describing: valueType)
		attributedName = attributedObject?.attributedName
		super.init(attribute)
	}
}

public final class UnsupportedValueError: AttributeError, @unchecked Sendable {
	private final let attributedName: String?
	private final let valueDescription: String
	public final var localizedDescription: String {
		if let attributedName = attributedName {
			return "Unsupported value for '\(attribute.name)' of '\(attributedName)': \(valueDescription)"
		}
		return "Unsupported value for '\(attribute.name)': \(valueDescription)"
	}

	public init(attribute: Attribute, of attributedObject: Attributed? = nil, is value: Any?) {
		valueDescription = String(describing: value ?? "nil")
		attributedName = attributedObject?.attributedName
		super.init(attribute)
	}
}

public final class UnknownAttributeError: AttributeError, @unchecked Sendable {
	private final let attributedName: String
	public final var localizedDescription: String {
		"'\(attributedName)' does not have an attribute named '\(attribute.name)'"
	}

	public init(attribute: Attribute, for attributedObject: Attributed) {
		attributedName = attributedObject.attributedName
		super.init(attribute)
	}
}
