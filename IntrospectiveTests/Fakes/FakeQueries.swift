//
//  FakeQueries.swift
//  IntrospectiveTests
//
//  Hand-written fakes for queries and the helpers around them. Queries never run: tests read the
//  callbacks they were given and call them with whatever results the test needs.
//

import Foundation
import Instructions
import UIKit

@testable import Introspective
@testable import Attributes
@testable import BooleanAlgebra
@testable import Queries
@testable import Samples

class FakeQuery: Query {
	typealias Callback = (QueryResult?, Error?) -> Void

	var expression: BooleanExpression?
	var mostRecentEntryOnly = false
	var subQuery: (matcher: SubQueryMatcher, query: Query)?

	/// Runs each time `runQuery(callback:)` is called, after the callback is recorded.
	var onRunQuery: ((@escaping Callback) -> Void)?

	private(set) var runQueryCallbacks = [Callback]()
	private(set) var stopCallCount = 0
	private(set) var resetStoppedStateCallCount = 0

	init() {}

	required init(parts _: [BooleanExpressionPart]) throws {}

	func runQuery(callback: @escaping Callback) {
		runQueryCallbacks.append(callback)
		onRunQuery?(callback)
	}

	func stop() {
		stopCallCount += 1
	}

	func resetStoppedState() {
		resetStoppedStateCallCount += 1
	}

	func equalTo(_ otherQuery: Query) -> Bool {
		otherQuery === self
	}
}

final class FakeActivityQuery: FakeQuery, ActivityQuery {}
final class FakeBloodPressureQuery: FakeQuery, BloodPressureQuery {}
final class FakeBodyMassIndexQuery: FakeQuery, BodyMassIndexQuery {}
final class FakeHeartRateQuery: FakeQuery, HeartRateQuery {}
final class FakeLeanBodyMassQuery: FakeQuery, LeanBodyMassQuery {}
final class FakeMedicationDoseQuery: FakeQuery, MedicationDoseQuery {}
final class FakeMoodQuery: FakeQuery, MoodQuery {}
final class FakeRestingHeartRateQuery: FakeQuery, RestingHeartRateQuery {}
final class FakeSexualActivityQuery: FakeQuery, SexualActivityQuery {}
final class FakeSleepQuery: FakeQuery, SleepQuery {}
final class FakeWeightQuery: FakeQuery, WeightQuery {}

/// A sub-query matcher with no attributes that never matches anything.
final class FakeSubQueryMatcher: SubQueryMatcher {
	var mostRecentOnly = false
	var description = "Fake sub query matcher"
	var attributedName: String { description }
	let attributes: [Attribute] = []

	init() {}

	func getSamples<QuerySampleType: Sample>(
		from _: [QuerySampleType],
		matching _: [Sample]
	) throws -> [QuerySampleType] {
		[]
	}

	func equalTo(_ otherMatcher: SubQueryMatcher) -> Bool {
		(otherMatcher as AnyObject) === self
	}

	func equalTo(_ otherAttributed: Attributed) -> Bool {
		(otherAttributed as AnyObject) === self
	}

	func attributeValuesAreValid() -> Bool {
		true
	}

	func value(of attribute: Attribute) throws -> Any? {
		throw UnknownAttributeError(attribute: attribute, for: self)
	}

	func set(attribute: Attribute, to _: Any?) throws {
		throw UnknownAttributeError(attribute: attribute, for: self)
	}
}

final class FakeBooleanExpressionParser: BooleanExpressionParser {
	private var answers = [(matches: ([BooleanExpressionPart]) -> Bool, result: Result<BooleanExpression, Error>)]()
	private(set) var parsedPartLists = [[BooleanExpressionPart]]()

	/// Makes `parse(_:)` give `result` for parts that `matches` accepts, or for any parts when nil.
	func stubParse(_ result: Result<BooleanExpression, Error>, when matches: (([BooleanExpressionPart]) -> Bool)? = nil) {
		answers.append((matches: matches ?? { _ in true }, result: result))
	}

	func parse(_ parts: [BooleanExpressionPart]) throws -> BooleanExpression {
		parsedPartLists.append(parts)
		guard let answer = answers.last(where: { $0.matches(parts) }) else {
			throw FakeNotStubbedError(call: "parse(_:)")
		}
		return try answer.result.get()
	}
}

final class FakeCoachMarksController: CoachMarksControllerProtocol {
	var dataSource: CoachMarksControllerDataSource?
	var delegate: CoachMarksControllerDelegate?
	var animationDelegate: CoachMarksControllerAnimationDelegate?
	var statusBarStyle: UIStatusBarStyle?
	var skipView: (UIView & CoachMarkSkipView)?

	var rotationStyle: RotationStyle {
		get { storedRotationStyle! }
		set { storedRotationStyle = newValue }
	}

	var statusBarVisibility: StatusBarVisibility {
		get { storedStatusBarVisibility! }
		set { storedStatusBarVisibility = newValue }
	}

	var interfaceOrientations: InterfaceOrientations {
		get { storedInterfaceOrientations! }
		set { storedInterfaceOrientations = newValue }
	}

	private var storedRotationStyle: RotationStyle?
	private var storedStatusBarVisibility: StatusBarVisibility?
	private var storedInterfaceOrientations: InterfaceOrientations?

	private(set) var startCallCount = 0
	private(set) var stopCalls = [Bool]()
	private(set) var prepareForChangeCallCount = 0
	private(set) var restoreAfterChangeDidCompleteCallCount = 0

	func start(in _: PresentationContext) {
		startCallCount += 1
	}

	func stop(immediately: Bool) {
		stopCalls.append(immediately)
	}

	func prepareForChange() {
		prepareForChangeCallCount += 1
	}

	func restoreAfterChangeDidComplete() {
		restoreAfterChangeDidCompleteCallCount += 1
	}
}
