import XCTest
import Attributes
import Common
import SampleGroupers

/// Mismatched group values should name the values and types that were actually passed.
final class GrouperErrorMessageTests: XCTestCase {
	private func message(_ body: () throws -> Bool) -> String {
		do { _ = try body(); return "" }
		catch { return (error as? GenericError)?.description ?? String(describing: error) }
	}

	func testSameTimeUnitMismatchNamesBothValues() {
		let grouper = SameTimeUnitSampleGrouper(attributes: [])
		let text = message { try grouper.groupValuesAreEqual(1, 2) }
		XCTAssertTrue(text.contains("'1' and '2'"), text)
	}

	func testAdvancedMismatchNamesTheValueType() {
		let grouper = AdvancedSampleGrouper()
		let firstText = message { try grouper.groupValuesAreEqual(7, "name") }
		XCTAssertTrue(firstText.contains("got a Int: 7"), firstText)
		let secondText = message { try grouper.groupValuesAreEqual("name", 2.5) }
		XCTAssertTrue(secondText.contains("got a Double: 2.5"), secondText)
	}
}
