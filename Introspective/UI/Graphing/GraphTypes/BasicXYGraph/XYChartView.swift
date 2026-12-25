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
struct XYChartView: View {
	let series: [GraphSeries]
	let kind: ChartKind
	let showsXAxisLabels: Bool
	/// The order of category labels, when known. Otherwise categories are ordered by position, then appearance.
	let categoryOrder: [String]?

	/// Value labels are drawn over the points only while they stay readable.
	private static let maximumLabeledPoints = 30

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

	var body: some View {
		Group {
			if series.allSatisfy({ $0.points.isEmpty }) {
				Text("No data to graph")
					.font(.body)
					.foregroundStyle(.secondary)
			} else if usesNumericXAxis {
				numericChart
			} else {
				categoryChart
			}
		}
		.padding()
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
		}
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
		}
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

	@ViewBuilder
	private func valueLabel(_ value: Double) -> some View {
		if labelsPoints {
			Text(value.formatted(.number.precision(.fractionLength(0 ... 2))))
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
