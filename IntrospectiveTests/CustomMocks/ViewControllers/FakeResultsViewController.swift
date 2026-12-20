//
//  FakeResultsViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/9/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Queries
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeResultsViewController: UITableViewController, ResultsViewController {
	var query: Query? {
		didSet { querySetValues.append(query) }
	}
	private(set) var querySetValues = [(Query)?]()

	var samples: [Sample]! {
		didSet { samplesSetValues.append(samples) }
	}
	private(set) var samplesSetValues = [([Sample])?]()

	var backButtonTitle: String? {
		didSet { backButtonTitleSetValues.append(backButtonTitle) }
	}
	private(set) var backButtonTitleSetValues = [(String)?]()
}
