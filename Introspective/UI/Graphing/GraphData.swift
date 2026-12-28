//
//  GraphData.swift
//  Introspective
//

import Foundation

/// How a chart draws its series.
public enum ChartKind: Equatable, Sendable {
	case line
	case bar
	case scatter
}

/// Where a point sits along the x-axis.
public enum GraphXValue: Equatable, Sendable {
	/// A numeric value on a numeric axis.
	case number(Double)
	/// A grouped value drawn as a category, with its place among all the chart's categories (0 to 1).
	case category(name: String, position: Double)
	/// A non-numeric value from an ungrouped attribute, drawn as a category in the order the points come.
	case text(String)

	var categoryName: String {
		switch self {
		case let .number(value): return value.formatted()
		case let .category(name, _): return name
		case let .text(text): return text
		}
	}
}

public struct GraphPoint: Equatable, Sendable {
	public let x: GraphXValue
	public let y: Double

	public init(x: GraphXValue, y: Double) {
		self.x = x
		self.y = y
	}
}

public struct GraphSeries: Equatable, Sendable {
	public var name: String
	public var points: [GraphPoint]
	/// The series color as `#RRGGBB`, or nil to use the chart's default.
	public var colorHex: String?

	public init(name: String, points: [GraphPoint], colorHex: String? = nil) {
		self.name = name
		self.points = points
		self.colorHex = colorHex
	}
}

public typealias GraphData = [GraphSeries]

/// Reads a chartable number from a value of any numeric type, or nil for anything else.
func graphNumber(_ value: Any) -> Double? {
	switch value {
	case let value as Double: return value.isFinite ? value : nil
	case let value as Float: return value.isFinite ? Double(value) : nil
	case let value as Int: return Double(value)
	case let value as NSNumber: return value.doubleValue.isFinite ? value.doubleValue : nil
	default: return nil
	}
}

/// Builds points from `[x, y]` pairs, skipping any pair whose y-value is not a number.
func graphPoints(fromPairs pairs: [[Any]]) -> [GraphPoint] {
	pairs.compactMap { pair in
		guard pair.count == 2, let y = graphNumber(pair[1]) else { return nil }
		if let x = graphNumber(pair[0]) { return GraphPoint(x: .number(x), y: y) }
		return GraphPoint(x: .text(String(describing: pair[0])), y: y)
	}
}

/// One series' value at the place a person touched on a chart.
public struct GraphReadout: Equatable, Sendable {
	public let seriesName: String
	public let point: GraphPoint
}

extension Array where Element == GraphSeries {
	/// Each series' point nearest to `selectedX` on a numeric axis, in series order. A tie goes to the earlier point,
	/// and a series with no numeric points is left out.
	func readout(nearestNumber selectedX: Double) -> [GraphReadout] {
		compactMap { series in
			var nearest: (point: GraphPoint, gap: Double)?
			for point in series.points {
				guard case let .number(x) = point.x, x.isFinite else { continue }
				let gap = abs(x - selectedX)
				if nearest == nil || gap < nearest!.gap { nearest = (point, gap) }
			}
			return nearest.map { GraphReadout(seriesName: series.name, point: $0.point) }
		}
	}

	/// Each series' first point in the category named `categoryName`, in series order. A series with no point in
	/// that category is left out.
	func readout(atCategory categoryName: String) -> [GraphReadout] {
		compactMap { series in
			series.points.first { $0.x.categoryName == categoryName }
				.map { GraphReadout(seriesName: series.name, point: $0) }
		}
	}
}

extension Array where Element == GraphReadout {
	/// Where to draw the selection line on a numeric axis: the readout x-value nearest to `selectedX`.
	func nearestNumber(to selectedX: Double) -> Double? {
		compactMap { readout -> Double? in
			if case let .number(x) = readout.point.x { return x }
			return nil
		}.min { abs($0 - selectedX) < abs($1 - selectedX) }
	}
}

/// How much of a chart's x-axis is in view, as a fraction of the whole axis, where 1 shows all of it.
struct ChartZoom: Equatable {
	/// The narrowest view shows a tenth of the axis.
	static let minimumVisibleFraction = 0.1
	/// Each VoiceOver zoom step halves or doubles the part in view.
	static let accessibilityStep = 2.0

	private(set) var visibleFraction = 1.0
	private var fractionAtPinchStart: Double?

	var isZoomedIn: Bool { visibleFraction < 1 }

	/// Follows a pinch: a magnification of 2 shows half of what was in view when the pinch started.
	mutating func pinchChanged(magnification: Double) {
		guard magnification.isFinite, magnification > 0 else { return }
		let startingFraction = fractionAtPinchStart ?? visibleFraction
		fractionAtPinchStart = startingFraction
		visibleFraction = Self.clamped(startingFraction / magnification)
	}

	mutating func pinchEnded() {
		fractionAtPinchStart = nil
	}

	mutating func zoomIn() {
		visibleFraction = Self.clamped(visibleFraction / Self.accessibilityStep)
	}

	mutating func zoomOut() {
		visibleFraction = Self.clamped(visibleFraction * Self.accessibilityStep)
	}

	mutating func reset() {
		visibleFraction = 1
		fractionAtPinchStart = nil
	}

	/// The length of numeric axis in view, for an axis whose values span `span`.
	func visibleLength(ofSpan span: Double) -> Double {
		span * visibleFraction
	}

	/// How many of `categoryCount` categories are in view: at least two, or all of them when there are fewer.
	func visibleCategoryCount(of categoryCount: Int) -> Int {
		guard categoryCount > 0 else { return 0 }
		let inView = Int((Double(categoryCount) * visibleFraction).rounded(.up))
		return min(categoryCount, max(min(2, categoryCount), inView))
	}

	private static func clamped(_ fraction: Double) -> Double {
		min(1, max(minimumVisibleFraction, fraction))
	}
}
