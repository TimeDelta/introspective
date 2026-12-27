//
//  MindfulSessionExportTests.swift
//  MoodHealthTests
//
//  Covers which mindful sessions are saved to Apple Health from mindful-tagged activities.
//

import HealthKit
import XCTest
import Common
import Samples

final class MindfulSessionExportTests: XCTestCase {
	private let firstDay = ISO8601DateFormatter().date(from: "2024-03-01T00:00:00Z")!

	private func at(_ hour: Double) -> Date { firstDay.addingTimeInterval(hour * 3_600) }

	private func session(_ id: String, _ start: Double, _ end: Double) -> MindfulSession {
		MindfulSession(activityID: id, start: at(start), end: at(end))
	}

	func testSeparateActivitiesStayAsTheyAre() {
		XCTAssertEqual(MindfulSession.sessions(from: [session("b", 9, 10), session("a", 7, 7.5)]),
			[session("a", 7, 7.5), session("b", 9, 10)])
	}

	func testAnOverlappingActivityStartsWhereTheEarlierOneEnded() {
		XCTAssertEqual(MindfulSession.sessions(from: [session("a", 7, 8), session("b", 7.5, 9)]),
			[session("a", 7, 8), session("b", 8, 9)])
	}

	func testAnActivityInsideAnEarlierOneIsLeftOut() {
		XCTAssertEqual(MindfulSession.sessions(from: [session("a", 7, 9), session("b", 7.5, 8), session("c", 8.5, 10)]),
			[session("a", 7, 9), session("c", 9, 10)])
	}

	func testActivitiesWithNoLengthAreLeftOut() {
		XCTAssertEqual(MindfulSession.sessions(from: [session("a", 7, 7), session("b", 8, 7.5)]), [])
	}

	func testSamplesCarryTheActivityAsTheirSyncIdentifier() {
		let type = HKCategoryType(.mindfulSession)

		let sample = MindfulSessionHealthExport.sample(for: session("x-coredata://store/Activity/p1", 7, 7.25), type: type)

		XCTAssertEqual(sample.categoryType, type)
		XCTAssertEqual(sample.startDate, at(7))
		XCTAssertEqual(sample.endDate, at(7.25))
		XCTAssertEqual(sample.metadata?[HKMetadataKeySyncIdentifier] as? String, "mindful:x-coredata://store/Activity/p1")
		XCTAssertEqual(sample.metadata?[MindfulSessionHealthExport.exportMarker] as? Bool, true)
	}

	func testSaveMessageSaysHowManyWereSaved() {
		XCTAssertEqual(MoodAssociationsViewController.mindfulSaveMessage(count: 1),
			"Saved 1 mindful session as Mindful Minutes in Apple Health.")
		XCTAssertEqual(MoodAssociationsViewController.mindfulSaveMessage(count: 12),
			"Saved 12 mindful sessions as Mindful Minutes in Apple Health.")
		XCTAssertTrue(MoodAssociationsViewController.mindfulSaveMessage(count: 0).hasPrefix("No finished activities"))
	}

	func testFingerprintChangesWithAnySession() {
		let sessions = [session("a", 7, 8), session("b", 9, 10)]

		XCTAssertEqual(MindfulSession.fingerprint(of: sessions), MindfulSession.fingerprint(of: sessions))
		XCTAssertNotEqual(MindfulSession.fingerprint(of: sessions), MindfulSession.fingerprint(of: [session("a", 7, 8)]))
		XCTAssertNotEqual(MindfulSession.fingerprint(of: sessions),
			MindfulSession.fingerprint(of: [session("a", 7, 8), session("b", 9, 10.5)]))
		XCTAssertNotEqual(MindfulSession.fingerprint(of: sessions), MindfulSession.fingerprint(of: []))
	}

	func testSyncPreferencesStartOffAndRememberTheLastSave() throws {
		let suiteName = "MindfulSessionExportTests"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
		defaults.removePersistentDomain(forName: suiteName)
		defer { defaults.removePersistentDomain(forName: suiteName) }
		let preferences = MindfulHealthSyncPreferences(defaults: defaults)
		let sessions = [session("a", 7, 8)]

		XCTAssertFalse(preferences.isAutomatic)
		XCTAssertTrue(preferences.needsSaving(sessions))
		XCTAssertTrue(preferences.needsSaving([]))

		preferences.lastSavedFingerprint = MindfulSession.fingerprint(of: sessions)
		XCTAssertFalse(preferences.needsSaving(sessions))
		XCTAssertTrue(preferences.needsSaving([session("a", 7, 9)]))

		preferences.isAutomatic = true
		XCTAssertTrue(MindfulHealthSyncPreferences(defaults: defaults).isAutomatic)
	}

	func testTurningOnAutomaticSavingSaysWhenItSaves() {
		XCTAssertEqual(MoodAssociationsViewController.automaticSavingOnMessage,
			"From now on, mindful time goes to Apple Health each time you leave Introspective.")
	}
}
