import XCTest
import BooleanAlgebra

final class BooleanExpressionIndentationTests: XCTestCase {
	private func levels(_ partTypes: [BooleanExpressionType]) -> [Int] {
		partTypes.indices.map { BooleanExpressionIndentation.level(ofPartAt: $0, in: partTypes) }
	}

	func testPartsOutsideAnyGroup_areAtLevelOne() {
		XCTAssertEqual(levels([.expression, .and, .expression]), [1, 1, 1])
	}

	func testPartsInsideAGroup_areOneLevelDeeperThanTheGroupsStartAndEnd() {
		XCTAssertEqual(levels([.groupStart, .expression, .or, .expression, .groupEnd]), [1, 2, 2, 2, 1])
	}

	func testNestedGroups_indentOneLevelPerGroup() {
		XCTAssertEqual(levels([.groupStart, .groupStart, .expression, .groupEnd, .groupEnd]), [1, 2, 3, 2, 1])
	}

	func testPartsAfterAGroupCloses_returnToTheOuterLevel() {
		XCTAssertEqual(levels([.groupStart, .expression, .groupEnd, .and, .not, .expression]), [1, 2, 1, 1, 1, 1])
	}

	func testUnbalancedGroupEnds_neverGoBelowLevelOne() {
		XCTAssertEqual(levels([.expression, .groupEnd, .groupEnd, .expression]), [1, 1, 1, 1])
	}
}
