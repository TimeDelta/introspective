//
//  FakeGrouping.swift
//  IntrospectiveTests
//
//  Hand-written fakes for attributes, attribute restrictions, sample groupers, group definitions
//  and sample group information. Each one answers what a test stubs and otherwise compares by
//  identity or throws `FakeNotStubbedError`.
//

import Foundation

@testable import Attributes
@testable import AttributeRestrictions
@testable import BooleanAlgebra
@testable import Common
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Samples

/// True when the two sample lists hold equal samples in the same order.
func samplesMatch(_ first: [Sample], _ second: [Sample]) -> Bool {
	first.elementsEqual(second, by: { $0.equalTo($1) })
}

/// Tests set these properties before the fake is shared, so unchecked is safe here.
final class FakeAttribute: Attribute, @unchecked Sendable {
	var id: Int16 = 0
	var name = "Fake attribute"
	var pluralName = "Fake attributes"
	var variableName: String?
	var extendedDescription: String?
	var optional = false
	var valueType: Any.Type = Any.self
	var typeName = "Fake"

	func isValid(value _: Any?) -> Bool {
		true
	}

	func equalTo(_ otherAttribute: Attribute) -> Bool {
		(otherAttribute as AnyObject) === self
	}

	func convertToDisplayableString(from value: Any?) throws -> String {
		String(describing: value)
	}

	func valuesAreEqual(_ first: Any?, _ second: Any?) throws -> Bool {
		String(describing: first) == String(describing: second)
	}
}

/// An attribute restriction that a test can compare however it needs.
final class FakeAttributeRestriction: AnyAttributeRestriction {
	private var fakeDescription = "Fake attribute restriction"
	private var equalToAnswers = [(matches: (BooleanExpression) -> Bool, answer: Bool)]()

	override var description: String {
		get { fakeDescription }
		set { fakeDescription = newValue }
	}

	override var attributedName: String {
		"Fake attribute restriction"
	}

	/// Makes `equalTo` give `answer` for expressions that `matches` accepts, or for any expression when nil.
	/// Without a stub, a restriction only equals itself.
	func stubEqualTo(_ answer: Bool, when matches: ((BooleanExpression) -> Bool)? = nil) {
		equalToAnswers.append((matches: matches ?? { _ in true }, answer: answer))
	}

	override func equalTo(_ otherRestriction: AttributeRestriction) -> Bool {
		equalTo(otherRestriction as BooleanExpression)
	}

	override func equalTo(_ otherExpression: BooleanExpression) -> Bool {
		if let stub = equalToAnswers.last(where: { $0.matches(otherExpression) }) {
			return stub.answer
		}
		return (otherExpression as AnyObject) === self
	}
}

final class FakeSampleGrouper: SampleGrouper {
	static var userVisibleDescription = "Fake grouper"

	var description = "Fake grouper"
	var attributedName: String { description }
	var attributes: [Attribute]

	var groupResult: Result<[(Any, [Sample])], Error>?
	var copyToReturn: SampleGrouper?
	/// Gives the group name for a value. Without it, `groupNameFor(value:)` throws.
	var groupNameForValue: ((Any) -> String?)?
	private var groupValuesAreEqualAnswers = StubAnswers<Result<Bool, Error>>()
	private var equalToAnswers = [(matches: (SampleGrouper) -> Bool, answer: Bool)]()

	private(set) var groupCalls = [[Sample]]()
	private(set) var copyCallCount = 0

	init() {
		attributes = []
	}

	required init(sampleType _: Sample.Type) {
		attributes = []
	}

	required init(attributes: [Attribute]) {
		self.attributes = attributes
	}

	/// Makes `groupValuesAreEqual(_:_:)` give these answers in order.
	func stubGroupValuesAreEqual(_ answers: Bool...) {
		groupValuesAreEqualAnswers.set(answers.map { .success($0) })
	}

	func stubGroupValuesAreEqualError(_ error: Error) {
		groupValuesAreEqualAnswers.set([.failure(error)])
	}

	/// Makes `equalTo(_:)` give `answer` for groupers that `matches` accepts, or for any grouper when nil.
	/// Without a stub, a grouper only equals itself.
	func stubEqualTo(_ answer: Bool, when matches: ((SampleGrouper) -> Bool)? = nil) {
		equalToAnswers.append((matches: matches ?? { _ in true }, answer: answer))
	}

	func group(samples: [Sample]) throws -> [(Any, [Sample])] {
		groupCalls.append(samples)
		guard let groupResult = groupResult else { throw FakeNotStubbedError(call: "group(samples:)") }
		return try groupResult.get()
	}

	func groupNameFor(value: Any) throws -> String {
		guard let name = groupNameForValue?(value) else { throw FakeNotStubbedError(call: "groupNameFor(value:)") }
		return name
	}

	func groupValuesAreEqual(_: Any, _: Any) throws -> Bool {
		guard let answer = groupValuesAreEqualAnswers.next() else {
			throw FakeNotStubbedError(call: "groupValuesAreEqual(_:_:)")
		}
		return try answer.get()
	}

	func copy() -> SampleGrouper {
		copyCallCount += 1
		return copyToReturn ?? self
	}

	func equalTo(_ otherGrouper: SampleGrouper) -> Bool {
		if let stub = equalToAnswers.last(where: { $0.matches(otherGrouper) }) {
			return stub.answer
		}
		return (otherGrouper as AnyObject) === self
	}

	func equalTo(_ otherAttributed: Attributed) -> Bool {
		(otherAttributed as AnyObject) === self
	}

	func value(of attribute: Attribute) throws -> Any? {
		throw UnknownAttributeError(attribute: attribute, for: self)
	}

	func set(attribute: Attribute, to _: Any?) throws {
		throw UnknownAttributeError(attribute: attribute, for: self)
	}
}

final class FakeGroupDefinition: GroupDefinition {
	var name = ""
	var description = ""
	var sampleType: Sample.Type
	var attributeRestrictionExpression: BooleanExpression?
	var expressionParts = [BooleanExpressionPart]()
	var isValidAnswer = true
	var copyToReturn: GroupDefinition?
	private var sampleBelongsAnswers = [(matches: (Sample) -> Bool, answer: Bool)]()
	private var equalToAnswers = [(matches: (GroupDefinition) -> Bool, answer: Bool)]()

	init() {
		sampleType = FakeSample.self
	}

	required init(_ sampleType: Sample.Type) {
		self.sampleType = sampleType
	}

	/// Makes `sampleBelongsInGroup(_:)` give `answer` for `sample`, or for any sample when nil.
	func stubSampleBelongsInGroup(_ answer: Bool, for sample: Sample? = nil) {
		let matches: (Sample) -> Bool = { candidate in sample.map { $0.equalTo(candidate) } ?? true }
		sampleBelongsAnswers.append((matches: matches, answer: answer))
	}

	/// Makes `equalTo(_:)` give `answer` for definitions that `matches` accepts, or for any definition when nil.
	/// Without a stub, a definition only equals itself.
	func stubEqualTo(_ answer: Bool, when matches: ((GroupDefinition) -> Bool)? = nil) {
		equalToAnswers.append((matches: matches ?? { _ in true }, answer: answer))
	}

	func sampleBelongsInGroup(_ sample: Sample) throws -> Bool {
		guard let stub = sampleBelongsAnswers.last(where: { $0.matches(sample) }) else {
			throw FakeNotStubbedError(call: "sampleBelongsInGroup(_:)")
		}
		return stub.answer
	}

	func isValid() -> Bool {
		isValidAnswer
	}

	func copy() -> GroupDefinition {
		copyToReturn ?? self
	}

	func equalTo(_ other: GroupDefinition) -> Bool {
		if let stub = equalToAnswers.last(where: { $0.matches(other) }) {
			return stub.answer
		}
		return (other as AnyObject) === self
	}
}

final class FakeSampleGroupInformation: SampleGroupInformation {
	var name = "Fake information"
	var startDate: Date?
	var endDate: Date?
	var attribute: Attribute
	var description = "Fake information"

	/// Runs each time `compute(forSamples:)` is called.
	var onCompute: (([Sample]) -> Void)?
	private var computeAnswers = [(samples: [Sample]?, answers: StubAnswers<String>)]()
	private var computeGraphableAnswers = [(samples: [Sample]?, answers: StubAnswers<String>)]()

	private(set) var computeCalls = [[Sample]]()
	private(set) var computeGraphableCalls = [[Sample]]()

	init() {
		attribute = FakeAttribute()
	}

	required init(_ attribute: Attribute) {
		self.attribute = attribute
	}

	/// Makes `compute(forSamples:)` give these answers in order for `samples`, or for any samples when nil.
	func stubCompute(_ answers: String..., forSamples samples: [Sample]? = nil) {
		var stubAnswers = StubAnswers<String>()
		stubAnswers.set(answers)
		computeAnswers.append((samples: samples, answers: stubAnswers))
	}

	/// Makes `computeGraphable(forSamples:)` give these answers in order for `samples`, or for any samples when nil.
	func stubComputeGraphable(_ answers: String..., forSamples samples: [Sample]? = nil) {
		var stubAnswers = StubAnswers<String>()
		stubAnswers.set(answers)
		computeGraphableAnswers.append((samples: samples, answers: stubAnswers))
	}

	func compute(forSamples samples: [Sample]) throws -> String {
		computeCalls.append(samples)
		onCompute?(samples)
		return try Self.answer(from: &computeAnswers, for: samples, call: "compute(forSamples:)")
	}

	func computeGraphable(forSamples samples: [Sample]) throws -> String {
		computeGraphableCalls.append(samples)
		return try Self.answer(from: &computeGraphableAnswers, for: samples, call: "computeGraphable(forSamples:)")
	}

	func equalTo(_ other: SampleGroupInformation) -> Bool {
		(other as AnyObject) === self
	}

	private static func answer(
		from stubs: inout [(samples: [Sample]?, answers: StubAnswers<String>)],
		for samples: [Sample],
		call: String
	) throws -> String {
		for index in stubs.indices.reversed() {
			if let stubbedSamples = stubs[index].samples, !samplesMatch(stubbedSamples, samples) { continue }
			if let answer = stubs[index].answers.next() { return answer }
		}
		throw FakeNotStubbedError(call: call)
	}
}
