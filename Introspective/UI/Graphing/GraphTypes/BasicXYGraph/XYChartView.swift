//
//  XYChartView.swift
//  Introspective
//

import Charts
import SwiftUI
import UIKit

/// Draws graph series with Swift Charts. Numeric x-values share a numeric axis; when any point's x-value is
/// a category or text, every point is drawn on a category axis in the order the categories come.
/// Swift Charts gives VoiceOver a description of each chart and an Audio Graph of its series.
/// Touching or dragging across the chart shows each series' value at that place. Pinching zooms the x-axis, and a
/// zoomed chart scrolls sideways.
struct XYChartView: View {
	let series: [GraphSeries]
	let kind: ChartKind
	let showsXAxisLabels: Bool
	/// The order of category labels, when known. Otherwise categories are ordered by position, then appearance.
	let categoryOrder: [String]?

	/// Value labels are drawn over the points only while they stay readable.
	private static let maximumLabeledPoints = 30

	@State private var selectedNumber: Double?
	@State private var selectedCategory: String?
	@State private var zoom = ChartZoom()

	private var usesNumericXAxis: Bool {
		series.allSatisfy { $0.points.allSatisfy { if case .number = $0.x { return true }; return false } }
	}

	private var orderedCategories: [String] {
		if let categoryOrder = categoryOrder { return categoryOrder }
		var positions = [String: Double]()
		var appearance = [String]()
		for point in series.flatMap(\.points) {
			let name = point.x.categoryName
			if positions[name] == nil {
				appearance.append(name)
				if case let .category(_, position) = point.x { positions[name] = position } else { positions[name] = .infinity }
			}
		}
		return appearance.enumerated()
			.sorted { (positions[$0.element]!, $0.offset) < (positions[$1.element]!, $1.offset) }
			.map(\.element)
	}

	private var labelsPoints: Bool {
		series.reduce(0) { $0 + $1.points.count } <= Self.maximumLabeledPoints
	}

	private var seriesNames: [String] { series.map(\.name) }

	private var seriesColors: [Color] {
		series.enumerated().map { index, series in
			series.colorHex.flatMap(Color.init(hex:)) ?? Color(hue: Double(index) / Double(max(self.series.count, 1)), saturation: 0.8, brightness: 0.8)
		}
	}

	/// The distance between the smallest and largest numeric x-values.
	private var numericSpan: Double {
		let values = series.flatMap(\.points).compactMap { point -> Double? in
			if case let .number(x) = point.x { return x }
			return nil
		}
		guard let smallest = values.min(), let largest = values.max() else { return 0 }
		return largest - smallest
	}

	var body: some View {
		Group {
			if series.allSatisfy({ $0.points.isEmpty }) {
				Text("No data to graph")
					.font(.body)
					.foregroundStyle(.secondary)
			} else if usesNumericXAxis {
				zoomable(numericChart, visibleLength: zoom.visibleLength(ofSpan: numericSpan), canZoom: numericSpan > 0)
			} else {
				zoomable(
					categoryChart,
					visibleLength: zoom.visibleCategoryCount(of: orderedCategories.count),
					canZoom: orderedCategories.count > 2
				)
			}
		}
		.padding()
		.onChange(of: series) { zoom.reset() }
	}

	/// Adds pinch zoom to a chart. While zoomed in, the chart scrolls sideways and a button shows the whole axis again.
	@ViewBuilder
	private func zoomable<Content: View, Length: Plottable & Numeric>(
		_ chart: Content,
		visibleLength: Length,
		canZoom: Bool
	) -> some View {
		if canZoom {
			Group {
				if zoom.isZoomedIn {
					chart
						.chartScrollableAxes(.horizontal)
						.chartXVisibleDomain(length: visibleLength)
				} else {
					chart
				}
			}
			.simultaneousGesture(
				MagnifyGesture()
					.onChanged { zoom.pinchChanged(magnification: $0.magnification) }
					.onEnded { _ in zoom.pinchEnded() }
			)
			.accessibilityZoomAction { action in
				switch action.direction {
				case .zoomIn: zoom.zoomIn()
				case .zoomOut: zoom.zoomOut()
				@unknown default: break
				}
			}
			.overlay(alignment: .topTrailing) {
				if zoom.isZoomedIn {
					Button("Show all") { zoom.reset() }
						.font(.caption)
						.buttonStyle(.bordered)
						.accessibilityIdentifier("show whole chart")
				}
			}
		} else {
			chart
		}
	}

	private var numericChart: some View {
		Chart {
			ForEach(Array(series.enumerated()), id: \.offset) { _, series in
				ForEach(Array(series.points.enumerated()), id: \.offset) { _, point in
					if case let .number(x) = point.x {
						marks(x: PlottableValue.value("X", x), y: point.y, seriesName: series.name)
					}
				}
			}
			if let selectedNumber = selectedNumber {
				let readouts = series.readout(nearestNumber: selectedNumber)
				if let lineX = readouts.nearestNumber(to: selectedNumber) {
					selectionLine(x: PlottableValue.value("X", lineX), readouts: readouts)
				}
			}
		}
		.chartXSelection(value: $selectedNumber)
		.chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
		.chartXAxis(showsXAxisLabels ? .automatic : .hidden)
		.chartLegend(series.count > 1 ? .visible : .hidden)
	}

	private var categoryChart: some View {
		Chart {
			ForEach(Array(series.enumerated()), id: \.offset) { _, series in
				ForEach(Array(series.points.enumerated()), id: \.offset) { _, point in
					marks(x: PlottableValue.value("X", point.x.categoryName), y: point.y, seriesName: series.name)
				}
			}
			if let selectedCategory = selectedCategory {
				let readouts = series.readout(atCategory: selectedCategory)
				if !readouts.isEmpty {
					selectionLine(x: PlottableValue.value("X", selectedCategory), readouts: readouts)
				}
			}
		}
		.chartXSelection(value: $selectedCategory)
		.chartXScale(domain: orderedCategories)
		.chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
		.chartXAxis(showsXAxisLabels ? .automatic : .hidden)
		.chartLegend(series.count > 1 ? .visible : .hidden)
	}

	@ChartContentBuilder
	private func marks<X: Plottable>(x: PlottableValue<X>, y: Double, seriesName: String) -> some ChartContent {
		switch kind {
		case .line:
			LineMark(x: x, y: .value("Y", y))
				.interpolationMethod(.catmullRom)
				.foregroundStyle(by: .value("Series", seriesName))
			PointMark(x: x, y: .value("Y", y))
				.foregroundStyle(by: .value("Series", seriesName))
				.annotation(position: .top) { valueLabel(y) }
		case .bar:
			BarMark(x: x, y: .value("Y", y))
				.foregroundStyle(by: .value("Series", seriesName))
				.position(by: .value("Series", seriesName))
				.annotation(position: .top) { valueLabel(y) }
		case .scatter:
			PointMark(x: x, y: .value("Y", y))
				.foregroundStyle(by: .value("Series", seriesName))
				.annotation(position: .top) { valueLabel(y) }
		}
	}

	/// A line at the touched place, with each series' value there in a box above the chart.
	private func selectionLine<X: Plottable>(x: PlottableValue<X>, readouts: [GraphReadout]) -> some ChartContent {
		RuleMark(x: x)
			.foregroundStyle(Color.secondary.opacity(0.5))
			.annotation(
				position: .top,
				spacing: 0,
				overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
			) {
				readoutBox(readouts)
			}
	}

	private func readoutBox(_ readouts: [GraphReadout]) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			if let first = readouts.first {
				Text(first.point.x.categoryName)
					.font(.caption.bold())
			}
			ForEach(Array(readouts.enumerated()), id: \.offset) { _, readout in
				HStack(spacing: 4) {
					if series.count > 1 {
						Circle()
							.fill(color(forSeriesNamed: readout.seriesName))
							.frame(width: 6, height: 6)
						Text(readout.seriesName)
							.font(.caption)
					}
					Text(Self.formatted(readout.point.y))
						.font(.caption.monospacedDigit())
				}
			}
		}
		.padding(6)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
		.accessibilityElement(children: .combine)
		.accessibilityIdentifier("chart value readout")
	}

	private func color(forSeriesNamed name: String) -> Color {
		guard let index = seriesNames.firstIndex(of: name) else { return .secondary }
		return seriesColors[index]
	}

	private static func formatted(_ value: Double) -> String {
		value.formatted(.number.precision(.fractionLength(0 ... 2)))
	}

	@ViewBuilder
	private func valueLabel(_ value: Double) -> some View {
		if labelsPoints {
			Text(Self.formatted(value))
				.font(.caption2)
				.foregroundStyle(.secondary)
		}
	}
}

extension Color {
	/// Reads `#RRGGBB` or `RRGGBB`; nil for anything else.
	init?(hex: String) {
		let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
		guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
		self.init(
			red: Double((value >> 16) & 0xFF) / 255,
			green: Double((value >> 8) & 0xFF) / 255,
			blue: Double(value & 0xFF) / 255
		)
	}
}
