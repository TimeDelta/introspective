//
//  FakeUserDefaultsUtil.swift
//  IntrospectiveTests
//

import Foundation

@testable import Common

/// Keeps user defaults in memory. A key with no stored or stubbed value reads as `defaultBool`.
final class FakeUserDefaultsUtil: UserDefaultsUtil {
	private(set) var storedValues = [UserDefaultKey: Any]()
	private var stubbedBools = [UserDefaultKey: Bool]()
	var defaultBool = false
	private(set) var resetInstructionPromptsCallCount = 0

	func stubBool(_ value: Bool, forKey key: UserDefaultKey) {
		stubbedBools[key] = value
	}

	func resetInstructionPrompts() {
		resetInstructionPromptsCallCount += 1
	}

	func setUserDefault<ValueType>(_ value: ValueType, forKey key: UserDefaultKey) {
		storedValues[key] = value
	}

	func bool(forKey key: UserDefaultKey) -> Bool {
		if let stubbedBool = stubbedBools[key] { return stubbedBool }
		return storedValues[key] as? Bool ?? defaultBool
	}
}
