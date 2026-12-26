//
//  QueryError.swift
//  Introspective
//
//  Created by Bryan Nova on 7/28/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation

import Common
import Samples

public protocol QueryError: DisplayableError {
	var sampleType: Sample.Type { get }

	init(sampleType: Sample.Type)
}

/// Unchecked only because the class is open to subclasses; its stored properties are constants.
public class NoSamplesFoundQueryError: QueryError, @unchecked Sendable {
	public final let sampleType: Sample.Type
	public final let displayableTitle: String
	public var displayableDescription: String? { "" }
	public final var localizedDescription: String {
		var text = displayableTitle
		if let description = displayableDescription {
			text += ": \(description)"
		}
		return text
	}

	public required init(sampleType: Sample.Type) {
		self.sampleType = sampleType
		displayableTitle = "No \(sampleType.name.lowercased()) entries found."
	}
}

public final class NoHealthKitSamplesFoundQueryError: NoSamplesFoundQueryError, @unchecked Sendable {
	public final override var displayableDescription: String? {
		"Are you sure you authorized this app to read \(sampleType.name.lowercased()) data?"
	}

	public required init(sampleType: Sample.Type) {
		super.init(sampleType: sampleType)
	}
}
