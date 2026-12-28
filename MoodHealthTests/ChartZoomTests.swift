//
//  ChartZoomTests.swift
//  MoodHealthTests
//
//  Covers how much of a chart's x-axis stays in view as a person zooms.
//

import XCTest

final class ChartZoomTests: XCTestCase {
	func testAPinchShowsTheStartingViewDividedByItsMagnification() {
		var zoom = ChartZoom()

		zoom.pinchChanged(magnification: 2)
		XCTAssertEqual(zoom.visibleFraction, 0.5)
		// Later updates of the same pinch are measured from where it started.
		zoom.pinchChanged(magnification: 4)
		XCTAssertEqual(zoom.visibleFraction, 0.25)
		zoom.pinchEnded()

		zoom.pinchChanged(magnification: 0.5)
		XCTAssertEqual(zoom.visibleFraction, 0.5)
		XCTAssertTrue(zoom.isZoomedIn)
	}

	func testZoomStaysBetweenATenthAndTheWholeAxis() {
		var zoom = ChartZoom()

		zoom.pinchChanged(magnification: 50)
		XCTAssertEqual(zoom.visibleFraction, ChartZoom.minimumVisibleFraction)
		zoom.pinchChanged(magnification: 0.01)
		XCTAssertEqual(zoom.visibleFraction, 1)
		XCTAssertFalse(zoom.isZoomedIn)
	}

	func testAPinchWithAnUnusableMagnificationChangesNothing() {
		var zoom = ChartZoom()

		zoom.pinchChanged(magnification: 0)
		zoom.pinchChanged(magnification: -2)
		zoom.pinchChanged(magnification: .nan)

		XCTAssertEqual(zoom, ChartZoom())
	}

	func testVoiceOverStepsHalveAndDoubleTheView() {
		var zoom = ChartZoom()

		zoom.zoomIn()
		zoom.zoomIn()
		XCTAssertEqual(zoom.visibleFraction, 0.25)
		zoom.zoomOut()
		XCTAssertEqual(zoom.visibleFraction, 0.5)
		zoom.zoomOut()
		zoom.zoomOut()
		XCTAssertEqual(zoom.visibleFraction, 1)
	}

	func testResetShowsTheWholeAxisAndEndsThePinch() {
		var zoom = ChartZoom()
		zoom.pinchChanged(magnification: 4)

		zoom.reset()
		zoom.pinchChanged(magnification: 2)

		XCTAssertEqual(zoom.visibleFraction, 0.5)
	}

	func testVisibleLengthIsThatFractionOfTheSpan() {
		var zoom = ChartZoom()
		zoom.pinchChanged(magnification: 4)

		XCTAssertEqual(zoom.visibleLength(ofSpan: 200), 50)
	}

	func testVisibleCategoriesRoundUpAndKeepAtLeastTwo() {
		var zoom = ChartZoom()
		XCTAssertEqual(zoom.visibleCategoryCount(of: 7), 7)

		zoom.pinchChanged(magnification: 3)
		XCTAssertEqual(zoom.visibleCategoryCount(of: 7), 3)

		zoom.pinchChanged(magnification: 10)
		XCTAssertEqual(zoom.visibleCategoryCount(of: 7), 2)
		XCTAssertEqual(zoom.visibleCategoryCount(of: 1), 1)
		XCTAssertEqual(zoom.visibleCategoryCount(of: 0), 0)
	}
}
