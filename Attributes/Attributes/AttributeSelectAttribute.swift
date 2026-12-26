//
//  AttributeSelectAttribute.swift
//  Introspective
//
//  Created by Bryan Nova on 7/31/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation

public final class AttributeSelectAttribute: TypedSelectOneAttribute<Attribute>, @unchecked Sendable {
	public init(
		id: Int16,
		name: String = "Attribute",
		pluralName: String? = "Attributes",
		description: String? = nil,
		variableName: String? = nil,
		optional: Bool = false,
		attributes: [Attribute]
	) {
		super.init(
			id: id,
			name: name,
			typeName: "Attribute",
			pluralName: pluralName,
			description: description,
			variableName: variableName,
			optional: optional,
			possibleValues: attributes,
			possibleValueToString: { $0.name },
			areEqual: { $0.equalTo($1) }
		)
	}
}
