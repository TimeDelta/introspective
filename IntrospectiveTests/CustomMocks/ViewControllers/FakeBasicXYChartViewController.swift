//
//  FakeBasicXYChartViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/23/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Queries
@testable import UIExtensions

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeBasicXYChartViewController: UIViewController, BasicXYChartViewController {
	var queries: [Query]? {
		didSet { queriesSetValues.append(queries) }
	}
	private(set) var queriesSetValues = [([Query])?]()

	var dataSeries: [GraphSeries]! {
		didSet { dataSeriesSetValues.append(dataSeries) }
	}
	private(set) var dataSeriesSetValues = [([GraphSeries])?]()

	var displayXAxisValueLabels: Bool {
		get { storedDisplayXAxisValueLabels! }
		set {
			storedDisplayXAxisValueLabels = newValue
			displayXAxisValueLabelsSetValues.append(newValue)
		}
	}
	private var storedDisplayXAxisValueLabels: (Bool)?
	private(set) var displayXAxisValueLabelsSetValues = [Bool]()

	var chartType: ChartKind! {
		didSet { chartTypeSetValues.append(chartType) }
	}
	private(set) var chartTypeSetValues = [(ChartKind)?]()

	var categories: [String]? {
		didSet { categoriesSetValues.append(categories) }
	}
	private(set) var categoriesSetValues = [([String])?]()

	struct ShowErrorCall {
		let title: String
		let error: Error?
	}
	/// Errors this chart was asked to show, kept instead of presenting an alert.
	private(set) var showErrorCalls = [ShowErrorCall]()

	override func showError(
		title: String,
		message _: String? = "Sorry for the inconvenience.",
		error: Error? = nil,
		tryAgain _: (() -> Void)? = nil,
		onDismiss _: ((UIAlertAction) -> Void)? = nil,
		onDonePresenting _: (() -> Void)? = nil
	) {
		showErrorCalls.append(ShowErrorCall(title: title, error: error))
	}
}
