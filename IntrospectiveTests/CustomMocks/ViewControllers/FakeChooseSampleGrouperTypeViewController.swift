//
//  FakeChooseSampleGrouperTypeViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 5/27/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import SampleGroupers

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeChooseSampleGrouperTypeViewController: UIViewController, ChooseSampleGrouperTypeViewController {
	var grouperTypes: [SampleGrouper.Type]! {
		didSet { grouperTypesSetValues.append(grouperTypes) }
	}
	private(set) var grouperTypesSetValues = [([SampleGrouper.Type])?]()

	var selectedGrouperType: SampleGrouper.Type? {
		didSet { selectedGrouperTypeSetValues.append(selectedGrouperType) }
	}
	private(set) var selectedGrouperTypeSetValues = [(SampleGrouper.Type)?]()
}
