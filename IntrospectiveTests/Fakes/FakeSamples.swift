//
//  FakeSamples.swift
//  IntrospectiveTests
//
//  Hand-written fakes for Core Data samples and moods. Tests set their values directly and stub
//  the few answers that a real sample would work out.
//

import CSV
import Foundation

@testable import Attributes
@testable import Common
@testable import DataExport
@testable import Persistence
@testable import Samples

/// Instance behaviour shared by the sample fakes. Each subclass keeps its own static values.
class FakeSampleBase {
	var description = "Fake sample"
	var attributedName = ""
	var attributes: [Attribute] = []
	/// What `dates()` returns.
	var datesToReturn = [DateType: Date]()
	private var valueAnswers = StubAnswers<Any?>()
	private var equalToAnswers = [(matches: (Sample) -> Bool, answer: Bool)]()

	private(set) var datesCallCount = 0

	init() {}

	/// Makes `value(of:)` give these answers in order, for any attribute.
	func stubValue(_ answers: Any?...) {
		valueAnswers.set(answers)
	}

	/// Makes `equalTo(_:)` give `answer` for samples that `matches` accepts, or for any sample when nil.
	/// Without a stub, a fake sample only equals itself.
	func stubEqualTo(_ answer: Bool, when matches: ((Sample) -> Bool)? = nil) {
		equalToAnswers.append((matches: matches ?? { _ in true }, answer: answer))
	}

	func dates() -> [DateType: Date] {
		datesCallCount += 1
		return datesToReturn
	}

	func value(of attribute: Attribute) throws -> Any? {
		if let answer = valueAnswers.next() {
			return answer
		}
		throw FakeNotStubbedError(call: "value(of: \(attribute.name))")
	}

	func set(attribute _: Attribute, to _: Any?) throws {}

	func attributeValuesAreValid() -> Bool {
		true
	}

	func equalTo(_ otherSample: Sample) -> Bool {
		if let stub = equalToAnswers.last(where: { $0.matches(otherSample) }) {
			return stub.answer
		}
		return (otherSample as AnyObject) === self
	}

	func equalTo(_ otherAttributed: Attributed) -> Bool {
		if let otherSample = otherAttributed as? Sample {
			return equalTo(otherSample)
		}
		return false
	}

	func export(to _: CSVWriter) throws {}
}

final class FakeCoreDataSample: FakeSampleBase, CoreDataSample {
	static var name = "Fake Core Data sample"
	static var attributes: [Attribute] = []
	static var defaultDependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake dependent attribute")
	static var defaultIndependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake independent attribute")
	static var dateAttributes = [DateType: DateAttribute]()
	static var entityName = "FakeCoreDataSample"
	static var exportFileDescription = "Fake Core Data samples"

	static func exportHeaderRow(to _: CSVWriter) throws {}
}

final class FakeSearchableCoreDataSample: FakeSampleBase, SearchableCoreDataSample {
	static var name = "Fake searchable sample"
	static var attributes: [Attribute] = []
	static var defaultDependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake dependent attribute")
	static var defaultIndependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake independent attribute")
	static var dateAttributes = [DateType: DateAttribute]()
	static var entityName = "FakeSearchableCoreDataSample"
	static var exportFileDescription = "Fake searchable samples"

	/// Gives the answer to `matchesSearchString(_:)`. Without it, nothing matches.
	var matchesSearchStringAnswer: ((String) -> Bool)?
	private(set) var searchedStrings = [String]()

	static func exportHeaderRow(to _: CSVWriter) throws {}

	func matchesSearchString(_ searchString: String) -> Bool {
		searchedStrings.append(searchString)
		return matchesSearchStringAnswer?(searchString) ?? false
	}
}

/// A mood whose values a test sets directly. Not final so that tests can make fakes of other ratings from it.
class FakeMood: FakeSampleBase, Mood {
	static var name = "Fake mood"
	static var attributes: [Attribute] = []
	static var defaultDependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake dependent attribute")
	static var defaultIndependentAttribute: Attribute = TextAttribute(id: 0, name: "Fake independent attribute")
	static var dateAttributes = [DateType: DateAttribute]()
	static var entityName = "FakeMood"
	static var exportFileDescription = "Fake moods"
	static var rating = DoubleAttribute(id: 0, name: "Rating")
	static var maxRating = DoubleAttribute(id: 1, name: "Maximum rating")
	static var note = TextAttribute(id: 2, name: "Note")

	var minRating: Double = 0
	var maxRating: Double = 0
	var rating: Double = 0
	var note: String?
	var date = Date()
	var timeZone: TimeZone?

	/// Gives the answer to `matchesSearchString(_:)`. Without it, nothing matches.
	var matchesSearchStringAnswer: ((String) -> Bool)?
	private(set) var searchedStrings = [String]()
	private(set) var sourcesSet = [Sources.MoodSourceNum]()

	static func exportHeaderRow(to _: CSVWriter) throws {}

	func matchesSearchString(_ searchString: String) -> Bool {
		searchedStrings.append(searchString)
		return matchesSearchStringAnswer?(searchString) ?? false
	}

	func setSource(_ source: Sources.MoodSourceNum) {
		sourcesSet.append(source)
	}
}
