//
//  FakeInjectionProvider.swift
//  IntrospectiveTests
//

import Foundation

@testable import DependencyInjection

/// A hand-written injection provider that returns the instance a test registered for each type
/// and counts how often each type is requested.
final class FakeInjectionProvider: InjectionProvider {
	enum ProviderError: LocalizedError {
		case nothingRegistered(for: Any.Type)

		var errorDescription: String? {
			switch self {
			case let .nothingRegistered(for: requestedType):
				return "No instance registered for \(requestedType)"
			}
		}
	}

	private let lock = NSLock()
	private var registeredTypes = [Any.Type]()
	private var instancesByType = [ObjectIdentifier: Any]()
	private var requestCountsByType = [ObjectIdentifier: Int]()

	var types: [Any.Type] {
		get { lock.withLock { registeredTypes } }
		set { lock.withLock { registeredTypes = newValue } }
	}

	func register<Service>(_ instance: Service, as serviceType: Service.Type) {
		lock.withLock { instancesByType[ObjectIdentifier(serviceType)] = instance }
	}

	func get<Type>(_ type: Type.Type) throws -> Type {
		let key = ObjectIdentifier(type)
		let instance: Any? = lock.withLock {
			requestCountsByType[key, default: 0] += 1
			return instancesByType[key]
		}
		guard let typedInstance = instance as? Type else {
			throw ProviderError.nothingRegistered(for: type)
		}
		return typedInstance
	}

	func requestCount<Service>(for serviceType: Service.Type) -> Int {
		lock.withLock { requestCountsByType[ObjectIdentifier(serviceType), default: 0] }
	}

	func clearRequests() {
		lock.withLock { requestCountsByType.removeAll() }
	}
}
