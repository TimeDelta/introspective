//
//  RestfulMindfulTimeTests.swift
//  MoodHealthTests
//
//  Covers restful and mindful time, counted from tagged activities, as Mood Links factors.
//

import XCTest
import Common

final class RestfulMindfulTimeTests: XCTestCase {
	private var calendar: Calendar {
		var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(secondsFromGMT: 0)!; return value
	}
	private let firstDay = ISO8601DateFormatter().date(from: "2024-03-01T00:00:00Z")!

	private func day(_ index: Int, hour: Double = 0) -> Date { firstDay.addingTimeInterval(Double(index) * 86_400 + hour * 3_600) }

	private func record(_ id: String, _ name: String, day index: Int, from start: Double, to end: Double,
		tags: Set<String>) -> ActivityReviewRecord {
		ActivityReviewRecord(id: id, definitionID: name, name: name, start: day(index, hour: start), end: day(index, hour: end),
			tagNames: tags)
	}

	/// Days with a Bath, chosen without a regular pattern so that day-to-day carryover doesn't use up the sample.
	private let bathDays: Set<Int> = [0, 1, 4, 5, 7, 10, 12, 13, 16, 18]
	private let meditationDays: Set<Int> = [2, 3, 8, 11, 14, 17, 19]

	/// Twenty days. Every day has an hour of Reading tagged "Restful"; bath days add a Bath tagged "relaxing" that
	/// overlaps the last half hour of Reading. Meditation days have a quarter hour tagged "Mindful"; Work, untagged,
	/// is on every day. Mood is higher on bath days.
	private func analysis(tags: RestfulMindfulTags = RestfulMindfulTags()) -> MoodAssociationAnalysis {
		var activities = [ActivityReviewRecord]()
		for index in 0 ..< 20 {
			activities.append(record("read\(index)", "Reading", day: index, from: 9, to: 10, tags: ["Restful"]))
			activities.append(record("work\(index)", "Work", day: index, from: 13, to: 17, tags: []))
			if bathDays.contains(index) {
				activities.append(record("bath\(index)", "Bath", day: index, from: 9.5, to: 10.5, tags: [" relaxing "]))
			}
			if meditationDays.contains(index) {
				activities.append(record("med\(index)", "Meditation", day: index, from: 7, to: 7.25, tags: ["Mindful"]))
			}
		}
		let moods = (0 ..< 20).map {
			MoodReviewObservation(date: day($0, hour: 20), rating: bathDays.contains($0) ? 0.8 : 0.3, minimum: 0, maximum: 1)
		}
		return MoodAssociationAnalysis(moods: moods, activities: activities, doses: [], restfulMindfulTags: tags,
			interval: DateInterval(start: day(0), end: day(20)), asOf: day(20), calendar: calendar)
	}

	private func sameDay(_ factor: MoodAssociationFactor, in analysis: MoodAssociationAnalysis) throws -> MoodAssociation {
		try XCTUnwrap(analysis.associations.first { $0.factor == factor && $0.lag == .sameDay }, factor.name)
	}

	func testRestfulTimeCountsOverlappingTaggedActivitiesOnce() throws {
		let analysis = analysis()
		let days = analysis.pairedDays(for: try sameDay(MoodAssociationTime.restful, in: analysis))

		XCTAssertEqual(days.map(\.moodDay), (0 ..< 20).map { day($0) })
		XCTAssertEqual(days.map(\.factorValue), (0 ..< 20).map { bathDays.contains($0) ? 90 : 60 })
	}

	func testMoreRestfulTimeGoesWithHigherMoodHere() throws {
		let analysis = analysis()

		XCTAssertGreaterThan(try sameDay(MoodAssociationTime.restful, in: analysis).correlation, 0.9)
	}

	func testMindfulTimeIsZeroOnRecordedDaysWithoutAMindfulActivity() throws {
		let analysis = analysis()
		let days = analysis.pairedDays(for: try sameDay(MoodAssociationTime.mindful, in: analysis))

		XCTAssertEqual(days.count, 20)
		XCTAssertEqual(days.map(\.factorValue), (0 ..< 20).map { meditationDays.contains($0) ? 15 : 0 })
	}

	func testActivitiesStillCountAsTheirOwnFactors() throws {
		let analysis = analysis()
		let reading = MoodAssociationFactor(id: "activity:Reading", name: "Reading", kind: .activityMinutes)
		let bath = MoodAssociationFactor(id: "activity:Bath", name: "Bath", kind: .activityMinutes)

		let bathDays = analysis.pairedDays(for: try sameDay(bath, in: analysis))
		XCTAssertEqual(bathDays.map(\.factorValue), (0 ..< 20).map { bathDays.contains($0) ? 60 : 0 })
		XCTAssertTrue(analysis.associations.contains { $0.factor == reading } || analysis.untestedFactors.contains(reading))
	}

	func testNoMatchingTagsMeansNoRestfulOrMindfulFactor() {
		let analysis = analysis(tags: RestfulMindfulTags(restfulTags: ["nap"], mindfulTags: ["breathing"]))
		let factors = analysis.associations.map(\.factor) + analysis.untestedFactors

		XCTAssertFalse(factors.contains(MoodAssociationTime.restful))
		XCTAssertFalse(factors.contains(MoodAssociationTime.mindful))
	}

	func testAnUntaggedActivityIsNeitherRestfulNorMindful() {
		let tags = RestfulMindfulTags()

		XCTAssertFalse(tags.isRestful(tagNames: []))
		XCTAssertFalse(tags.isMindful(tagNames: ["work"]))
	}

	func testTagsMatchWithoutRegardToCaseOrSpaces() {
		let tags = RestfulMindfulTags(restfulTags: [" Nap ", ""], mindfulTags: ["Breathing"])

		XCTAssertEqual(tags.restfulTags, ["nap"])
		XCTAssertTrue(tags.isRestful(tagNames: ["NAP"]))
		XCTAssertTrue(tags.isMindful(tagNames: ["breathing "]))
		XCTAssertFalse(tags.isMindful(tagNames: ["nap"]))
	}

	func testTagListsRoundTrip() {
		let tags = RestfulMindfulTags.tags(fromList: "Reading,  bath , ,nap")

		XCTAssertEqual(tags, ["reading", "bath", "nap"])
		XCTAssertEqual(RestfulMindfulTags.list(of: tags), "bath, nap, reading")
	}

	func testDefaultTags() {
		let tags = RestfulMindfulTags()

		XCTAssertEqual(tags.restfulTags, ["restful", "relaxing"])
		XCTAssertEqual(tags.mindfulTags, ["mindful", "meditation"])
	}

	func testPreferencesKeepTheSavedTagsAndFallBackToTheDefaults() throws {
		let suiteName = "RestfulMindfulTimeTests"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
		defaults.removePersistentDomain(forName: suiteName)
		defer { defaults.removePersistentDomain(forName: suiteName) }
		let preferences = RestfulMindfulTagPreferences(defaults: defaults)

		XCTAssertEqual(preferences.tags, RestfulMindfulTags())

		preferences.tags = RestfulMindfulTags(restfulTags: ["Nap"], mindfulTags: [])
		XCTAssertEqual(RestfulMindfulTagPreferences(defaults: defaults).tags,
			RestfulMindfulTags(restfulTags: ["nap"], mindfulTags: []))

		defaults.set(Data("not json".utf8), forKey: "restfulMindfulTags.v1")
		XCTAssertEqual(preferences.tags, RestfulMindfulTags())
	}

	func testMergingJoinsOverlappingAndTouchingIntervals() {
		let merged = MoodAssociationTime.merged([
			DateInterval(start: day(0, hour: 3), end: day(0, hour: 4)),
			DateInterval(start: day(0, hour: 1), end: day(0, hour: 2)),
			DateInterval(start: day(0, hour: 1.5), end: day(0, hour: 3)),
			DateInterval(start: day(0, hour: 6), end: day(0, hour: 7)),
		])

		XCTAssertEqual(merged, [
			DateInterval(start: day(0, hour: 1), end: day(0, hour: 4)),
			DateInterval(start: day(0, hour: 6), end: day(0, hour: 7)),
		])
	}

	func testLinkSummariesNameRestfulAndMindfulTime() {
		func summary(_ factor: MoodAssociationFactor, _ correlation: Double) -> String {
			MoodAssociationsViewController.summary(for: MoodAssociation(factor: factor, lag: .sameDay, pairedDayCount: 20,
				effectiveDayCount: 20, correlation: correlation, confidenceInterval: 0 ... 1, pValue: 0.1, adjustedPValue: 0.1))
		}

		XCTAssertEqual(summary(MoodAssociationTime.restful, 0.5), "More restful time went with a higher mood the same day")
		XCTAssertEqual(summary(MoodAssociationTime.mindful, -0.5), "More mindful time went with a lower mood the same day")
	}
}
