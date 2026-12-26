//
//  SettingsInjectionProvider.swift
//  Settings
//
//  Created by Bryan Nova on 10/1/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation

import Common
import DependencyInjection
import Persistence

public class SettingsInjectionProvider: InjectionProvider {
	private typealias Me = SettingsInjectionProvider
	// Recursive, in case loading Settings asks the injector for Settings again on the same thread.
	private static let settingsLock = NSRecursiveLock()
	/// Loaded on first request; `settingsLock` guards every read and write.
	nonisolated(unsafe) private static var settings: Settings?

	/// Nothing assigns this, so it stays false; a constant keeps that behavior without shared mutable state.
	public static let functionalTesting = false

	public final let types: [Any.Type] = [
		Settings.self,
	]

	public init() {}

	public func get<Type>(_ type: Type.Type) throws -> Type {
		switch type {
		case is Settings.Protocol:
			guard !Me.functionalTesting else { return DummySettings() as! Type }
			Me.settingsLock.lock()
			defer { Me.settingsLock.unlock() }
			if Me.settings == nil {
				do {
					let existingSettings = try database().query(SettingsImpl.fetchRequest())
					if existingSettings.isEmpty {
						do {
							let transaction = database().transaction()
							let settings = try retryOnFail({ try transaction.new(SettingsImpl.self) }, maxRetries: 2)
							try retryOnFail({ try transaction.commit() }, maxRetries: 2)
							Me.settings = try database().pull(savedObject: settings)
						} catch {
							fatalError(String(
								format: "Failed to create or save default settings: %@",
								errorInfo(error)
							))
						}
					} else {
						Me.settings = existingSettings[0]
					}
				} catch {
					fatalError(String(format: "Failed to load settings: %@", errorInfo(error)))
				}
			}
			return Me.settings as! Type
		default:
			throw GenericError("Unknown type: " + String(describing: type))
		}
	}

	private final func database() -> Database {
		injected(Database.self)
	}
}
