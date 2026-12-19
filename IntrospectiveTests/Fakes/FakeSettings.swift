//
//  FakeSettings.swift
//  IntrospectiveTests
//

import Foundation

@testable import Common
@testable import Settings

/// Settings kept in memory. Each setter updates the value its getter returns and records the value it was given.
final class FakeSettings: Settings {
	static let entityName = "Settings"

	private var changedSettings = Set<Setting>()
	private var valuesSetBySetting = [Setting: [Any]]()
	private(set) var saveCallCount = 0
	private(set) var resetCallCount = 0
	var saveError: Error?

	var minMood: Double = 0
	var maxMood: Double = 7
	var discreteMoods: Bool = false
	var scaleMoodsOnImport: Bool = false
	var minFatigue: Double = 0
	var maxFatigue: Double = 7
	var discreteFatigue: Bool = false
	var minPain: Double = 0
	var maxPain: Double = 10
	var discretePain: Bool = false
	var autoIgnoreEnabled: Bool = false
	var autoIgnoreSeconds: Int = 0
	var autoTrimWhitespaceInActivityNotes: Bool = false
	var convertTimeZones: Bool = false
	var defaultSearchNearbyDuration: TimeDuration = TimeDuration(15 * 60)

	/// Marks a setting as changed, so `changed(_:)` returns true for it.
	func stubChanged(_ setting: Setting, _ isChanged: Bool) {
		if isChanged { changedSettings.insert(setting) } else { changedSettings.remove(setting) }
	}

	/// The values passed to the setter for `setting`, oldest first.
	func valuesSet<Value>(for setting: Setting, as valueType: Value.Type) -> [Value] {
		(valuesSetBySetting[setting] ?? []).compactMap { $0 as? Value }
	}

	private func record(_ value: Any, for setting: Setting) {
		valuesSetBySetting[setting, default: []].append(value)
	}

	func setMinMood(_ value: Double) {
		minMood = value
		record(value, for: .minMood)
	}

	func setMaxMood(_ value: Double) {
		maxMood = value
		record(value, for: .maxMood)
	}

	func setDiscreteMoods(_ value: Bool) {
		discreteMoods = value
		record(value, for: .discreteMoods)
	}

	func setScaleMoodsOnImport(_ value: Bool) {
		scaleMoodsOnImport = value
		record(value, for: .scaleMoodsOnImport)
	}

	func setMinFatigue(_ value: Double) {
		minFatigue = value
		record(value, for: .minFatigue)
	}

	func setMaxFatigue(_ value: Double) {
		maxFatigue = value
		record(value, for: .maxFatigue)
	}

	func setDiscreteFatigue(_ value: Bool) {
		discreteFatigue = value
		record(value, for: .discreteFatigue)
	}

	func setMinPain(_ value: Double) {
		minPain = value
		record(value, for: .minPain)
	}

	func setMaxPain(_ value: Double) {
		maxPain = value
		record(value, for: .maxPain)
	}

	func setDiscretePain(_ value: Bool) {
		discretePain = value
		record(value, for: .discretePain)
	}

	func setAutoIgnoreEnabled(_ value: Bool) {
		autoIgnoreEnabled = value
		record(value, for: .autoIgnoreEnabled)
	}

	func setAutoIgnoreSeconds(_ value: Int) {
		autoIgnoreSeconds = value
		record(value, for: .autoIgnoreSeconds)
	}

	func setAutoTrimWhitespaceInActivityNotes(_ value: Bool) {
		autoTrimWhitespaceInActivityNotes = value
		record(value, for: .autoTrimWhitespaceInActivityNotes)
	}

	func setConvertTimeZones(_ value: Bool) {
		convertTimeZones = value
		record(value, for: .convertTimeZones)
	}

	func setDefaultSearchNearbyDuration(_ value: TimeDuration) {
		defaultSearchNearbyDuration = value
		record(value, for: .defaultSearchNearbyDuration)
	}

	func changed(_ setting: Setting) -> Bool {
		changedSettings.contains(setting)
	}

	func reset() {
		resetCallCount += 1
	}

	func save() throws {
		saveCallCount += 1
		if let saveError = saveError { throw saveError }
	}
}
