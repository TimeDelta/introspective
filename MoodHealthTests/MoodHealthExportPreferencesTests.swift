//
//  MoodHealthExportPreferencesTests.swift
//  MoodHealthTests
//
//  Covers the switch that exports new moods to Apple Health automatically.
//

import XCTest
import Common

final class MoodHealthExportPreferencesTests: XCTestCase {
	func testAutomaticExportStartsOffAndIsRemembered() throws {
		let suiteName = "MoodHealthExportPreferencesTests"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
		defaults.removePersistentDomain(forName: suiteName)
		defer { defaults.removePersistentDomain(forName: suiteName) }

		XCTAssertFalse(MoodHealthExportPreferences(defaults: defaults).isAutomatic)

		MoodHealthExportPreferences(defaults: defaults).isAutomatic = true
		XCTAssertTrue(MoodHealthExportPreferences(defaults: defaults).isAutomatic)

		MoodHealthExportPreferences(defaults: defaults).isAutomatic = false
		XCTAssertFalse(MoodHealthExportPreferences(defaults: defaults).isAutomatic)
	}
}
