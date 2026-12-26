//
//  PersistenceInjectionProvider.swift
//  Persistence
//
//  Created by Bryan Nova on 9/30/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

import Common
import DependencyInjection
import Globals

public class PersistenceInjectionProvider: InjectionProvider {
	private typealias Me = PersistenceInjectionProvider

	private static let codableStorage = CodableStorageImpl()
	private static let databaseLock = NSLock()
	/// Created on first request; `databaseLock` guards every read and write.
	nonisolated(unsafe) private static var database: Database?

	public let types: [Any.Type] = [
		CodableStorage.self,
		Database.self,
	]

	private final let objectModel: NSManagedObjectModel

	public init(_ objectModel: NSManagedObjectModel) {
		self.objectModel = objectModel
	}

	public func get<Type>(_ type: Type.Type) throws -> Type {
		switch type {
		case is CodableStorage.Protocol:
			return Me.codableStorage as! Type
		case is Database.Protocol:
			// Two first requests on different threads must not open the store twice.
			let database = Me.databaseLock.withLock { () -> Database in
				if let existing = Me.database { return existing }
				let created = DatabaseImpl(objectModel, resetPersistentStores: Globals.uiTesting)
				Me.database = created
				return created
			}
			return database as! Type
		default:
			throw GenericError("Unknown type: " + String(describing: type))
		}
	}
}
