//
//  BasicXYChartViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 7/24/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Charts
import SwiftDate
import SwiftUI
import UIKit

import Common
import DependencyInjection
import Queries
import UIExtensions

public protocol BasicXYChartViewController: UIViewController {
	var queries: [Query]? { get set }
	var dataSeries: [GraphSeries]! { get set }
	var displayXAxisValueLabels: Bool { get set }
	var chartType: ChartKind! { get set }
	var categories: [String]? { get set }
}

public final class BasicXYChartViewControllerImpl: UIViewController, @preconcurrency BasicXYChartViewController {
	// MARK: - IBOutlets

	@IBOutlet final var pleaseBePatientLabel: UILabel!
	@IBOutlet final var activityIndicator: UIActivityIndicatorView!
	@IBOutlet final var chartViewOutline: UIView!

	// MARK: - Instance Variables

	public final var queries: [Query]?
	public final var dataSeries: [GraphSeries]! {
		didSet {
			dataSeries = dataSeries ?? [GraphSeries]()
			updateChartData()
		}
	}

	/// Shows the x-axis labels. Charts no longer have tooltips, so the axis is how values are read.
	public final var displayXAxisValueLabels: Bool = true
	public final var chartType: ChartKind!
	public final var categories: [String]?
	private final var finishedSetup = false
	/// The hosted Swift Charts view, inserted below the loading label and spinner.
	private(set) final var chartView: UIView!
	private final var chartHost: UIHostingController<XYChartView>!

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		finishedSetup = false
		super.viewDidLoad()

		chartHost = UIHostingController(rootView: XYChartView(
			series: [],
			kind: chartType ?? .line,
			showsXAxisLabels: displayXAxisValueLabels,
			categoryOrder: categories
		))
		chartHost.view.backgroundColor = .secondarySystemBackground
		chartHost.view.accessibilityIdentifier = "xy chart"
		addChild(chartHost)
		chartView = chartHost.view
		view.insertSubview(chartView, at: 0)
		chartHost.didMove(toParent: self)
		updateChartFrame()

		injected(UiUtil.self).setBackButton(for: self, title: "Graph Setup", action: #selector(back))

		// Preserve the readiness gate, including reentrant updates during view setup.
		finishedSetup = true
		// Data may arrive before UIKit loads the view. Render the latest value now.
		if dataSeries != nil { updateChartData() }
	}

	public final override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		updateChartFrame()
	}

	public final override func showError(
		title: String,
		message: String? = "Sorry for the inconvenience.",
		error: Error? = nil,
		tryAgain: (() -> Void)? = nil,
		onDismiss originalOnDismiss: ((UIAlertAction) -> Void)? = nil,
		onDonePresenting: (() -> Void)? = nil
	) {
		doneWaiting()
		let onDismiss: ((UIAlertAction) -> Void) = { [weak self] action in
			if let originalOnDismiss = originalOnDismiss {
				originalOnDismiss(action)
			}
			self?.navigationController?.popViewController(animated: false)
		}
		super.showError(
			title: title,
			message: message,
			error: error,
			tryAgain: tryAgain,
			onDismiss: onDismiss,
			onDonePresenting: onDonePresenting
		)
	}

	// MARK: - Button Actions

	@objc private final func back() {
		if let queries = queries {
			for query in queries {
				query.stop()
			}
		}
		navigationController?.popViewController(animated: false)
	}

	// MARK: - Helper Functions

	private final func updateChartFrame() {
		guard let chartView = chartView, let outline = chartViewOutline else { return }
		chartView.frame = outline.frame
	}

	private final func updateChartData() {
		guard finishedSetup, isViewLoaded, chartView != nil else { return }
		doneWaiting()
		chartHost.rootView = XYChartView(
			series: dataSeries,
			kind: chartType ?? .line,
			showsXAxisLabels: displayXAxisValueLabels,
			categoryOrder: categories
		)
	}

	private final func doneWaiting() {
		activityIndicator.isHidden = true
		activityIndicator.isUserInteractionEnabled = false
		pleaseBePatientLabel.isHidden = true
		pleaseBePatientLabel.isUserInteractionEnabled = false
	}
}
