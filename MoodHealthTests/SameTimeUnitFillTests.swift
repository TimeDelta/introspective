import XCTest
import Common
import DependencyInjection
import SampleGroupers
import Samples

/// Empty periods between groups must start at the same local time as real groups,
/// including across a daylight-saving change.
final class SameTimeUnitFillTests: XCTestCase {
	private var originalTimeZone: TimeZone!

	override func setUp() {
		super.setUp()
		originalTimeZone = NSTimeZone.default
		NSTimeZone.default = TimeZone(identifier: "America/New_York")!
	}

	override func tearDown() {
		NSTimeZone.default = originalTimeZone
		super.tearDown()
	}

	private func localDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "America/New_York")!
		return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
	}

	func testEmptyDaysAcrossTheSpringChangeStartAtLocalMidnight() throws {
		// Daylight saving time starts in New York on Sunday, March 8, 2026.
		let attribute = try XCTUnwrap(Weight.dateAttributes[.start])
		let grouper = SameTimeUnitSampleGrouper(attributes: [], .day, attribute)
		let samples: [Sample] = [Weight(70, localDate(2026, 3, 6, 9)), Weight(71, localDate(2026, 3, 11, 9))]

		let groups = try grouper.group(samples: samples)

		let calendarUtil = injected(CalendarUtil.self)
		let expectedKeys = (6...11).map { calendarUtil.start(of: .day, in: localDate(2026, 3, $0, 12)) }
		XCTAssertEqual(groups.compactMap { $0.0 as? Date }, expectedKeys)
		XCTAssertEqual(groups.map { $0.1.count }, [1, 0, 0, 0, 0, 1])
	}

	func testEmptyDaysAcrossTheFallChangeStartAtLocalMidnight() throws {
		// Daylight saving time ends in New York on Sunday, November 1, 2026.
		let attribute = try XCTUnwrap(Weight.dateAttributes[.start])
		let grouper = SameTimeUnitSampleGrouper(attributes: [], .day, attribute)
		let samples: [Sample] = [Weight(70, localDate(2026, 10, 30, 9)), Weight(71, localDate(2026, 11, 3, 9))]

		let groups = try grouper.group(samples: samples)

		let calendarUtil = injected(CalendarUtil.self)
		let expectedKeys = [30, 31].map { calendarUtil.start(of: .day, in: localDate(2026, 10, $0, 12)) }
			+ (1...3).map { calendarUtil.start(of: .day, in: localDate(2026, 11, $0, 12)) }
		XCTAssertEqual(groups.compactMap { $0.0 as? Date }, expectedKeys)
		XCTAssertEqual(groups.map { $0.1.count }, [1, 0, 0, 0, 1])
	}
}
