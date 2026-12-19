//
//  FakeDatabase.swift
//  IntrospectiveTests
//

import CoreData
import Foundation

@testable import Persistence

/// A database that hands out the transaction a test sets and returns stubbed query results.
final class FakeDatabase: Database {
	var transactionToReturn: Transaction = FakeTransaction()
	private(set) var transactionCallCount = 0
	private(set) var refreshContextCallCount = 0
	var objectToReturnFromPull: NSManagedObject?
	private var queryResultsByType = [ObjectIdentifier: [NSManagedObject]]()

	func stubQuery<Type: NSManagedObject>(for type: Type.Type, returning results: [Type]) {
		queryResultsByType[ObjectIdentifier(type)] = results
	}

	func transaction() -> Transaction {
		transactionCallCount += 1
		return transactionToReturn
	}

	func refreshContext() {
		refreshContextCallCount += 1
	}

	func fetchedResultsController<Type: NSManagedObject>(
		type: Type.Type,
		sortDescriptors: [NSSortDescriptor],
		cacheName: String?
	) -> NSFetchedResultsController<Type> {
		fatalError("FakeDatabase does not support fetchedResultsController(type:sortDescriptors:cacheName:)")
	}

	func query<Type: NSManagedObject>(_ fetchRequest: NSFetchRequest<Type>) throws -> [Type] {
		(queryResultsByType[ObjectIdentifier(Type.self)] ?? []).map { $0 as! Type }
	}

	func count<Type: NSManagedObject>(_ type: Type.Type) throws -> Int {
		queryResultsByType[ObjectIdentifier(type)]?.count ?? 0
	}

	func count<Type: NSFetchRequestResult>(_ fetchRequest: NSFetchRequest<Type>) throws -> Int {
		fatalError("FakeDatabase does not support count(_:) with a fetch request")
	}

	func pull<Type: NSManagedObject>(savedObject: Type) throws -> Type {
		(objectToReturnFromPull as? Type) ?? savedObject
	}

	func pull<Type: NSManagedObject>(savedObject: Type, fromSameContextAs otherObject: NSManagedObject) throws -> Type {
		(objectToReturnFromPull as? Type) ?? savedObject
	}

	func pull<Type: NSManagedObject>(savedObject: Type, fromContext context: NSManagedObjectContext) throws -> Type {
		(objectToReturnFromPull as? Type) ?? savedObject
	}

	func deleteEverything() throws {}

	func cleanUpManagedObjectWithStrongReferenceCycle<Type: NSManagedObject>(_ object: Type) {}
}
