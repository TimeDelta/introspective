//
//  GraphDataMatchers.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/2/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import Hamcrest

@testable import Introspective

func hasSeries(_ seriesMatcher: Matcher<GraphSeries>) -> Matcher<GraphData> {
	return Matcher("has series \(seriesMatcher.description)") { graphData -> MatchResult in
		for series in graphData {
			let matchResult = seriesMatcher.matches(series)
			if matchResult.boolValue {
				return matchResult
			}
		}
		let mismatchMessage = "GOT: [\n\t"
			+ graphData.map { series -> String in
				series.name + ": [" + series.points.map { String(describing: $0) }.joined(separator: ", ") + "]"
			}.joined(separator: "\n\t")
			+ "\n]"
		return .mismatch(mismatchMessage)
	}
}

func with(name: String) -> Matcher<GraphSeries> {
	return has(name: name)
}

func with(name nameMatcher: Matcher<String>) -> Matcher<GraphSeries> {
	return has(name: nameMatcher)
}

func has(name: String) -> Matcher<GraphSeries> {
	return has(name: equalTo(name))
}

func has(name nameMatcher: Matcher<String>) -> Matcher<GraphSeries> {
	return Matcher("with name \(nameMatcher.description)") { series -> MatchResult in
		nameMatcher.matches(series.name)
	}
}

func with<Type: BinaryFloatingPoint>(data expectedData: [[Type]]) -> Matcher<GraphSeries> {
	return has(data: expectedData)
}

/// Matches a series whose points, in order, have exactly these numeric x- and y-values.
func has<Type: BinaryFloatingPoint>(data expectedData: [[Type]]) -> Matcher<GraphSeries> {
	return Matcher("has data: \(expectedData.map { $0.map { Double($0) } })") { series -> MatchResult in
		var actualData = [[Double]]()
		for point in series.points {
			guard case let .number(x) = point.x else {
				return .mismatch("x-value \(point.x) is not a number")
			}
			actualData.append([x, point.y])
		}
		if actualData == expectedData.map({ $0.map { Double($0) } }) {
			return .match
		}
		return .mismatch("had \(actualData)")
	}
}

func withNoData() -> Matcher<GraphSeries> {
	return hasNoData()
}

func hasNoData() -> Matcher<GraphSeries> {
	return Matcher("has no data") { series -> MatchResult in
		series.points.isEmpty ? .match : .mismatch("had \(series.points.count) data points")
	}
}

/// Matches when some series holds a point for every matcher, in any order.
func hasSeriesWithDataInAnyOrder(_ expectedDataMatchers: [Matcher<GraphPoint>]) -> Matcher<GraphData> {
	return Matcher("has series with data: \(expectedDataMatchers.debugDescription)") { graphData -> MatchResult in
		if graphData.count == 0 {
			return .mismatch("No series")
		}
		for series in graphData {
			let allFound = expectedDataMatchers.allSatisfy { matcher in
				series.points.contains { matcher.matches($0).boolValue }
			}
			if allFound {
				return .match
			}
		}
		return .mismatch(nil)
	}
}

func point(x: Float, y: Float) -> Matcher<GraphPoint> {
	return point(x: equalTo(x), y: equalTo(y))
}

/// Matches a point by its place along the x-axis: the number itself, or a category's position from 0 to 1.
func point(x xMatcher: Matcher<Float>, y yMatcher: Matcher<Float>) -> Matcher<GraphPoint> {
	return Matcher("(x: \(xMatcher.description), y: \(yMatcher.description))") { point -> MatchResult in
		let x: Float
		switch point.x {
		case let .number(value): x = Float(value)
		case let .category(_, position): x = Float(position)
		case .text: return .mismatch("x-value has no position")
		}
		if !xMatcher.matches(x).boolValue {
			return .mismatch("x-value was \(x)")
		}
		if !yMatcher.matches(Float(point.y)).boolValue {
			return .mismatch("y-value was \(point.y)")
		}
		return .match
	}
}
