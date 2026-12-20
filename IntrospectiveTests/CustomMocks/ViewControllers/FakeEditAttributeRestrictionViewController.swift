//
//  FakeEditAttributeRestrictionViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/26/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Samples
@testable import AttributeRestrictions

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeEditAttributeRestrictionViewController: UIViewController, EditAttributeRestrictionViewController {
	var sampleType: Sample.Type! {
		didSet { sampleTypeSetValues.append(sampleType) }
	}
	private(set) var sampleTypeSetValues = [(Sample.Type)?]()

	var attributeRestriction: AttributeRestriction? {
		didSet { attributeRestrictionSetValues.append(attributeRestriction) }
	}
	private(set) var attributeRestrictionSetValues = [(AttributeRestriction)?]()
}
