import XCTest
import AttributeRestrictions
import BooleanAlgebra
import Common
import Samples
@testable import Queries

final class HealthDateBoundsTests: XCTestCase {
	private let now = Date(timeIntervalSince1970: 1_800_000_000)
	private let oneDay: TimeInterval = 24 * 60 * 60
	private let startDate = CommonSampleAttributes.healthKitStartDate

	func testAndOfAfterAndBeforeBoundsBothSidesWithPadding() {
		let earliest = now.addingTimeInterval(-10 * oneDay)
		let latest = now.addingTimeInterval(-3 * oneDay)
		let expression = AndExpression(
			AfterDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: earliest),
			BeforeDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: latest)
		)
		let bounds = HealthDateBounds.of(expression, now: now)
		XCTAssertEqual(bounds, HealthDateBounds(earliest: earliest, latest: latest))
		XCTAssertEqual(bounds.widened(), HealthDateBounds(
			earliest: earliest.addingTimeInterval(-HealthDateBounds.padding),
			latest: latest.addingTimeInterval(HealthDateBounds.padding)
		))
	}

	func testAndKeepsTheBoundFromTheDateSideWhenTheOtherSideIsNotADate() {
		let earliest = now.addingTimeInterval(-10 * oneDay)
		let expression = AndExpression(
			NotExpression(AfterDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: now)),
			AfterDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: earliest)
		)
		XCTAssertEqual(HealthDateBounds.of(expression, now: now), HealthDateBounds(earliest: earliest, latest: nil))
	}

	func testOrIsUnboundedWhenEitherSideIsUnbounded() {
		let expression = OrExpression(
			AfterDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: now),
			NotExpression(BeforeDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: now))
		)
		XCTAssertEqual(HealthDateBounds.of(expression, now: now), .unbounded)
	}

	func testOrOfTwoBoundedRangesCoversBoth() {
		let first = now.addingTimeInterval(-20 * oneDay)
		let second = now.addingTimeInterval(-2 * oneDay)
		let expression = BooleanExpressionGroup(OrExpression(
			OnDateAttributeRestriction(restrictedAttribute: startDate, date: first),
			OnDateAttributeRestriction(restrictedAttribute: startDate, date: second)
		))
		XCTAssertEqual(
			HealthDateBounds.of(expression, now: now),
			HealthDateBounds(earliest: first.addingTimeInterval(-oneDay), latest: second.addingTimeInterval(oneDay))
		)
	}

	func testInThePastUsesTheQueryClock() {
		let expression = InThePastXTimeUnitsDateAttributeRestriction(restrictedAttribute: startDate, 7, .day)
		let bounds = HealthDateBounds.of(expression, now: now)
		XCTAssertEqual(bounds.earliest, Calendar.current.date(byAdding: .day, value: -7, to: now))
		XCTAssertEqual(bounds.latest, now)
	}

	func testDatesOtherThanHealthSampleDatesAreUnbounded() {
		// The Core Data timestamp attribute is not the Health sample's start date.
		let expression = AfterDateAndTimeAttributeRestriction(restrictedAttribute: CommonSampleAttributes.timestamp, date: now)
		XCTAssertEqual(HealthDateBounds.of(expression, now: now), .unbounded)
		XCTAssertEqual(HealthDateBounds.of(nil, now: now), .unbounded)
	}

	func testConditionsNoDateCanMeetGiveAnEmptyWindowRatherThanAnInvertedOne() {
		let expression = AndExpression(
			AfterDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: now),
			BeforeDateAndTimeAttributeRestriction(restrictedAttribute: startDate, date: now.addingTimeInterval(-30 * oneDay))
		)
		let widened = HealthDateBounds.of(expression, now: now).widened()
		XCTAssertEqual(widened.earliest, widened.latest)
	}
}
