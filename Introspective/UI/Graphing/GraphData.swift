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
