//
//  Database.swift
//  Data Integration
//
//  Created by Bryan Nova on 6/22/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation
import NotificationBannerSwift
import os

import Common
import DependencyInjection

// sourcery: AutoMockable
public protocol Database {
	/// - Note: `Transaction` objects are only needed for modifications to the database.
	func transaction() -> Transaction

	/// Set whether or not the CoreData persistence has been modified externally (i.e. by an app extension)
	func setModifiedExternally(_ modified: Bool)
	/// Refresh all objects in the CoreData `ManagedObjectContext`
	/// - Note: Necessary when i.e. an app extension modifies the persistence layer
	func refreshContext()

	func fetchedResultsController<Type: NSManagedObject>(
		type: Type.Type,
		sortDescriptors: [NSSortDescriptor],
		cacheName: String?
	) -> NSFetchedResultsController<Type>
	func query<Type: NSManagedObject>(_ fetchRequest: NSFetchRequest<Type>) throws -> [Type]
	func count<Type: NSManagedObject>(_ type: Type.Type) throws -> Int
	func count<Type: NSFetchRequestResult>(_ fetchRequest: NSFetchRequest<Type>) throws -> Int
	/// Pull the specified managed object fresh from the root view context. Need to call this for any newly objects created after transaction is committed.
	func pull<Type: NSManagedObject>(savedObject: Type) throws -> Type
	/// This method needs to be called when trying to establish a relationship between two objects in different contexts.
	/// This will happen if one object has already been saved and the other hasn't been saved yet.
	func pull<Type: NSManagedObject>(savedObject: Type, fromSameContextAs otherObject: NSManagedObject) throws -> Type
	/// This method needs to be called when trying to establish a relationship between two objects in different contexts.
	/// This will happen if one object has already been saved and the other hasn't been saved yet.
	func pull<Type: NSManagedObject>(savedObject: Type, fromContext context: NSManagedObjectContext) throws -> Type

	/// This will completely destroy the persistent store, permanently deleting everything in the entire database.
	func deleteEverything() throws

	/// This is needed for the strong reference cycle between i.e. Activity <-> ActivityDefinition
	/// - Note: See [Apple's CoreData docs on Breaking Strong References Between Objects](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CoreData/MO_Lifecycle.html#//apple_ref/doc/uid/TP40001075-CH31-SW1) for more information
	func cleanUpManagedObjectWithStrongReferenceCycle<Type: NSManagedObject>(_ object: Type)
}

public extension Database {
	func fetchedResultsController<Type: NSManagedObject>(
		type: Type.Type,
		sortDescriptors: [NSSortDescriptor],
		cacheName: String? = nil
	) -> NSFetchedResultsController<Type> {
		fetchedResultsController(type: type, sortDescriptors: sortDescriptors, cacheName: cacheName)
	}
}

/// Records why the shared store failed to open, so the app can tell the user and offer a way forward.
public enum PersistentStoreLoadStatus {
	public private(set) static var failure: Error?
	private static var failedStoreURL: URL?

	/// The store files and any pre-migration copies, for the user to share when asking for help.
	public static var supportFileURLs: [URL] {
		guard let storeURL = failedStoreURL else { return [] }
		var fileURLs = PersistentStoreBackup.storeFiles(at: storeURL)
		if let newestBackup = PersistentStoreBackup.newestBackupDirectory(nextTo: storeURL),
			let backupFiles = try? FileManager.default.contentsOfDirectory(
				at: newestBackup,
				includingPropertiesForKeys: nil
			)
		{
			fileURLs += backupFiles
		}
		return fileURLs
	}

	internal static func record(_ error: Error, storeURL: URL?) {
		failure = error
		failedStoreURL = storeURL
	}
}

/// Copies the SQLite files aside before Core Data migrates them, so a failed migration
/// cannot leave the only copy of the user's data in a state the app cannot open.
internal enum PersistentStoreBackup {
	private static let backupsToKeep = 2
	private static let log = Log()

	static func backUpBeforeMigrationIfNeeded(_ container: NSPersistentContainer) {
		for description in container.persistentStoreDescriptions where description.type == NSSQLiteStoreType {
			guard let storeURL = description.url, FileManager.default.fileExists(atPath: storeURL.path) else { continue }
			do {
				let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
					ofType: NSSQLiteStoreType,
					at: storeURL,
					options: nil
				)
				let needsMigration = !container.managedObjectModel.isConfiguration(
					withName: description.configuration,
					compatibleWithStoreMetadata: metadata
				)
				if needsMigration {
					try copyStoreFiles(at: storeURL)
				}
			} catch {
				log.error("Could not back up the store before migration: %@", errorInfo(error))
			}
		}
	}

	static func storeFiles(at storeURL: URL) -> [URL] {
		["", "-wal", "-shm"]
			.map { URL(fileURLWithPath: storeURL.path + $0) }
			.filter { FileManager.default.fileExists(atPath: $0.path) }
	}

	static func newestBackupDirectory(nextTo storeURL: URL) -> URL? {
		backupDirectories(nextTo: storeURL).first
	}

	private static func backupsDirectory(nextTo storeURL: URL) -> URL {
		storeURL.deletingLastPathComponent().appendingPathComponent("StoreBackups", isDirectory: true)
	}

	/// Newest first, because directory names are UTC timestamps.
	private static func backupDirectories(nextTo storeURL: URL) -> [URL] {
		let directories = (try? FileManager.default.contentsOfDirectory(
			at: backupsDirectory(nextTo: storeURL),
			includingPropertiesForKeys: nil
		)) ?? []
		return directories.sorted { $0.lastPathComponent > $1.lastPathComponent }
	}

	private static func copyStoreFiles(at storeURL: URL) throws {
		let fileManager = FileManager.default
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.timeZone = TimeZone(identifier: "UTC")
		formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
		let destination = backupsDirectory(nextTo: storeURL)
			.appendingPathComponent(formatter.string(from: Date()), isDirectory: true)
		try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
		do {
			for file in storeFiles(at: storeURL) {
				try fileManager.copyItem(at: file, to: destination.appendingPathComponent(file.lastPathComponent))
			}
		} catch {
			// A partial copy is not a backup, and keeping it could push out a complete older one.
			try? fileManager.removeItem(at: destination)
			throw error
		}
		for oldBackup in backupDirectories(nextTo: storeURL).dropFirst(backupsToKeep) {
			try? fileManager.removeItem(at: oldBackup)
		}
	}
}

internal class DatabaseImpl: Database {
	private typealias Me = DatabaseImpl

	private static let signpost = Signpost(log: OSLog(subsystem: Bundle.main.bundleIdentifier!, category: "Database"))
	private static let log = Log()

	private final var persistentContainer: NSPersistentContainer

	// MARK: - Initializers

	public init(_ container: NSPersistentContainer) {
		persistentContainer = container
	}

	// Keep this designated initializer available to FunctionalTestDatabase.
	public init(_ objectModel: NSManagedObjectModel) {
		persistentContainer = Me.makePersistentContainer(objectModel, resetPersistentStores: false)
	}

	public init(_ objectModel: NSManagedObjectModel, resetPersistentStores: Bool) {
		persistentContainer = Me.makePersistentContainer(objectModel, resetPersistentStores: resetPersistentStores)
	}

	private static func makePersistentContainer(
		_ objectModel: NSManagedObjectModel,
		resetPersistentStores: Bool
	) -> NSPersistentContainer {
		let container = SharedPersistentContainer(name: "Introspective", managedObjectModel: objectModel)
		if resetPersistentStores {
			// UI tests need a clean real SQLite store. Clear it before opening so
			// launch does not load an old store, destroy it, and load a second time.
			try! Me.resetPersistentStores(in: container)
		} else {
			// A reset store holds nothing worth keeping, and destroyPersistentStore can leave
			// the emptied files in place, so only back up a store the app is about to open as is.
			PersistentStoreBackup.backUpBeforeMigrationIfNeeded(container)
		}
		container.loadPersistentStores(completionHandler: { description, error in
			if let error = error {
				PersistentStoreLoadStatus.record(error, storeURL: description.url)
				/*
				 Typical reasons for an error here include:
				 * The parent directory does not exist, cannot be created, or disallows writing.
				 * The persistent store is not accessible, due to permissions or data protection when the device is locked.
				 * The device is out of space.
				 * The store could not be migrated to the current model version.
				 Check the error message to determine what the actual problem was.
				 */
				Log().fault("Unresolved error while loading persistent stores: %@", errorInfo(error))
				NotificationBanner(
					title: "Failed to load saved data",
					subtitle: "App functionality will be limited.",
					style: .danger
				).show()
			}
		})
		container.viewContext.automaticallyMergesChangesFromParent = true
		container.viewContext.retainsRegisteredObjects = false
		return container
	}

	internal static func resetPersistentStores(in container: NSPersistentContainer) throws {
		for description in container.persistentStoreDescriptions {
			guard description.type == NSSQLiteStoreType, let url = description.url,
				FileManager.default.fileExists(atPath: url.path) else { continue }
			try container.persistentStoreCoordinator.destroyPersistentStore(at: url, ofType: description.type, options: nil)
		}
	}

	// MARK: - Fetching

	public final func fetchedResultsController<Type: NSManagedObject>(
		type: Type.Type,
		sortDescriptors: [NSSortDescriptor],
		cacheName: String? = nil
	) -> NSFetchedResultsController<Type> {
		let fetchRequest = type.fetchRequest() as! NSFetchRequest<Type>
		fetchRequest.sortDescriptors = sortDescriptors
		fetchRequest.shouldRefreshRefetchedObjects = true
		return NSFetchedResultsController<Type>(
			fetchRequest: fetchRequest,
			managedObjectContext: persistentContainer.viewContext,
			sectionNameKeyPath: nil,
			cacheName: cacheName
		)
	}

	public final func query<Type: NSManagedObject>(_ fetchRequest: NSFetchRequest<Type>) throws -> [Type] {
		Me.signpost.begin(name: "Database Query", idObject: fetchRequest, "%@", fetchRequest.debugDescription)
		fetchRequest.shouldRefreshRefetchedObjects = true
		do {
			let result = try persistentContainer.viewContext.fetch(fetchRequest)
			Me.signpost.end(name: "Database Query", idObject: fetchRequest)
			return result
		} catch {
			Me.signpost.end(name: "Database Query", idObject: fetchRequest)
			throw error
		}
	}

	public final func count<Type: NSManagedObject>(_ type: Type.Type) throws -> Int {
		try count(Type.fetchRequest())
	}

	public final func count<Type: NSFetchRequestResult>(_ fetchRequest: NSFetchRequest<Type>) throws -> Int {
		Me.signpost.begin(name: "Database Count Query", idObject: fetchRequest, "%@", fetchRequest.debugDescription)
		do {
			let result = try persistentContainer.viewContext.count(for: fetchRequest)
			Me.signpost.end(name: "Database Count Query", idObject: fetchRequest)
			return result
		} catch {
			Me.signpost.end(name: "Database Count Query", idObject: fetchRequest)
			throw error
		}
	}

	public final func pull<Type: NSManagedObject>(savedObject: Type) throws -> Type {
		Me.signpost.begin(name: "Pull", idObject: savedObject)
		do {
			let object = try pull(savedObject: savedObject, fromContext: persistentContainer.viewContext)
			Me.signpost.end(name: "Pull", idObject: savedObject)
			return object
		} catch {
			Me.signpost.end(name: "Pull", idObject: savedObject)
			throw error
		}
	}

	public final func pull<Type: NSManagedObject>(
		savedObject: Type,
		fromSameContextAs otherObject: NSManagedObject
	) throws -> Type {
		Me.signpost.begin(name: "Pull", idObject: savedObject)
		do {
			guard let context = otherObject.managedObjectContext else {
				throw UnknownManagedObjectContext()
			}
			let object = try pull(savedObject: savedObject, fromContext: context)
			Me.signpost.end(name: "Pull", idObject: savedObject)
			return object
		} catch {
			Me.signpost.end(name: "Pull", idObject: savedObject)
			throw error
		}
	}

	public final func pull<Type: NSManagedObject>(
		savedObject: Type,
		fromContext context: NSManagedObjectContext
	) throws -> Type {
		let savedObjectInGivenContext = context.object(with: savedObject.objectID)
		return try getObject(savedObjectInGivenContext, as: Type.self)
	}

	// MARK: - Other

	public final func transaction() -> Transaction {
		let backgroundContext = persistentContainer.newBackgroundContext()
		backgroundContext.automaticallyMergesChangesFromParent = true
		backgroundContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
		return TransactionImpl(context: backgroundContext, mainContext: persistentContainer.viewContext)
	}

	public final func setModifiedExternally(_ modified: Bool) {
		// The sync flag has its own writer. Updating metadata must neither access
		// managed objects off their queue nor save unrelated pending UI edits.
		let writer = persistentContainer.newBackgroundContext()
		writer.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
		writer.performAndWait {
			defer { writer.reset() }
			do {
				var syncs = try writer.fetch(CoreDataSync.fetchRequest())
				if syncs.isEmpty {
					guard let entity = NSEntityDescription.entity(forEntityName: CoreDataSync.entityName, in: writer),
						let sync = NSManagedObject(entity: entity, insertInto: writer) as? CoreDataSync else {
						throw GenericError("Unable to initialize persistence synchronization.")
					}
					syncs = [sync]
				}
				for sync in syncs { sync.externallyModified = modified }
				try retryOnFail({ try writer.save() }, maxRetries: 2)
			} catch {
				Me.log.error("Unable to update core data sync", errorInfo(error))
			}
		}
	}

	public final func refreshContext() {
		let viewContext = persistentContainer.viewContext
		// Foreground callbacks may arrive through AsyncUtil's background queue.
		// Keep the complete read/refresh operation on the context's owning queue.
		viewContext.performAndWait {
			do {
				let sync = try getOrCreateSync()
				viewContext.refresh(sync, mergeChanges: true)
				if !sync.externallyModified { return }
			} catch {
				Me.log.error("Failed to check if context should be refreshed: %@", errorInfo(error))
				// Refresh all objects in context on failure.
			}
			injected(NotificationUtil.self).post(.persistenceLayerWillRefresh, object: nil)
			viewContext.refreshAllObjects()
			// Only the sync writer commits this flag; the view context stays unsaved.
			setModifiedExternally(false)
			injected(NotificationUtil.self).post(.persistenceLayerDidRefresh, object: nil, qos: .userInteractive)
		}
	}

	public final func deleteEverything() throws {
		for store in persistentContainer.persistentStoreCoordinator.persistentStores {
			try persistentContainer.persistentStoreCoordinator.destroyPersistentStore(
				at: store.url!,
				ofType: NSSQLiteStoreType,
				options: nil
			)
		}
	}

	public final func cleanUpManagedObjectWithStrongReferenceCycle<Type: NSManagedObject>(_ object: Type) {
		guard let context = object.managedObjectContext else { return }
		context.performAndWait {
			guard !object.isInserted, !object.isDeleted else { return }
			context.refresh(object, mergeChanges: false)
		}
	}

	// MARK: - Helper Functions

	private final func getObject<Type: NSManagedObject>(_ object: NSManagedObject, as type: Type.Type) throws -> Type {
		guard let castedObject = object as? Type else {
			var wasFault = "Object is "
			if !object.isFault {
				wasFault += "not "
			}
			wasFault += "a fault"
			let objectTypeName = type.entity().name ?? type.debugDescription()
			Me.log.error("Could not cast managed object as %@: %@", objectTypeName, wasFault)
			throw FailedToInstantiateObject(objectTypeName: objectTypeName)
		}
		return castedObject
	}

	private final func getOrCreateSync() throws -> CoreDataSync {
		let syncRequest: NSFetchRequest<CoreDataSync> = CoreDataSync.fetchRequest()
		if let sync = try query(syncRequest).first { return sync }
		setModifiedExternally(false)
		// Return the view context's own instance, never the writer's object.
		guard let sync = try query(syncRequest).first else {
			throw GenericError("Unable to read persistence synchronization.")
		}
		return sync
	}
}

public extension Database {
	/// Isolated edits from a UI callback. All work and the final save stay on the main queue.
	func viewContextTransaction<Type: NSManagedObject>(for type: Type.Type, sortedBy key: String) throws -> Transaction {
		guard Thread.isMainThread else { throw GenericError("View-context transactions require the main queue.") }
		let parent = fetchedResultsController(type: type, sortDescriptors: [NSSortDescriptor(key: key, ascending: true)]).managedObjectContext
		let child = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
		child.parent = parent
		return TransactionImpl(context: child, mainContext: parent)
	}
}
