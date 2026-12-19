//
//  FakeTransaction.swift
//  IntrospectiveTests
//

import CoreData
import Foundation

@testable import Persistence

/// A transaction that records what code under test does with it and returns what a test stubs.
final class FakeTransaction: Transaction {
	/// Each commit uses the next outcome, starting again from the first after the last one.
	/// `nil` means the commit succeeds. An empty list means every commit succeeds.
	var commitOutcomes = [Error?]()
	var onCommit: (() -> Void)?
	private(set) var commitCallCount = 0
	private(set) var resetCallCount = 0
	private(set) var deletedObjects = [CoreDataObject]()
	private(set) var deletedObjectLists = [[NSManagedObject]]()

	private var queryResultsByType = [ObjectIdentifier: Result<[NSManagedObject], Error>]()
	var objectToReturnFromPull: NSManagedObject?
	var objectToReturnFromNew: NSManagedObject?

	func stubQuery<Type: NSManagedObject>(for type: Type.Type, returning results: [Type]) {
		queryResultsByType[ObjectIdentifier(type)] = .success(results)
	}

	func stubQuery<Type: NSManagedObject>(for type: Type.Type, throwing error: Error) {
		queryResultsByType[ObjectIdentifier(type)] = .failure(error)
	}

	func childTransaction() -> Transaction {
		self
	}

	func commit() throws {
		let outcome = commitOutcomes.isEmpty ? nil : commitOutcomes[commitCallCount % commitOutcomes.count]
		commitCallCount += 1
		onCommit?()
		if let error = outcome { throw error }
	}

	func reset() {
		resetCallCount += 1
	}

	func query<Type: NSManagedObject>(_ fetchRequest: NSFetchRequest<Type>) throws -> [Type] {
		guard let result = queryResultsByType[ObjectIdentifier(Type.self)] else { return [] }
		return try result.get().map { $0 as! Type }
	}

	func count<Type: NSFetchRequestResult>(_ fetchRequest: NSFetchRequest<Type>) throws -> Int {
		fatalError("FakeTransaction does not support count(_:)")
	}

	func new<Type: NSManagedObject & CoreDataObject>(_ objectType: Type.Type) throws -> Type {
		guard let object = objectToReturnFromNew as? Type else {
			fatalError("Set objectToReturnFromNew before creating a \(Type.self)")
		}
		return object
	}

	func batchUpdateRequest<Type: CoreDataObject>(for type: Type.Type) -> NSBatchUpdateRequest {
		fatalError("FakeTransaction does not support batchUpdateRequest(for:)")
	}

	func batchUpdate(_ request: NSBatchUpdateRequest) throws -> NSBatchUpdateResult {
		fatalError("FakeTransaction does not support batchUpdate(_:)")
	}

	func pull<Type: NSManagedObject>(savedObject: Type) throws -> Type {
		(objectToReturnFromPull as? Type) ?? savedObject
	}

	func delete(_ coreDataObject: CoreDataObject) throws {
		deletedObjects.append(coreDataObject)
	}

	func deleteAll(_ objects: [NSManagedObject]) throws {
		deletedObjectLists.append(objects)
	}

	func deleteAll(_ objectType: NSManagedObject.Type) throws {}

	func deleteAll(_ entityName: String) throws {}
}
