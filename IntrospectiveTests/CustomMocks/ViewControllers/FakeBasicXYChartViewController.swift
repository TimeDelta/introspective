//
//  FakeBasicXYChartViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/23/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
import AAInfographics
@testable import Introspective
@testable import Queries

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeBasicXYChartViewController: UIViewController, BasicXYChartViewController {
	var queries: [Query]? {
		didSet { queriesSetValues.append(queries) }
	}
	private(set) var queriesSetValues = [([Query])?]()

	var dataSeries: [AASeriesElement]! {
		didSet { dataSeriesSetValues.append(dataSeries) }
	}
	private(set) var dataSeriesSetValues = [([AASeriesElement])?]()

	var displayXAxisValueLabels: Bool {
		get { storedDisplayXAxisValueLabels! }
		set {
			storedDisplayXAxisValueLabels = newValue
			displayXAxisValueLabelsSetValues.append(newValue)
		}
	}
	private var storedDisplayXAxisValueLabels: (Bool)?
	private(set) var displayXAxisValueLabelsSetValues = [Bool]()

	var chartType: AAChartType! {
		didSet { chartTypeSetValues.append(chartType) }
	}
	private(set) var chartTypeSetValues = [(AAChartType)?]()

	var categories: [String]? {
		didSet { categoriesSetValues.append(categories) }
	}
	private(set) var categoriesSetValues = [([String])?]()
}
