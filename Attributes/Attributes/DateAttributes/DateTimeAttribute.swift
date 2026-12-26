//
//  DateTimeAttribute.swift
//  Introspective
//
//  Created by Bryan Nova on 7/27/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation

import Common

public final class DateTimeAttribute: DateAttributeBase, @unchecked Sendable {
	public final override var typeName: String {
		"Date & Time"
	}

	public init(
		id: Int16,
		name: String = "Date and time",
		pluralName: String? = "Dates and times",
		description: String? = nil,
		variableName: String? = nil,
		optional: Bool = false,
		format: String = defaultDateFormat,
		earliestDate: Date? = nil,
		latestDate: Date? = nil
	) {
		super.init(
			id: id,
			name: name,
			pluralName: pluralName,
			description: description,
			variableName: variableName,
			optional: optional,
			includeTime: true,
			format: format,
			earliestDate: earliestDate,
			latestDate: latestDate
		)
	}

	public final override func typedValuesAreEqual(_ first: Date, _ second: Date) -> Bool {
		first == second
	}
}
