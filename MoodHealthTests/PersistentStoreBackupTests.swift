import XCTest
import CoreData
@testable import Persistence

final class PersistentStoreBackupTests: XCTestCase {
	private static let bundle = Bundle(for: PersistentStoreBackupTests.self)
	private static let currentModel = NSManagedObjectModel.mergedModel(from: [bundle])!
	private var directory: URL!

	override func setUpWithError() throws {
		directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: directory)
	}

	func testCopiesStoreAsideOnlyWhenTheModelNeedsAMigration() throws {
		let modelsURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let previousModel = try XCTUnwrap(
			NSManagedObjectModel(contentsOf: modelsURL.appendingPathComponent("StressCheckIns.mom"))
		)
		let storeURL = directory.appendingPathComponent("backup-test.sqlite")
		// Loading creates the SQLite file with the previous model's version hashes in its metadata.
		let previousContainer = try loadedContainer(previousModel, at: storeURL)
		try close(previousContainer)

		PersistentStoreBackup.backUpBeforeMigrationIfNeeded(unloadedContainer(previousModel, at: storeURL))
		XCTAssertNil(
			PersistentStoreBackup.newestBackupDirectory(nextTo: storeURL),
			"A store that already matches the model must not be copied on every launch"
		)

		PersistentStoreBackup.backUpBeforeMigrationIfNeeded(unloadedContainer(Self.currentModel, at: storeURL))
		let backupDirectory = try XCTUnwrap(PersistentStoreBackup.newestBackupDirectory(nextTo: storeURL))
		let backedUpFileNames = try FileManager.default.contentsOfDirectory(atPath: backupDirectory.path)
		let originalFileNames = PersistentStoreBackup.storeFiles(at: storeURL).map { $0.lastPathComponent }
		XCTAssertTrue(backedUpFileNames.contains("backup-test.sqlite"))
		XCTAssertEqual(Set(backedUpFileNames), Set(originalFileNames))
	}

	func testStoreFilesListsOnlyFilesThatExist() throws {
		let storeURL = directory.appendingPathComponent("files-test.sqlite")
		XCTAssertTrue(PersistentStoreBackup.storeFiles(at: storeURL).isEmpty)
		FileManager.default.createFile(atPath: storeURL.path, contents: Data())
		FileManager.default.createFile(atPath: storeURL.path + "-wal", contents: Data())
		XCTAssertEqual(
			PersistentStoreBackup.storeFiles(at: storeURL).map { $0.lastPathComponent },
			["files-test.sqlite", "files-test.sqlite-wal"]
		)
	}

	private func unloadedContainer(_ model: NSManagedObjectModel, at url: URL) -> NSPersistentContainer {
		let container = NSPersistentContainer(name: "PersistentStoreBackupTests", managedObjectModel: model)
		let description = NSPersistentStoreDescription(url: url)
		description.shouldAddStoreAsynchronously = false
		container.persistentStoreDescriptions = [description]
		return container
	}

	private func loadedContainer(_ model: NSManagedObjectModel, at url: URL) throws -> NSPersistentContainer {
		let container = unloadedContainer(model, at: url)
		var loadError: Error?
		container.loadPersistentStores { _, error in loadError = error }
		if let loadError = loadError { throw loadError }
		return container
	}

	private func close(_ container: NSPersistentContainer) throws {
		container.viewContext.reset()
		for store in container.persistentStoreCoordinator.persistentStores {
			try container.persistentStoreCoordinator.remove(store)
		}
	}
}
