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

public protocol Database {
	/// - Note: `Transaction` objects are only needed for modifications to the database.
	func transaction() -> Transaction

	/// Merge changes that another process (a widget or Siri) saved since this process last looked,
	/// and refresh all objects in the view context when there are any.
	/// - Note: Changes are found through persistent history, so extensions don't need to report them.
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

/// Reads the store's persistent history after the last transaction this process has seen.
/// The token is kept per store, in this process's own user defaults.
internal final class PersistentHistoryReader {
	private typealias Me = PersistentHistoryReader
	private static let log = Log()
	private let defaults: UserDefaults
	private let tokenKey: String

	init(storeIdentifier: String, defaults: UserDefaults = .standard) {
		self.defaults = defaults
		tokenKey = "PersistentHistoryToken." + storeIdentifier
	}

	var lastToken: NSPersistentHistoryToken? {
		get {
			guard let data = defaults.data(forKey: tokenKey) else { return nil }
			return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
		}
		set {
			guard let token = newValue,
				let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
			else {
				defaults.removeObject(forKey: tokenKey)
				return
			}
			defaults.set(data, forKey: tokenKey)
		}
	}

	/// Call on the context's queue.
	func transactionsSinceLastToken(in context: NSManagedObjectContext) throws -> [NSPersistentHistoryTransaction] {
		let request = NSPersistentHistoryChangeRequest.fetchHistory(after: lastToken)
		request.resultType = .transactionsAndChanges
		let result = try context.execute(request) as? NSPersistentHistoryResult
		return result?.result as? [NSPersistentHistoryTransaction] ?? []
	}

	/// Call on the context's queue. A failed purge only leaves history to be deleted next time.
	func deleteHistory(before token: NSPersistentHistoryToken, in context: NSManagedObjectContext) {
		do {
			_ = try context.execute(NSPersistentHistoryChangeRequest.deleteHistory(before: token))
		} catch {
			Me.log.error("Failed to delete merged persistent history: %@", errorInfo(error))
		}
	}
}

/// Records why the shared store failed to open, so the app can tell the user and offer a way forward.
public enum PersistentStoreLoadStatus {
	private static let lock = NSLock()
	nonisolated(unsafe) private static var recordedFailure: Error?
	nonisolated(unsafe) private static var recordedFailedStoreURL: URL?

	public static var failure: Error? {
		lock.withLock { recordedFailure }
	}

	private static var failedStoreURL: URL? {
		lock.withLock { recordedFailedStoreURL }
	}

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
		lock.withLock {
			recordedFailure = error
			recordedFailedStoreURL = storeURL
		}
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

/// Holds one immutable reference to an `NSPersistentContainer`, which is itself
/// `@unchecked Sendable`; all work on its contexts goes through their `perform` queues.
internal class DatabaseImpl: Database, @unchecked Sendable {
	private typealias Me = DatabaseImpl

	private static let signpost = Signpost(log: OSLog(subsystem: Bundle.main.bundleIdentifier!, category: "Database"))
	private static let log = Log()

	private final let persistentContainer: NSPersistentContainer

	// MARK: - Initializers

	public init(_ container: NSPersistentContainer) {
		persistentContainer = container
		container.viewContext.transactionAuthor = Me.transactionAuthor
	}

	// Keep this designated initializer available to FunctionalTestDatabase.
	public init(_ objectModel: NSManagedObjectModel) {
		persistentContainer = Me.makePersistentContainer(objectModel, resetPersistentStores: false)
		persistentContainer.viewContext.transactionAuthor = Me.transactionAuthor
	}

	public init(_ objectModel: NSManagedObjectModel, resetPersistentStores: Bool) {
		persistentContainer = Me.makePersistentContainer(objectModel, resetPersistentStores: resetPersistentStores)
		persistentContainer.viewContext.transactionAuthor = Me.transactionAuthor
	}

	/// Each process (app, widgets, Siri) marks its own saves, so `refreshContext` can tell
	/// which history transactions came from somewhere else.
	internal static let transactionAuthor = Bundle.main.bundleIdentifier ?? "Introspective"

	private static func makePersistentContainer(
		_ objectModel: NSManagedObjectModel,
		resetPersistentStores: Bool
	) -> NSPersistentContainer {
		let container = SharedPersistentContainer(name: "Introspective", managedObjectModel: objectModel)
		// Every process that opens the shared store must turn this on. A coordinator that opens a
		// store with history but without this option gets the store read-only.
		for description in container.persistentStoreDescriptions {
			description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
		}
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
				// The completion handler can run off the main thread; banners are UI.
				DispatchQueue.main.async {
					NotificationBanner(
						title: "Failed to load saved data",
						subtitle: "App functionality will be limited.",
						style: .danger
					).show()
				}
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
		backgroundContext.transactionAuthor = Me.transactionAuthor
		backgroundContext.automaticallyMergesChangesFromParent = true
		backgroundContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
		return TransactionImpl(context: backgroundContext, mainContext: persistentContainer.viewContext)
	}

	public final func refreshContext() {
		let viewContext = persistentContainer.viewContext
		// Foreground callbacks may arrive through AsyncUtil's background queue.
		// Keep the complete read/refresh operation on the context's owning queue.
		viewContext.performAndWait {
			guard let store = persistentContainer.persistentStoreCoordinator.persistentStores.first else { return }
			// Nil means there is no way to tell what changed, so everything is refreshed.
			let externalTransactions = externalTransactionsSinceLastRefresh(in: store, context: viewContext)
			if externalTransactions?.isEmpty == true { return }
			injected(NotificationUtil.self).post(.persistenceLayerWillRefresh, object: nil)
			for transaction in externalTransactions ?? [] {
				viewContext.mergeChanges(fromContextDidSave: transaction.objectIDNotification())
			}
			viewContext.refreshAllObjects()
			injected(NotificationUtil.self).post(.persistenceLayerDidRefresh, object: nil, qos: .userInteractive)
		}
	}

	/// Call on the context's queue. Returns nil when the store's history can't be read.
	private final func externalTransactionsSinceLastRefresh(
		in store: NSPersistentStore,
		context: NSManagedObjectContext
	) -> [NSPersistentHistoryTransaction]? {
		// In-memory stores and stores opened without the option have no history to read.
		guard store.type == NSSQLiteStoreType,
			(store.options?[NSPersistentHistoryTrackingKey] as? NSNumber)?.boolValue == true
		else { return nil }
		let historyReader = PersistentHistoryReader(storeIdentifier: store.identifier)
		do {
			let transactions = try historyReader.transactionsSinceLastToken(in: context)
			if let newestToken = transactions.last?.token {
				historyReader.lastToken = newestToken
				// Only the app reads history, so what it has merged is no longer needed.
				historyReader.deleteHistory(before: newestToken, in: context)
			}
			return transactions.filter { $0.author != Me.transactionAuthor }
		} catch {
			Me.log.error("Failed to read persistent history: %@", errorInfo(error))
			historyReader.lastToken = nil
			return nil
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
		// performAndWait runs the block before returning, on the context that owns the object.
		nonisolated(unsafe) let object = object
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
