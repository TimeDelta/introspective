//
//  FakeHelpers.swift
//  IntrospectiveTests
//
//  Hand-written fakes for small helper protocols. Each one answers with the real implementation
//  unless a test stubs an answer, and records the calls that tests check.
//

import Foundation
import UIKit

@testable import Attributes
@testable import Common
@testable import DataExport
@testable import Samples

/// Answers taken in order, starting again from the first after the last one.
struct StubAnswers<Answer> {
	private var answers = [Answer]()
	private var nextIndex = 0

	init() {}

	var isEmpty: Bool { answers.isEmpty }

	mutating func set(_ newAnswers: [Answer]) {
		answers = newAnswers
		nextIndex = 0
	}

	mutating func next() -> Answer? {
		guard !answers.isEmpty else { return nil }
		defer { nextIndex += 1 }
		return answers[nextIndex % answers.count]
	}
}

final class FakeStringUtil: StringUtil {
	let realStringUtil = StringUtilImpl()
	private var isNumberAnswers = StubAnswers<Bool>()
	private var isDayOfWeekAnswers = StubAnswers<Bool>()

	/// Makes `isNumber(_:)` give these answers in order, for any input.
	func stubIsNumber(_ answers: Bool...) {
		isNumberAnswers.set(answers)
	}

	/// Makes `isDayOfWeek(_:)` give these answers in order, for any input.
	func stubIsDayOfWeek(_ answers: Bool...) {
		isDayOfWeekAnswers.set(answers)
	}

	func isNumber(_ str: String) -> Bool {
		isNumberAnswers.next() ?? realStringUtil.isNumber(str)
	}

	func isInteger(_ str: String) -> Bool {
		realStringUtil.isInteger(str)
	}

	func rangeOfNumberIn(_ str: String) -> Range<String.Index>? {
		realStringUtil.rangeOfNumberIn(str)
	}

	func isDayOfWeek(_ str: String) -> Bool {
		isDayOfWeekAnswers.next() ?? realStringUtil.isDayOfWeek(str)
	}
}

final class FakeMoodUiUtil: MoodUiUtil {
	let realMoodUiUtil = MoodUiUtilImpl()
	private var valueStrings = [(value: Double?, text: String)]()
	var colorToReturn: UIColor?
	var feedbackMessageToReturn: String?
	private(set) var valueToStringCalls = [Double]()
	private(set) var colorForMoodCalls = [(rating: Double, minRating: Double, maxRating: Double)]()

	func clearCalls() {
		valueToStringCalls.removeAll()
		colorForMoodCalls.removeAll()
	}

	/// Stubs `valueToString(_:)`. A `nil` value matches any value.
	func stubValueToString(_ text: String, for value: Double? = nil) {
		valueStrings.append((value: value, text: text))
	}

	func valueToString(_ value: Double) -> String {
		valueToStringCalls.append(value)
		return valueStrings.last { $0.value == nil || $0.value == value }?.text ?? realMoodUiUtil.valueToString(value)
	}

	func colorForMood(rating: Double, minRating: Double, maxRating: Double) -> UIColor {
		colorForMoodCalls.append((rating: rating, minRating: minRating, maxRating: maxRating))
		return colorToReturn ?? realMoodUiUtil.colorForMood(rating: rating, minRating: minRating, maxRating: maxRating)
	}

	func feedbackMessage(for rating: Double, min: Double, max: Double) -> String {
		feedbackMessageToReturn ?? realMoodUiUtil.feedbackMessage(for: rating, min: min, max: max)
	}
}

/// Records notifications instead of posting them, unless a test sets `onPost`.
final class FakeNotificationUtil: NotificationUtil {
	struct Post {
		let name: Notification.Name
		let object: Any?
		let userInfo: [UserInfoKey: Any]?
		let qos: DispatchQoS.QoSClass?
	}

	private let lock = NSLock()
	private var recordedPosts = [Post]()
	var onPost: ((Post) -> Void)?

	var posts: [Post] { lock.withLock { recordedPosts } }

	func posts(named name: NotificationName) -> [Post] {
		posts(named: name.toName())
	}

	func posts(named name: Notification.Name) -> [Post] {
		posts.filter { $0.name == name }
	}

	func post(_ name: NotificationName, object: Any?, userInfo: [UserInfoKey: Any]?, qos: DispatchQoS.QoSClass?) {
		post(name.toName(), object: object, userInfo: userInfo, qos: qos)
	}

	func post(_ name: Notification.Name, object: Any?, userInfo: [UserInfoKey: Any]?, qos: DispatchQoS.QoSClass?) {
		let post = Post(name: name, object: object, userInfo: userInfo, qos: qos)
		lock.withLock { recordedPosts.append(post) }
		onPost?(post)
	}
}

final class FakeNumericSampleUtil: NumericSampleUtil {
	let realNumericSampleUtil = NumericSampleUtilImpl()
	/// Returned by `max(for:over:as:)` for any arguments when set.
	var maxToReturn: Any?
	/// Returned by `average(for:over:)` for any arguments when set.
	var averageToReturn: Double?

	func average(
		for attribute: Attribute,
		over samples: [Sample],
		per aggregationUnit: Calendar.Component?
	) throws -> [(date: Date?, value: Double)] {
		try realNumericSampleUtil.average(for: attribute, over: samples, per: aggregationUnit)
	}

	func average(for attribute: Attribute, over samples: [Sample]) throws -> Double {
		if let averageToReturn = averageToReturn { return averageToReturn }
		return try realNumericSampleUtil.average(for: attribute, over: samples)
	}

	func count(over samples: [Sample], per aggregationUnit: Calendar.Component?) throws -> [(date: Date?, value: Int)] {
		try realNumericSampleUtil.count(over: samples, per: aggregationUnit)
	}

	func max<Type: Comparable>(
		for attribute: Attribute,
		over samples: [Sample],
		per aggregationUnit: Calendar.Component?,
		as type: Type.Type
	) throws -> [(date: Date?, value: Type)] {
		try realNumericSampleUtil.max(for: attribute, over: samples, per: aggregationUnit, as: type)
	}

	func max<Type: Comparable>(for attribute: Attribute, over samples: [Sample], as type: Type.Type) throws -> Type {
		if let maxToReturn = maxToReturn as? Type { return maxToReturn }
		return try realNumericSampleUtil.max(for: attribute, over: samples, as: type)
	}

	func min<Type: Comparable>(
		for attribute: Attribute,
		over samples: [Sample],
		per aggregationUnit: Calendar.Component?,
		as type: Type.Type
	) throws -> [(date: Date?, value: Type)] {
		try realNumericSampleUtil.min(for: attribute, over: samples, per: aggregationUnit, as: type)
	}

	func min<Type: Comparable>(for attribute: Attribute, over samples: [Sample], as type: Type.Type) throws -> Type {
		try realNumericSampleUtil.min(for: attribute, over: samples, as: type)
	}

	func sum<Type: Numeric>(
		for attribute: Attribute,
		over samples: [Sample],
		per aggregationUnit: Calendar.Component?,
		as type: Type.Type
	) throws -> [(date: Date?, value: Type)] {
		try realNumericSampleUtil.sum(for: attribute, over: samples, per: aggregationUnit, as: type)
	}

	func sum<Type: Numeric>(for attribute: Attribute, over samples: [Sample], as type: Type.Type) throws -> Type {
		try realNumericSampleUtil.sum(for: attribute, over: samples, as: type)
	}
}
