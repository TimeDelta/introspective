//
//  GraphReadoutTests.swift
//  MoodHealthTests
//
//  Covers the values a chart shows when a person touches it.
//

import XCTest

final class GraphReadoutTests: XCTestCase {
	private let heartRate = GraphSeries(name: "Heart rate", points: [
		GraphPoint(x: .number(1), y: 60),
		GraphPoint(x: .number(4), y: 72),
		GraphPoint(x: .number(9), y: 65),
	])
	private let steps = GraphSeries(name: "Steps", points: [
		GraphPoint(x: .number(2), y: 1200),
		GraphPoint(x: .number(8), y: 4300),
	])

	func testNumericReadoutTakesEachSeriesNearestPoint() {
		let readouts = [heartRate, steps].readout(nearestNumber: 7.4)

		XCTAssertEqual(readouts, [
			GraphReadout(seriesName: "Heart rate", point: GraphPoint(x: .number(9), y: 65)),
			GraphReadout(seriesName: "Steps", point: GraphPoint(x: .number(8), y: 4300)),
		])
	}

	func testNumericReadoutGivesATieToTheEarlierPoint() {
		let readouts = [heartRate].readout(nearestNumber: 2.5)

		XCTAssertEqual(readouts.map(\.point), [GraphPoint(x: .number(1), y: 60)])
	}

	func testNumericReadoutLeavesOutSeriesWithoutNumericPoints() {
		let moods = GraphSeries(name: "Mood", points: [GraphPoint(x: .text("Monday"), y: 3)])
		let empty = GraphSeries(name: "Empty", points: [])

		let readouts = [moods, heartRate, empty].readout(nearestNumber: 4)

		XCTAssertEqual(readouts.map(\.seriesName), ["Heart rate"])
	}

	func testSelectionLineSnapsToTheNearestReadoutValue() {
		let readouts = [heartRate, steps].readout(nearestNumber: 7.4)

		XCTAssertEqual(readouts.nearestNumber(to: 7.4), 8)
		XCTAssertNil([GraphReadout]().nearestNumber(to: 7.4))
	}

	func testCategoryReadoutTakesEachSeriesFirstPointInThatCategory() {
		let morning = GraphSeries(name: "Morning", points: [
			GraphPoint(x: .category(name: "Mon", position: 0), y: 3),
			GraphPoint(x: .category(name: "Tue", position: 0.5), y: 4),
			GraphPoint(x: .category(name: "Tue", position: 0.5), y: 9),
		])
		let evening = GraphSeries(name: "Evening", points: [
			GraphPoint(x: .category(name: "Mon", position: 0), y: 2),
		])

		XCTAssertEqual([morning, evening].readout(atCategory: "Tue"), [
			GraphReadout(seriesName: "Morning", point: GraphPoint(x: .category(name: "Tue", position: 0.5), y: 4)),
		])
		XCTAssertEqual([morning, evening].readout(atCategory: "Mon").map(\.seriesName), ["Morning", "Evening"])
		XCTAssertTrue([morning, evening].readout(atCategory: "Wed").isEmpty)
	}

	func testCategoryReadoutMatchesNumbersByTheirAxisLabel() {
		let mixed = GraphSeries(name: "Mixed", points: [GraphPoint(x: .number(5), y: 1), GraphPoint(x: .text("Late"), y: 2)])

		XCTAssertEqual([mixed].readout(atCategory: GraphXValue.number(5).categoryName).map(\.point.y), [1])
	}
}
