import XCTest
import UIKit
import WSTagsField
@testable import DataImport
import HealthKit
import CoreData
import UIKit
import CSV
@testable import Common
import DependencyInjection
import BooleanAlgebra
import AttributeRestrictions
import Attributes
@testable import DataExport
import SampleGroupers
@testable import SampleGroupInformation
@testable import Persistence
@testable import Queries
@testable import Samples
@testable import Settings
@testable import UIExtensions

private final class SavedQueryTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self, Settings.self]
	let database: Database
	let settings: Settings
	init(_ database: Database, _ settings: Settings) { self.database = database; self.settings = settings }
	func get<Type>(_ type: Type.Type) throws -> Type {
		if type == Database.self { return database as! Type }
		if type == Settings.self { return settings as! Type }
		throw NSError(domain: "SavedQueryTests", code: 1)
	}
}

private struct RegistryLevel1 { let value: Int }
private struct RegistryLevel2 { let value: Int }
private struct RegistryLevel3 { let value: Int }
private struct RegistryLevel4 { let value: Int }
private struct RegistryLevel5 { let value: Int }
private struct RegistryLeaf { let value: Int }

private final class RegistryLeafProvider: InjectionProvider {
	let types: [Any.Type] = [RegistryLeaf.self]
	let value: Int
	init(_ value: Int) { self.value = value }
	func get<T>(_ type: T.Type) throws -> T { RegistryLeaf(value: value) as! T }
}

private final class RegistryChainProvider: InjectionProvider {
	let types: [Any.Type] = [RegistryLevel1.self, RegistryLevel2.self, RegistryLevel3.self, RegistryLevel4.self, RegistryLevel5.self]
	func get<T>(_ type: T.Type) throws -> T {
		if type == RegistryLevel1.self { return RegistryLevel1(value: injected(RegistryLevel2.self).value + 1) as! T }
		if type == RegistryLevel2.self {
			DependencyInjector.register([RegistryLeafProvider(7)])
			return RegistryLevel2(value: injected(RegistryLevel3.self).value + 1) as! T
		}
		if type == RegistryLevel3.self { return RegistryLevel3(value: injected(RegistryLevel4.self).value + 1) as! T }
		if type == RegistryLevel4.self { return RegistryLevel4(value: injected(RegistryLevel5.self).value + 1) as! T }
		return RegistryLevel5(value: 1) as! T
	}
}

private final class ReviewHealthStub: HealthKitUtil, InjectionProvider {
	let types: [Any.Type] = [HealthKitUtil.self]
	var authorization: ((Error?) -> Void)?
	var samples: (([HKSample]?, Error?) -> Void)?
	var stopCount = 0
	func get<Type>(_ type: Type.Type) throws -> Type { self as! Type }
	func setTimeZoneIfApplicable(for date: inout Date, from sample: HKSample) {}
	func calculate(_ calculation: HKStatisticsOptions, _ type: HealthKitQuantitySample.Type,
		from startDate: Date, to endDate: Date, callback: @escaping (Double?, Error?) -> Void) { callback(nil, nil) }
	func preferredUnitFor(_ typeId: HKQuantityTypeIdentifier) -> HKUnit? { HKUnit.count() }
	func getAuthorization(callback: @escaping (Error?) -> Void) { authorization = callback }
	func getSamples(for type: HealthKitSample.Type, from startDate: Date?, to endDate: Date?,
		predicate: NSPredicate?, callback: @escaping ([HKSample]?, Error?) -> Void) -> (() -> Void) {
		samples = callback
		// Model HealthKit retaining the result handler until stopped.
		return { _ = callback; self.stopCount += 1 }
	}
}

private final class ChartInsertionProbeView: UIView {
	var onChartInsertion: (() -> Void)?
	override func didAddSubview(_ subview: UIView) {
		super.didAddSubview(subview)
		if subview.accessibilityIdentifier == "xy chart" { onChartInsertion?() }
	}
}

private final class ObservedExportStream: OutputStream {
	private let output: OutputStream
	private let didWrite: () -> Void
	private let failWrite: () -> Bool
	private var failed = false
	init(url: URL, failWrite: @escaping () -> Bool, didWrite: @escaping () -> Void) {
		output = OutputStream(url: url, append: false)!
		self.didWrite = didWrite
		self.failWrite = failWrite
		super.init(toMemory: Void())
	}
	override func open() { output.open() }
	override func close() { output.close() }
	override var hasSpaceAvailable: Bool { output.hasSpaceAvailable }
	override var streamStatus: Stream.Status { output.streamStatus }
	override var streamError: Error? { failed ? NSError(domain: "ExportWriteFailure", code: 1) : output.streamError }
	override func write(_ buffer: UnsafePointer<UInt8>, maxLength len: Int) -> Int {
		if failWrite() { failed = true; return -1 }
		let result = output.write(buffer, maxLength: len)
		didWrite()
		return result
	}
}

private final class ObservedExportIO: IOUtil, InjectionProvider {
	let types: [Any.Type] = [IOUtil.self]
	let didWrite: () -> Void
	let failWrite: () -> Bool
	init(failWrite: @escaping () -> Bool = { false }, didWrite: @escaping () -> Void) {
		self.didWrite = didWrite; self.failWrite = failWrite
	}
	func get<T>(_ type: T.Type) throws -> T { self as! T }
	func contentsOf(_ url: URL) throws -> String { try IOUtilImpl().contentsOf(url) }
	func csvReader(url: URL, hasHeaderRow: Bool) throws -> CSVReader { try IOUtilImpl().csvReader(url: url, hasHeaderRow: hasHeaderRow) }
	func csvWriter(url: URL) throws -> CSVWriter {
		try CSVWriter(stream: ObservedExportStream(url: url, failWrite: failWrite, didWrite: didWrite), delimiter: ",", newline: .lf)
	}
}

private final class ExportBufferProbe: Exportable {
	static let exportFileDescription = "Probe"
	let value: Int
	let write: (Int) throws -> Void
	let released: () -> Void
	init(_ value: Int, write: @escaping (Int) throws -> Void, released: @escaping () -> Void = {}) {
		self.value = value; self.write = write; self.released = released
	}
	deinit { released() }
	static func exportHeaderRow(to csv: CSVWriter) throws { try csv.write(field: "value") }
	func export(to csv: CSVWriter) throws { try write(value); try csv.write(field: String(value)) }
}

// Exercise real SQLite fetches while recording the number of returned objects.
private final class ActivityLookupDatabase: Database {
	let base: Database
	var returnedCounts = [Int]()
	init(_ base: Database) { self.base = base }
	func transaction() -> Transaction { base.transaction() }
	func refreshContext() { base.refreshContext() }
	func fetchedResultsController<T: NSManagedObject>(type: T.Type, sortDescriptors: [NSSortDescriptor],
		cacheName: String?) -> NSFetchedResultsController<T> {
		base.fetchedResultsController(type: type, sortDescriptors: sortDescriptors, cacheName: cacheName)
	}
	func query<T: NSManagedObject>(_ request: NSFetchRequest<T>) throws -> [T] {
		let result = try base.query(request)
		returnedCounts.append(result.count)
		return result
	}
	func count<T: NSManagedObject>(_ type: T.Type) throws -> Int { try base.count(type) }
	func count<T: NSFetchRequestResult>(_ request: NSFetchRequest<T>) throws -> Int { try base.count(request) }
	func pull<T: NSManagedObject>(savedObject: T) throws -> T { try base.pull(savedObject: savedObject) }
	func pull<T: NSManagedObject>(savedObject: T, fromSameContextAs otherObject: NSManagedObject) throws -> T {
		try base.pull(savedObject: savedObject, fromSameContextAs: otherObject)
	}
	func pull<T: NSManagedObject>(savedObject: T, fromContext context: NSManagedObjectContext) throws -> T {
		try base.pull(savedObject: savedObject, fromContext: context)
	}
	func deleteEverything() throws { try base.deleteEverything() }
	func cleanUpManagedObjectWithStrongReferenceCycle<T: NSManagedObject>(_ object: T) {
		base.cleanUpManagedObjectWithStrongReferenceCycle(object)
	}
}

final class SavedQueryTests: XCTestCase {
	private static let bundle = Bundle(for: SavedQueryTests.self)
	private static let model = NSManagedObjectModel.mergedModel(from: [bundle])!
	private var directory: URL!
	private var container: NSPersistentContainer!
	private let dao = StoredQueriesDAOImpl()

	override func setUpWithError() throws {
		_ = CommonInjectionProvider() // Register secure value transformers before opening the model.
		directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		container = try open(Self.model, at: directory.appendingPathComponent("queries.sqlite"))
		try registerStore()
	}

	override func tearDownWithError() throws {
		container.viewContext.reset()
		for store in container.persistentStoreCoordinator.persistentStores { try container.persistentStoreCoordinator.remove(store) }
		container = nil
		try FileManager.default.removeItem(at: directory)
	}

	private func open(_ model: NSManagedObjectModel, at url: URL) throws -> NSPersistentContainer {
		let value = NSPersistentContainer(name: "SavedQueryTests", managedObjectModel: model)
		let description = NSPersistentStoreDescription(url: url)
		description.shouldAddStoreAsynchronously = false
		description.shouldMigrateStoreAutomatically = true
		description.shouldInferMappingModelAutomatically = true
		value.persistentStoreDescriptions = [description]
		var failure: Error?
		value.loadPersistentStores { _, error in failure = error }
		if let error = failure { throw error }
		value.viewContext.automaticallyMergesChangesFromParent = true
		return value
	}

	func testCachedCalendarStylesMatchFreshFormattingAndParsing() {
		let util = CalendarUtilImpl()
		let styles: [DateFormatter.Style] = [.none, .short, .medium, .long, .full]
		let dates = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 1_710_055_800),
			Date(timeIntervalSince1970: 1_730_613_600)]
		for dateStyle in styles {
			for timeStyle in styles {
				let reference = DateFormatter()
				reference.dateStyle = dateStyle; reference.timeStyle = timeStyle; reference.timeZone = nil
				for date in dates {
					let text = util.string(for: date, dateStyle: dateStyle, timeStyle: timeStyle)
					XCTAssertEqual(text, reference.string(from: date))
					XCTAssertEqual(util.date(from: text, dateStyle: dateStyle, timeStyle: timeStyle), reference.date(from: text))
				}
			}
		}
		XCTAssertNil(util.date(from: "not a date", dateStyle: .full, timeStyle: .full))
	}

	func testCalendarFormatterCacheReusesAllTwentyFiveStylePairs() {
		let creations = FormatterCreationCounter()
		let cache = CalendarStyleFormatterCache(center: NotificationCenter(), createFormatter: { date, time in
			_ = creations.increment()
			let formatter = DateFormatter(); formatter.dateStyle = date; formatter.timeStyle = time; formatter.timeZone = nil
			return formatter
		})
		let styles: [DateFormatter.Style] = [.none, .short, .medium, .long, .full]
		for _ in 0..<3 {
			for date in styles {
				for time in styles { _ = cache.formatter(dateStyle: date, timeStyle: time) }
			}
		}
		XCTAssertEqual(creations.value, 25, "Repeated lookups must reuse the existing style formatters")
	}

	func testCalendarFormatterCacheInvalidatesNotificationsWithoutRetainingObservers() {
		let center = NotificationCenter()
		weak var released: CalendarStyleFormatterCache?
		autoreleasepool {
			let cache = CalendarStyleFormatterCache(center: center)
			let first = cache.formatter(dateStyle: .full, timeStyle: .full)
			XCTAssertTrue(first === cache.formatter(dateStyle: .full, timeStyle: .full))
			center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
			let afterLocale = cache.formatter(dateStyle: .full, timeStyle: .full)
			XCTAssertFalse(first === afterLocale)
			center.post(name: .NSSystemTimeZoneDidChange, object: nil)
			XCTAssertFalse(afterLocale === cache.formatter(dateStyle: .full, timeStyle: .full))
			released = cache
		}
		XCTAssertNil(released)
	}

	func testCalendarFormatterCacheTracksDefaultTimeZoneChangesWithoutNotifications() {
		let original = NSTimeZone.default
		defer { NSTimeZone.default = original }
		let cache = CalendarStyleFormatterCache(center: NotificationCenter())
		let date = Date(timeIntervalSince1970: 1_700_000_000)
		NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
		let utc = cache.formatter(dateStyle: .full, timeStyle: .full)
		let utcText = utc.string(from: date)
		NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
		let pacific = cache.formatter(dateStyle: .full, timeStyle: .full)
		let reference = DateFormatter(); reference.dateStyle = .full; reference.timeStyle = .full; reference.timeZone = nil
		XCTAssertFalse(utc === pacific)
		XCTAssertEqual(pacific.string(from: date), reference.string(from: date))
		XCTAssertNotEqual(pacific.string(from: date), utcText)
		NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
		XCTAssertEqual(cache.formatter(dateStyle: .full, timeStyle: .full).string(from: date), utcText)
	}

	func testConcurrentCalendarFormattingAndParsingDoNotMixStyles() {
		let date = Date(timeIntervalSince1970: 1_700_000_000)
		let styles: [DateFormatter.Style] = [.short, .medium, .long, .full]
		let expected = styles.map { style -> (text: String, date: Date?) in
			let formatter = DateFormatter(); formatter.dateStyle = style; formatter.timeStyle = style; formatter.timeZone = nil
			let text = formatter.string(from: date)
			return (text, formatter.date(from: text))
		}
		let lock = NSLock()
		var mismatches = 0
		DispatchQueue.concurrentPerform(iterations: 200) { index in
			let position = index % styles.count, style = styles[position]
			let util = CalendarUtilImpl()
			let text = util.string(for: date, dateStyle: style, timeStyle: style)
			let parsed = util.date(from: expected[position].text, dateStyle: style, timeStyle: style)
			if text != expected[position].text || parsed != expected[position].date {
				lock.lock(); mismatches += 1; lock.unlock()
			}
		}
		XCTAssertEqual(mismatches, 0)
	}

	func testCalendarFormatterInvalidationDiscardsAnInFlightOldConfiguration() {
		let center = NotificationCenter()
		let started = expectation(description: "Old formatter construction started")
		let finished = expectation(description: "Formatter lookup completed")
		let release = DispatchSemaphore(value: 0), lock = NSLock()
		let stale = DateFormatter(); stale.dateFormat = "'outdated'"
		let replacement = DateFormatter(); replacement.dateFormat = "'current'"
		let creations = FormatterCreationCounter()
		var result: DateFormatter?
		let cache = CalendarStyleFormatterCache(center: center, createFormatter: { _, _ in
			let first = creations.increment() == 1
			if first {
				started.fulfill()
				XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
				return stale
			}
			return replacement
		})
		DispatchQueue.global().async {
			let formatter = cache.formatter(dateStyle: .full, timeStyle: .full)
			lock.lock(); result = formatter; lock.unlock()
			finished.fulfill()
		}
		wait(for: [started], timeout: 5)
		center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
		release.signal()
		wait(for: [finished], timeout: 5)
		lock.lock(); let actual = result; lock.unlock()
		let count = creations.value
		XCTAssertTrue(actual === replacement)
		XCTAssertEqual(actual?.string(from: Date()), "current")
		XCTAssertTrue(cache.formatter(dateStyle: .full, timeStyle: .full) === replacement)
		XCTAssertEqual(count, 2)
	}

	func testDependencyProvidersCanResolveDeepChainsAndRegisterDuringResolution() {
		DependencyInjector.register([RegistryChainProvider()])
		let resolved = expectation(description: "Nested resolution completes")
		DispatchQueue.global().async {
			XCTAssertEqual(injected(RegistryLevel1.self).value, 5)
			XCTAssertEqual(injected(RegistryLeaf.self).value, 7)
			resolved.fulfill()
		}
		wait(for: [resolved], timeout: 5)
	}

	func testDependencyRegistrySupportsConcurrentReplacementAndLookup() {
		DependencyInjector.register([RegistryLeafProvider(0)])
		DispatchQueue.concurrentPerform(iterations: 1000) { index in
			if index.isMultiple(of: 2) { DependencyInjector.register([RegistryLeafProvider(index)]) }
			XCTAssertGreaterThanOrEqual(injected(RegistryLeaf.self).value, 0)
		}
	}

	func testImporterCancellationWaitsForTheActiveRowBeforeRollback() {
		let execution = ImporterExecution()
		let started = expectation(description: "Active row")
		let finished = expectation(description: "Worker exited")
		let release = DispatchSemaphore(value: 0)
		let group = DispatchGroup()
		var rowFinished = false
		var rollbacks = 0
		DispatchQueue.global().async(group: group) {
			do {
				try execution.execute(newImport: true, rollback: {
					XCTAssertTrue(rowFinished)
					rollbacks += 1
				}) {
					started.fulfill()
					release.wait()
					XCTAssertTrue(execution.isCancelled)
					rowFinished = true
				}
			} catch { XCTFail("Unexpected import error: \(error)") }
		}
		group.notify(queue: .main) { finished.fulfill() }
		wait(for: [started], timeout: 5)
		execution.cancel { XCTFail("Must not reset a transaction while its row is active") }
		release.signal()
		wait(for: [finished], timeout: 5)
		XCTAssertEqual(rollbacks, 1)
	}

	func testImporterFinalCommitCannotBeResetByALateCancellationAndCanRestart() throws {
		let execution = ImporterExecution()
		var rollbacks = 0
		try execution.execute(newImport: true, rollback: { rollbacks += 1 }) {
			try execution.commit {
				execution.cancel { XCTFail("An atomic final save must finish") }
				XCTAssertFalse(execution.isCancelled)
			}
		}
		XCTAssertEqual(rollbacks, 0)
		execution.cancel { rollbacks += 1 }
		XCTAssertTrue(execution.isCancelled)
		try execution.execute(newImport: true, rollback: { rollbacks += 1 }) {
			XCTAssertFalse(execution.isCancelled)
			// importData() delegates to resume() on the same worker.
			try execution.execute(rollback: { rollbacks += 1 }) {}
		}
		XCTAssertEqual(rollbacks, 1)
	}

	func testImporterRejectsAConcurrentRestartAndDrainsFailedWorkBeforeRetry() throws {
		let execution = ImporterExecution()
		let started = expectation(description: "Active import")
		let finished = expectation(description: "Failed worker exited")
		let release = DispatchSemaphore(value: 0)
		let group = DispatchGroup()
		var rollbacks = 0
		DispatchQueue.global().async(group: group) {
			do {
				try execution.execute(newImport: true, rollback: { rollbacks += 1 }) {
					started.fulfill()
					release.wait()
					throw NSError(domain: "Importer test", code: 1)
				}
				XCTFail("Expected the import failure")
			} catch {}
		}
		group.notify(queue: .main) { finished.fulfill() }
		wait(for: [started], timeout: 5)
		XCTAssertThrowsError(try execution.execute(newImport: true, rollback: {}) {
			XCTFail("A second worker must not mutate an active import")
		})
		release.signal()
		wait(for: [finished], timeout: 5)
		XCTAssertEqual(rollbacks, 1)
		try execution.execute(newImport: true, rollback: { rollbacks += 1 }) {}
		XCTAssertEqual(rollbacks, 1)
	}

	func testUIFixturesSurviveSQLiteReopenWithRelationshipsOrderAndPreciseDates() throws {
		let timestamp = Date(timeIntervalSince1970: 1_700_000_000.123456)
		let first = UITestFixtures.ActivityDefinition(name: "Café 🧠", autoNote: true,
			description: "Multiple\nlines, \"quoted\"", tags: ["restful", "shared"])
		let second = UITestFixtures.ActivityDefinition(name: "Second")
		let medication = UITestFixtures.Medication("Medication", frequency: ("12", "month"),
			startedOn: timestamp, dosage: "12 mg", note: "Line 1\nLine 2")
		let payload = UITestFixtures(activityDefinitions: [first, second],
			activities: [.init(first, start: timestamp, end: timestamp.addingTimeInterval(3600),
				note: "Activity note", tags: ["shared", "extra"])], medications: [medication],
			doses: [.init(medication, at: timestamp), .init(medication, at: timestamp.addingTimeInterval(60), dosage: "7 cL")],
			moods: [.init(5, "Private\nnote 🧠", timestamp: timestamp)])
		XCTAssertTrue(try UITestFixtureLoader.load(environment: [UITestFixtures.environmentKey: payload.encoded()], isUITesting: true))
		try reopen()
		let definitions = try container.viewContext.fetch(ActivityDefinition.fetchRequest()).sorted { $0.recordScreenIndex < $1.recordScreenIndex }
		XCTAssertEqual(definitions.map { $0.name }, [first.name, second.name])
		XCTAssertEqual(definitions.map { $0.recordScreenIndex }, [0, 1])
		XCTAssertEqual(definitions[0].activityDescription, first.description)
		XCTAssertTrue(definitions[0].autoNote)
		XCTAssertEqual(Set(definitions[0].tagsArray().map { $0.name }), Set(first.tags!))
		let activity = try XCTUnwrap(container.viewContext.fetch(Activity.fetchRequest()).first)
		XCTAssertEqual(activity.definition.objectID, definitions[0].objectID)
		XCTAssertEqual(activity.start.timeIntervalSince1970, timestamp.timeIntervalSince1970, accuracy: 0.000001)
		XCTAssertEqual(try XCTUnwrap(activity.end).timeIntervalSince(activity.start), 3600, accuracy: 0.000001)
		XCTAssertEqual(Set(activity.tagsArray().map { $0.name }), Set(["shared", "extra"]))
		XCTAssertEqual(activity.note, "Activity note")
		let storedMedication = try XCTUnwrap(container.viewContext.fetch(Medication.fetchRequest()).first)
		XCTAssertEqual(storedMedication.frequency?.description, "12 times per month")
		XCTAssertEqual(storedMedication.dosage?.description, medication.dosage)
		XCTAssertEqual(storedMedication.notes, medication.note)
		let doses = try container.viewContext.fetch(MedicationDose.fetchRequest()).sorted { $0.date < $1.date }
		XCTAssertEqual(doses.map { $0.medication.objectID }, [storedMedication.objectID, storedMedication.objectID])
		XCTAssertEqual(doses.map { $0.dosage?.description }, ["12 mg", "7 cL"])
		XCTAssertEqual(doses[0].date.timeIntervalSince1970, timestamp.timeIntervalSince1970, accuracy: 0.000001)
		let mood = try XCTUnwrap(container.viewContext.fetch(MoodImpl.fetchRequest()).first)
		XCTAssertEqual(mood.rating, 5)
		XCTAssertEqual(mood.note, "Private\nnote 🧠")
		XCTAssertEqual(mood.date.timeIntervalSince1970, timestamp.timeIntervalSince1970, accuracy: 0.000001)
		XCTAssertEqual(container.persistentStoreCoordinator.persistentStores.first?.type, NSSQLiteStoreType)
	}

	func testInvalidUIFixturesFailBeforeWritingStartingRecords() throws {
		let valid = UITestFixtures.ActivityDefinition(name: "Valid")
		let medication = UITestFixtures.Medication("Medication")
		let invalid = [
			UITestFixtures(activityDefinitions: [valid, .init(name: "VALID")]),
			UITestFixtures(activityDefinitions: [valid, .init(name: " ")]),
			UITestFixtures(activityDefinitions: [valid], activities: [.init(.init(name: "Missing"))]),
			UITestFixtures(activityDefinitions: [valid], doses: [.init(medication, at: Date())]),
			UITestFixtures(activityDefinitions: [valid], medications: [.init("Bad frequency", frequency: ("12", "invalid"))]),
			UITestFixtures(activityDefinitions: [valid], medications: [.init("Bad dosage", dosage: "invalid")]),
			UITestFixtures(activityDefinitions: [valid], activities: [.init(valid, start: Date(), end: .distantPast)]),
		]
		for payload in invalid {
			XCTAssertThrowsError(try UITestFixtureLoader.seed(payload))
			XCTAssertEqual(try container.viewContext.count(for: ActivityDefinition.fetchRequest()), 0)
			XCTAssertEqual(try container.viewContext.count(for: Medication.fetchRequest()), 0)
			XCTAssertEqual(try container.viewContext.count(for: Tag.fetchRequest()), 0)
		}
	}

	func testUIFixtureEnvironmentRequiresExplicitUITestMode() throws {
		_ = try mood(7)
		// Even invalid fixture input must be ignored outside the UI-test launch path.
		XCTAssertFalse(try UITestFixtureLoader.load(environment: [UITestFixtures.environmentKey: "invalid"], isUITesting: false))
		XCTAssertFalse(try UITestFixtureLoader.load(environment: [:], isUITesting: true))
		XCTAssertEqual(try container.viewContext.fetch(MoodImpl.fetchRequest()).map { $0.rating }, [7])
	}

	func testUIFixturesRefuseToAppendToAnExistingStore() throws {
		let first = UITestFixtures.ActivityDefinition(name: "Original")
		try UITestFixtureLoader.seed(UITestFixtures(activityDefinitions: [first]))
		XCTAssertThrowsError(try UITestFixtureLoader.seed(UITestFixtures(activityDefinitions: [.init(name: "Replacement")])))
		try reopen()
		XCTAssertEqual(try container.viewContext.fetch(ActivityDefinition.fetchRequest()).map { $0.name }, [first.name])
	}

	func testMalformedUIFixtureEnvironmentDoesNotPartiallyPopulateStore() throws {
		for text in ["invalid", "{}", "{\"activityDefinitions\":[{\"name\":\"Incomplete\"}]}"] {
			XCTAssertThrowsError(try UITestFixtureLoader.load(environment: [UITestFixtures.environmentKey: text], isUITesting: true))
			XCTAssertEqual(try container.viewContext.count(for: ActivityDefinition.fetchRequest()), 0)
		}
	}

	@MainActor
	func testActivityCellsRenderSeededCompletedAndRunningStatesInProcess() throws {
		let completed = UITestFixtures.ActivityDefinition(name: "Completed")
		let running = UITestFixtures.ActivityDefinition(name: "Running")
		let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
		try UITestFixtureLoader.seed(UITestFixtures(activityDefinitions: [completed, running], activities: [
			.init(completed, start: start, end: start.addingTimeInterval(3600)),
			.init(running, start: Date().addingTimeInterval(-60)),
		]))
		let definitions = try container.viewContext.fetch(ActivityDefinition.fetchRequest()).sorted { $0.recordScreenIndex < $1.recordScreenIndex }
		let cell = RecordActivityDefinitionTableViewCell()
		cell.nameLabel = UILabel()
		cell.mostRecentTimeLabel = UILabel()
		cell.totalDurationTodayLabel = UILabel()
		cell.currentInstanceDurationLabel = UILabel()
		cell.progressIndicator = UIActivityIndicatorView()
		cell.activityDefinition = definitions[0]
		XCTAssertEqual(cell.nameLabel.text, completed.name)
		XCTAssertEqual(cell.currentInstanceDurationLabel.text, "1:00:00")
		XCTAssertFalse(cell.running)
		XCTAssertTrue(cell.progressIndicator.isHidden)
		cell.activityDefinition = definitions[1]
		XCTAssertEqual(cell.nameLabel.text, running.name)
		XCTAssertTrue(cell.running)
		XCTAssertFalse(cell.progressIndicator.isHidden)
		XCTAssertFalse(cell.currentInstanceDurationLabel.text?.isEmpty ?? true)
		cell.prepareForReuse()
	}

	private func registerStore() throws {
		let context = container.viewContext
		let request = SettingsImpl.fetchRequest()
		let settings: SettingsImpl
		if let existing = try context.fetch(request).first { settings = existing }
		else {
			let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: SettingsImpl.entityName, in: context))
			settings = SettingsImpl(entity: entity, insertInto: context)
			try context.save()
		}
		DependencyInjector.register([CommonInjectionProvider(), BooleanAlgebraInjectionProvider(),
			SamplesInjectionProvider(), QueriesInjectionProvider(), AttributeRestrictionsInjectionProvider(),
			SavedQueryTestProvider(DatabaseImpl(container), settings)])
	}

	@MainActor
	func testActivityDurationTimerDoesNotRetainCell() throws {
		let definition = ActivityDefinition(context: container.viewContext)
		definition.name = "Timer lifecycle"
		definition.recordScreenIndex = 0
		try container.viewContext.save()
		let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
		window.rootViewController = UIViewController()
		window.isHidden = false
		defer { window.isHidden = true; window.rootViewController = nil }
		weak var weakCell: RecordActivityDefinitionTableViewCell?
		autoreleasepool {
			let cell = activityCell()
			cell.activityDefinition = definition
			XCTAssertEqual(cell.nameLabel.text, definition.name)
			window.rootViewController!.view.addSubview(cell)
			XCTAssertEqual(cell.durationRefreshTimer?.isValid, true)
			cell.removeFromSuperview()
			weakCell = cell
		}
		XCTAssertNil(weakCell)
	}

	@MainActor
	func testOffscreenActivityCellRendersWithoutStartingDurationPolling() throws {
		let definition = try lookupDefinition("Offscreen activity")
		try container.viewContext.save()
		let cell = activityCell()
		cell.activityDefinition = definition
		XCTAssertEqual(cell.nameLabel.text, definition.name)
		XCTAssertNil(cell.durationRefreshTimer)
	}

	@MainActor
	func testActivityDurationPollingStopsOnDetachAndRefreshesOnReattach() throws {
		let definition = try lookupDefinition("Duration lifecycle")
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let activity = try lookupActivity(definition, start: start, end: start.addingTimeInterval(3600))
		try container.viewContext.save()
		let cell = activityCell()
		cell.activityDefinition = definition
		XCTAssertEqual(cell.currentInstanceDurationLabel.text, "1:00:00")
		let window = activityWindow(containing: cell)
		defer { window.isHidden = true; window.rootViewController = nil }
		let timer = try XCTUnwrap(cell.durationRefreshTimer)
		XCTAssertTrue(timer.isValid)
		activity.end = start.addingTimeInterval(7200)
		try container.viewContext.save()
		timer.fire()
		XCTAssertEqual(cell.currentInstanceDurationLabel.text, "2:00:00")
		cell.removeFromSuperview()
		XCTAssertFalse(timer.isValid)
		XCTAssertNil(cell.durationRefreshTimer)
		activity.end = start.addingTimeInterval(10800)
		try container.viewContext.save()
		timer.fire()
		XCTAssertEqual(cell.currentInstanceDurationLabel.text, "2:00:00")
		window.rootViewController!.view.addSubview(cell)
		XCTAssertEqual(cell.currentInstanceDurationLabel.text, "3:00:00")
		XCTAssertEqual(cell.durationRefreshTimer?.isValid, true)
		XCTAssertFalse(cell.durationRefreshTimer === timer)
	}

	@MainActor
	func testActivityCellReuseClearsItsOldDefinitionAndRestartsForTheNewOne() throws {
		let first = try lookupDefinition("First activity")
		let second = try lookupDefinition("Second activity")
		try container.viewContext.save()
		let cell = activityCell()
		cell.activityDefinition = first
		let window = activityWindow(containing: cell)
		defer { window.isHidden = true; window.rootViewController = nil }
		let oldTimer = try XCTUnwrap(cell.durationRefreshTimer)
		cell.prepareForReuse()
		XCTAssertFalse(oldTimer.isValid)
		XCTAssertNil(cell.durationRefreshTimer)
		XCTAssertNil(cell.activityDefinition)
		XCTAssertNil(cell.nameLabel.text)
		XCTAssertNil(cell.currentInstanceDurationLabel.text)
		XCTAssertNil(cell.currentInstanceDurationLabel.accessibilityValue)
		XCTAssertFalse(cell.running)
		XCTAssertTrue(cell.progressIndicator.isHidden)
		cell.activityDefinition = second
		XCTAssertEqual(cell.nameLabel.text, second.name)
		XCTAssertEqual(cell.durationRefreshTimer?.isValid, true)
		XCTAssertFalse(cell.durationRefreshTimer === oldTimer)
	}

	@MainActor private func activityCell() -> RecordActivityDefinitionTableViewCell {
		let cell = RecordActivityDefinitionTableViewCell()
		cell.nameLabel = UILabel()
		cell.mostRecentTimeLabel = UILabel()
		cell.totalDurationTodayLabel = UILabel()
		cell.currentInstanceDurationLabel = UILabel()
		cell.progressIndicator = UIActivityIndicatorView()
		return cell
	}

	@MainActor private func activityWindow(containing cell: RecordActivityDefinitionTableViewCell) -> UIWindow {
		let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
		window.rootViewController = UIViewController()
		window.isHidden = false
		window.rootViewController!.view.addSubview(cell)
		return window
	}

	func testAutoIgnoreStrictThresholdIncludesFractionalSeconds() throws {
		let settings = injected(Settings.self)
		settings.setAutoIgnoreEnabled(true)
		settings.setAutoIgnoreSeconds(2)
		let definition = try lookupDefinition("Auto-ignore threshold")
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let dao = ActivityDAOImpl()
		let database = injected(Database.self)
		try container.viewContext.save()
		for seconds in [1.999999, 2.0, 2.000001] {
			// Create each fixture through the same transaction API as the app. A
			// direct view-context relationship edit can race the previous deletion's merge.
			let transaction = database.transaction()
			let created = try transaction.new(Activity.self)
			created.definition = try transaction.pull(savedObject: definition)
			created.start = start
			try transaction.commit()
			let activity = try database.pull(savedObject: created)
			let id = activity.objectID
			XCTAssertEqual(dao.autoIgnoreIfAppropriate(activity, end: start.addingTimeInterval(seconds)), seconds < 2)
			let persisted = try container.viewContext.fetch(Activity.fetchRequest()).contains { $0.objectID == id }
			XCTAssertEqual(persisted, seconds >= 2)
		}
	}

	func testDisabledAutoIgnoreAndZeroThresholdPreserveShortActivities() throws {
		let settings = injected(Settings.self)
		settings.setAutoIgnoreEnabled(false)
		settings.setAutoIgnoreSeconds(60)
		let definition = try lookupDefinition("Auto-ignore disabled")
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let activity = try lookupActivity(definition, start: start)
		try container.viewContext.save()
		let dao = ActivityDAOImpl()
		XCTAssertFalse(dao.autoIgnoreIfAppropriate(activity, end: start.addingTimeInterval(0.5)))
		settings.setAutoIgnoreEnabled(true)
		settings.setAutoIgnoreSeconds(0)
		XCTAssertFalse(dao.autoIgnoreIfAppropriate(activity, end: start.addingTimeInterval(0.5)))
		XCTAssertEqual(try container.viewContext.count(for: Activity.fetchRequest()), 1)
	}

	func testUIStoreResetBeforeOpeningKeepsFreshRealSQLitePersistence() throws {
		_ = try mood(3)
		let url = try XCTUnwrap(container.persistentStoreDescriptions.first?.url)
		let unrelated = directory.appendingPathComponent("unrelated.txt")
		try Data("Keep this file".utf8).write(to: unrelated)
		container.viewContext.reset()
		for store in container.persistentStoreCoordinator.persistentStores {
			try container.persistentStoreCoordinator.remove(store)
		}
		let replacement = NSPersistentContainer(name: "SavedQueryTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription(url: url)
		description.shouldAddStoreAsynchronously = false
		replacement.persistentStoreDescriptions = [description]
		try DatabaseImpl.resetPersistentStores(in: replacement)
		// A fresh installation and a second reset both have no existing store file.
		try DatabaseImpl.resetPersistentStores(in: replacement)
		XCTAssertEqual(try Data(contentsOf: unrelated), Data("Keep this file".utf8))
		var failure: Error?
		replacement.loadPersistentStores { _, error in failure = error }
		if let error = failure { throw error }
		container = replacement
		try registerStore()
		XCTAssertEqual(try container.viewContext.count(for: MoodImpl.fetchRequest()), 0)
		XCTAssertEqual(container.persistentStoreCoordinator.persistentStores.first?.type, NSSQLiteStoreType)
		_ = try mood(7)
		try reopen()
		XCTAssertEqual(try container.viewContext.fetch(MoodImpl.fetchRequest()).map { $0.rating }, [7])
	}

	private func reopen() throws {
		let url = try XCTUnwrap(container.persistentStoreDescriptions.first?.url)
		container.viewContext.reset()
		for store in container.persistentStoreCoordinator.persistentStores { try container.persistentStoreCoordinator.remove(store) }
		container = try open(Self.model, at: url)
		try registerStore()
	}

	@discardableResult private func mood(_ rating: Double) throws -> MoodImpl {
		let context = container.viewContext
		let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: MoodImpl.entityName, in: context))
		let mood = MoodImpl(entity: entity, insertInto: context)
		mood.setSource(.introspective)
		mood.date = Date(timeIntervalSince1970: 1_700_000_000)
		mood.minRating = 0; mood.maxRating = 7; mood.rating = rating
		try context.save()
		return mood
	}

	func testMostRecentTimeWindowUsesNewestSampleRegardlessOfInputOrder() throws {
		let older = try mood(1), newer = try mood(2)
		let nearOlder = try mood(3), nearNewer = try mood(4)
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		older.date = base
		newer.date = base.addingTimeInterval(3_600)
		nearOlder.date = older.date.addingTimeInterval(1)
		nearNewer.date = newer.date.addingTimeInterval(1)
		let matcher = WithinXCalendarUnitsSubQueryMatcher(numberOfTimeUnits: 2, timeUnit: .second, mostRecentOnly: true)
		for references in [[older, newer], [newer, older]] {
			let result = matcher.getSamples(from: [nearOlder, nearNewer], matching: references)
			XCTAssertEqual(result.map { $0.objectID }, [nearNewer.objectID])
		}
		matcher.mostRecentOnly = false
		XCTAssertEqual(matcher.getSamples(from: [nearOlder, nearNewer], matching: [newer, older]).map { $0.objectID },
			[nearOlder.objectID, nearNewer.objectID])
	}

	func testMostRecentTimeWindowKeepsBothBoundariesOfOneActivity() throws {
		let context = container.viewContext
		let definition = ActivityDefinition(context: context)
		definition.name = "Temporal query"
		definition.recordScreenIndex = 0
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let older = Activity(context: context)
		older.definition = definition; older.start = base; older.end = base.addingTimeInterval(5_000)
		let newer = Activity(context: context)
		newer.definition = definition
		newer.start = base.addingTimeInterval(4_000); newer.end = base.addingTimeInterval(4_100)
		let nearStart = try mood(1), nearEnd = try mood(2), nearOlderEnd = try mood(3)
		nearStart.date = newer.start.addingTimeInterval(-1)
		nearEnd.date = newer.end!.addingTimeInterval(1)
		nearOlderEnd.date = older.end!.addingTimeInterval(1)
		let matcher = WithinXCalendarUnitsSubQueryMatcher(numberOfTimeUnits: 2, timeUnit: .second, mostRecentOnly: true)
		let result = matcher.getSamples(from: [nearStart, nearEnd, nearOlderEnd], matching: [older, newer])
		XCTAssertEqual(result.map { $0.objectID }, [nearStart.objectID, nearEnd.objectID])
	}

	private func lookupDefinition(_ name: String, index: Int = 0) throws -> ActivityDefinition {
		let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: ActivityDefinition.entityName, in: container.viewContext))
		let definition = ActivityDefinition(entity: entity, insertInto: container.viewContext)
		definition.name = name
		definition.recordScreenIndex = Int16(index)
		return definition
	}

	private func lookupActivity(_ definition: ActivityDefinition, start: Date, end: Date? = nil) throws -> Activity {
		let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Activity.entityName, in: container.viewContext))
		let activity = Activity(entity: entity, insertInto: container.viewContext)
		activity.definition = definition
		activity.start = start
		activity.end = end
		return activity
	}

	private func recordLookupResults() -> ActivityLookupDatabase {
		let database = ActivityLookupDatabase(injected(Database.self))
		DependencyInjector.register([SavedQueryTestProvider(database, injected(Settings.self))])
		return database
	}

	private func recentRatingSamples(at timestamp: Date, note: String) throws -> [NSManagedObject] {
		let context = container.viewContext
		let mood = try exportFixtureObject(MoodImpl.self, in: context)
		let fatigue = try exportFixtureObject(FatigueImpl.self, in: context)
		let pain = try exportFixtureObject(PainImpl.self, in: context)
		mood.setSource(.introspective)
		let records: [NSManagedObject] = [mood, fatigue, pain]
		for record in records {
			record.setValue(timestamp, forKey: "timestamp")
			record.setValue(TimeZone.current.identifier, forKey: "timestampTimeZoneId")
			record.setValue(5.0, forKey: "rating")
			record.setValue(0.0, forKey: "minRating")
			record.setValue(10.0, forKey: "maxRating")
			record.setValue(note, forKey: "note")
		}
		return records
	}

	private func latestRatingSamples() throws -> [NSManagedObject?] {
		[try MoodDAOImpl().getMostRecentMood() as? NSManagedObject,
			try FatigueDAOImpl().getMostRecentFatigue() as? NSManagedObject,
			try PainDAOImpl().getMostRecentPain() as? NSManagedObject]
	}

	private func unboundedLatestRatingIDs() throws -> [NSManagedObjectID?] {
		try [MoodImpl.entityName, FatigueImpl.entityName, PainImpl.entityName].map { name in
			let request = NSFetchRequest<NSManagedObject>(entityName: name)
			request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
			return try injected(Database.self).query(request).first?.objectID
		}
	}

	func testLatestRatingLookupsReturnOneRowFromLargeShuffledSQLiteHistories() throws {
		let base = Date(timeIntervalSince1970: 1_700_000_000.123456)
		var latest: [NSManagedObject] = []
		for index in 0..<1_024 {
			let offset = (index * 73) % 1_024
			let records = try recentRatingSamples(at: base.addingTimeInterval(Double(offset * 60)), note: "Entry \(offset)")
			if offset == 1_023 { latest = records }
		}
		try container.viewContext.save()
		let expected = latest.map { $0.objectID.uriRepresentation() }
		latest.removeAll()
		try reopen()
		let database = recordLookupResults()
		let found = try latestRatingSamples()
		XCTAssertEqual(found.map { $0?.objectID.uriRepresentation() }, expected.map { Optional($0) })
		// The forwarding database records actual SQLite result sizes, not request flags.
		XCTAssertEqual(database.returnedCounts, [1, 1, 1])
	}

	func testLatestRatingLookupsReturnNilForEmptyStores() throws {
		let database = recordLookupResults()
		XCTAssertTrue(try latestRatingSamples().allSatisfy { $0 == nil })
		XCTAssertEqual(database.returnedCounts, [0, 0, 0])
	}

	func testLatestRatingLookupsPreserveRawFractionalOrderingAndBackdatedInsertion() throws {
		// Future entries retain their existing event-time ordering; the lookup
		// must neither substitute insertion order nor clamp the search to now.
		let base = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down) + 86_400)
		let earlier = try recentRatingSamples(at: base.addingTimeInterval(0.1), note: "Earlier fraction")
		let later = try recentRatingSamples(at: base.addingTimeInterval(0.9), note: "Later fraction")
		for record in earlier { record.setValue("Pacific/Kiritimati", forKey: "timestampTimeZoneId") }
		for record in later { record.setValue("Etc/GMT+12", forKey: "timestampTimeZoneId") }
		_ = try recentRatingSamples(at: base.addingTimeInterval(-86400), note: "Inserted last but backdated")
		try container.viewContext.save()
		let database = recordLookupResults()
		XCTAssertEqual(try latestRatingSamples().map { $0?.objectID }, later.map { Optional($0.objectID) })
		for record in later { container.viewContext.delete(record) }
		try container.viewContext.save()
		XCTAssertEqual(try latestRatingSamples().map { $0?.objectID }, earlier.map { Optional($0.objectID) })
		XCTAssertEqual(database.returnedCounts, [1, 1, 1, 1, 1, 1])
	}

	func testLatestRatingLookupsKeepPendingInsertionsVisible() throws {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		_ = try recentRatingSamples(at: base, note: "Persisted")
		try container.viewContext.save()
		let pending = try recentRatingSamples(at: base.addingTimeInterval(60), note: "Not yet saved")
		let found = try latestRatingSamples()
		XCTAssertEqual(found.map { $0?.objectID }, pending.map { Optional($0.objectID) })
		XCTAssertTrue(pending.allSatisfy { $0.isInserted })
		// Do not require a one-row count here: Core Data's handling of unsaved
		// objects and fetch limits differs from the fully persisted SQL fixture.
	}

	func testLatestRatingLookupsKeepPendingDeletionsVisible() throws {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let earlier = try recentRatingSamples(at: base, note: "Next newest")
		let latest = try recentRatingSamples(at: base.addingTimeInterval(60), note: "Pending deletion")
		try container.viewContext.save()
		for record in latest { container.viewContext.delete(record) }
		XCTAssertEqual(try latestRatingSamples().map { $0?.objectID }, earlier.map { Optional($0.objectID) })
		XCTAssertTrue(latest.allSatisfy { $0.isDeleted })
		XCTAssertTrue(container.viewContext.hasChanges, "A latest-record lookup must not save pending deletions")
	}

	func testLatestRatingLookupsMatchUnboundedQueriesForPendingDateChanges() throws {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		_ = try recentRatingSamples(at: base, note: "Persisted second-latest")
		let changing = try recentRatingSamples(at: base.addingTimeInterval(60), note: "Timestamp being edited")
		try container.viewContext.save()
		for record in changing { record.setValue(base.addingTimeInterval(-60), forKey: "timestamp") }
		let expected = try unboundedLatestRatingIDs()
		// Restore the same pending edit before comparing the optimized requests;
		// the database deliberately refreshes refetched objects on either path.
		for record in changing { record.setValue(base.addingTimeInterval(-60), forKey: "timestamp") }
		XCTAssertEqual(try latestRatingSamples().map { $0?.objectID }, expected)
	}

	func testLatestRatingLookupsDoNotIntroduceATimestampTieBreaker() throws {
		let at = Date(timeIntervalSince1970: 1_700_000_000.123456)
		let first = try recentRatingSamples(at: at, note: "First tied record")
		let second = try recentRatingSamples(at: at, note: "Second tied record")
		try container.viewContext.save()
		let database = recordLookupResults(), found = try latestRatingSamples()
		for index in found.indices {
			let objectID = try XCTUnwrap(found[index]).objectID
			XCTAssertTrue(Set([first[index].objectID, second[index].objectID]).contains(objectID))
		}
		XCTAssertEqual(database.returnedCounts, [1, 1, 1])
	}

	func testActivityLookupsReturnOneRowFromLargeUnsortedHistory() throws {
		let definition = try lookupDefinition("Résumé")
		let other = try lookupDefinition("Other", index: 1)
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		var latest: Activity?
		for number in 0..<1_024 {
			let offset = (number * 73) % 1_024 // Deliberately not insertion/date order.
			let start = base.addingTimeInterval(Double(offset * 60))
			let activity = try lookupActivity(definition, start: start,
				end: offset.isMultiple(of: 2) ? start.addingTimeInterval(30) : nil)
			if offset == 1_023 { latest = activity }
		}
		let otherStart = base.addingTimeInterval(6_000 * 60)
		let otherEnd = otherStart.addingTimeInterval(30)
		_ = try lookupActivity(other, start: otherStart, end: otherEnd)
		try container.viewContext.save()
		let latestID = try XCTUnwrap(latest).objectID
		let database = recordLookupResults()
		let dao = ActivityDAOImpl()
		XCTAssertEqual(try dao.getMostRecentActivityEndDate(), otherEnd)
		XCTAssertEqual(try dao.getMostRecentlyStartedActivity(for: definition)?.objectID, latestID)
		XCTAssertEqual(try dao.getMostRecentlyStartedIncompleteActivity(for: definition)?.objectID, latestID)
		XCTAssertTrue(try dao.hasUnfinishedActivity(definition))
		XCTAssertTrue(try dao.activityDefinitionWithNameExists("RESUME"))
		// This fails if a lookup materializes the full matching history again.
		XCTAssertEqual(database.returnedCounts, [1, 1, 1, 1, 1])
	}

	func testActivityLookupsPreserveEmptyAndCompletedOnlyResults() throws {
		let definition = try lookupDefinition("Empty")
		let other = try lookupDefinition("Unrelated", index: 1)
		try container.viewContext.save()
		let database = recordLookupResults()
		let dao = ActivityDAOImpl()
		XCTAssertNil(try dao.getMostRecentActivityEndDate())
		XCTAssertNil(try dao.getMostRecentlyStartedActivity(for: definition))
		XCTAssertNil(try dao.getMostRecentlyStartedIncompleteActivity(for: definition))
		XCTAssertFalse(try dao.hasUnfinishedActivity(definition))
		XCTAssertFalse(try dao.activityDefinitionWithNameExists("Missing"))
		XCTAssertEqual(database.returnedCounts, [0, 0, 0, 0, 0])
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		_ = try lookupActivity(definition, start: base, end: base.addingTimeInterval(60))
		_ = try lookupActivity(other, start: base)
		try container.viewContext.save()
		XCTAssertNil(try dao.getMostRecentlyStartedIncompleteActivity(for: definition))
		XCTAssertFalse(try dao.hasUnfinishedActivity(definition))
	}

	func testDefinitionExistenceRemainsCaseInsensitiveAndDuplicateLookupStillThrows() throws {
		_ = try lookupDefinition("Résumé")
		_ = try lookupDefinition("RESUME", index: 1)
		try container.viewContext.save()
		let database = recordLookupResults()
		let dao = ActivityDAOImpl()
		XCTAssertTrue(try dao.activityDefinitionWithNameExists("resume"))
		XCTAssertEqual(database.returnedCounts, [1])
		XCTAssertThrowsError(try dao.getDefinitionWith(name: "resume"))
		XCTAssertEqual(database.returnedCounts, [1, 2])
	}

	func testTimeWindowMatchesEveryReferenceRegardlessOfInputOrder() {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let old = Steps(1, base, base)
		let new = Steps(2, base.addingTimeInterval(100), base.addingTimeInterval(100))
		let queries = [Steps(3, base.addingTimeInterval(1), base.addingTimeInterval(1)),
			Steps(4, base.addingTimeInterval(101), base.addingTimeInterval(101))]
		let matcher = WithinXCalendarUnitsSubQueryMatcher(numberOfTimeUnits: 2, timeUnit: .second)
		for references: [Sample] in [[old, new], [new, old]] {
			XCTAssertEqual(matcher.getSamples(from: queries, matching: references).map { $0.steps }, [3, 4])
		}
	}

	func testTimeWindowChecksStartAndEndOfBothIntervalsIndependently() {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		func sample(_ id: Double, _ start: Double, _ end: Double) -> Steps {
			Steps(id, base.addingTimeInterval(start), base.addingTimeInterval(end))
		}
		let references = [sample(1, 100, 300), sample(2, 1_000, 1_200)]
		let queries = [sample(1, 99, 10_000), sample(2, 0, 301), sample(3, 500, 998),
			sample(4, 1_201, 5_000), sample(5, 110, 290), sample(6, 500, 900)]
		let matcher = WithinXCalendarUnitsSubQueryMatcher(numberOfTimeUnits: 2, timeUnit: .second)
		XCTAssertEqual(matcher.getSamples(from: queries, matching: references).map { $0.steps }, [1, 2, 3, 4])
	}

	func testTimeWindowIndexMatchesBruteForceEndpointDistances() {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let references = (0..<8).map { index -> Steps in
			let start = base.addingTimeInterval(Double((index * 17) % 23) * 90)
			return Steps(Double(index), start, start.addingTimeInterval(Double((index * 13) % 12) * 30))
		}
		let queries = (0..<21).map { index -> Steps in
			let start = base.addingTimeInterval(Double((index * 7) % 29) * 80 - 300)
			return Steps(Double(index), start, start.addingTimeInterval(Double((index * 11) % 17) * 50))
		}
		let calendar = CalendarUtilImpl()
		for mostRecentOnly in [false, true] {
			let active = mostRecentOnly ? [references.max { $0.start < $1.start }!] : references
			for unit: Calendar.Component in [.second, .minute, .hour] {
				for window in [0, 2, 10] {
					let matcher = WithinXCalendarUnitsSubQueryMatcher(numberOfTimeUnits: window, timeUnit: unit, mostRecentOnly: mostRecentOnly)
					let expected = queries.filter { query in
						active.contains { reference in query.dates().values.contains { from in
							reference.dates().values.contains { to in
								abs(try! calendar.distance(from: from, to: to, in: unit)) <= window
							}
						} }
					}.map { $0.steps }
					for order in [references, Array(references.reversed())] {
						XCTAssertEqual(matcher.getSamples(from: queries, matching: order).map { $0.steps }, expected,
							"\(unit) / \(window) / latest=\(mostRecentOnly)")
					}
				}
			}
		}
	}

	@MainActor
	func testTagCallbacksDoNotRetainEitherEditorCell() {
		let field = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		let definitionField = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		weak var weakCell: ActivityTagsTableViewCellImpl?
		weak var weakDefinitionCell: ActivityDefinitionTagsTableViewCell?
		autoreleasepool {
			let cell = ActivityTagsTableViewCellImpl()
			let definitionCell = ActivityDefinitionTagsTableViewCell()
			cell.tagsField = field
			definitionCell.tagsField = definitionField
			weakCell = cell; weakDefinitionCell = definitionCell
		}
		XCTAssertNil(weakCell)
		XCTAssertNil(weakDefinitionCell)
		XCTAssertNil(field.textDelegate)
		XCTAssertNil(definitionField.textDelegate)
		// Externally retained fields can safely deliver a late callback.
		field.onDidAddTag?(field, WSTag("late"))
		definitionField.onDidRemoveTag?(definitionField, WSTag("late"))
	}

	@MainActor
	func testWeakTagCallbacksStillApplyAdditionsAndRemovals() {
		let cell = ActivityTagsTableViewCellImpl()
		let definitionCell = ActivityDefinitionTagsTableViewCell()
		let field = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		let definitionField = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		cell.notificationToSendOnChange = Notification.Name("TagEditorTest")
		definitionCell.notificationToSendOnChange = Notification.Name("DefinitionTagEditorTest")
		cell.tagsField = field; definitionCell.tagsField = definitionField
		cell.tagNames = ["work"]; definitionCell.tagNames = ["work"]
		field.addTag("rest"); definitionField.addTag("rest")
		XCTAssertEqual(cell.tagNames, ["work", "rest"])
		XCTAssertEqual(definitionCell.tagNames, ["work", "rest"])
		field.removeTag(WSTag("work")); definitionField.removeTag(WSTag("work"))
		XCTAssertEqual(cell.tagNames, ["rest"])
		XCTAssertEqual(definitionCell.tagNames, ["rest"])
		XCTAssertEqual(field.textField.accessibilityValue, "rest")
		XCTAssertEqual(definitionField.textField.accessibilityValue, "rest")
	}

	@MainActor
	func testRetiredTagFieldsCannotUpdateReboundCells() {
		let cell = ActivityTagsTableViewCellImpl()
		let oldField = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		let newField = WSTagsField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
		cell.notificationToSendOnChange = Notification.Name("ReboundTagEditorTest")
		cell.tagsField = oldField
		cell.tagNames = []
		cell.tagsField = newField
		oldField.addTag("retired")
		XCTAssertTrue(cell.tagNames.isEmpty)
		XCTAssertNil(oldField.textDelegate)
		newField.addTag("current")
		XCTAssertEqual(cell.tagNames, ["current"])
	}

	func testGraphNumericSortResolvesKeysOnceAndPreservesRoundingTies() {
		let generator = XYGraphDataGenerator(log: Log())
		let values = Array((0..<512).reversed())
		var resolutions = 0
		let sorted = generator.sortValuesAsNumbers(values) { value in
			resolutions += 1
			return String(value)
		}
		XCTAssertEqual(sorted, Array(0..<512))
		XCTAssertEqual(resolutions, values.count)
		XCTAssertEqual(generator.sortValuesAsNumbers(["2.019", "1", "2.011"], by: { $0 }),
			["1", "2.019", "2.011"])
		XCTAssertTrue(generator.sortValuesAsNumbers([Int](), by: { String($0) }).isEmpty)
	}

	func testGraphDateSortResolvesKeysOnce() {
		let generator = XYGraphDataGenerator(log: Log())
		let calendar = injected(CalendarUtil.self)
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let dates = (0..<16).reversed().map { base.addingTimeInterval(Double($0) * 86_400) }
		var resolutions = 0
		let sorted = generator.sortValuesAsDates(dates) { date in
			resolutions += 1
			return calendar.string(for: date, inFormat: defaultDateFormat)
		}
		XCTAssertEqual(sorted, dates.sorted())
		XCTAssertEqual(resolutions, dates.count)
	}

	func testGraphWeekdaySortResolvesKeysOnceAndPreservesDuplicates() {
		let generator = XYGraphDataGenerator(log: Log())
		let days = [DayOfWeek.Saturday, .Tuesday, .Sunday, .Tuesday]
		var resolutions = 0
		let sorted = generator.sortValuesAsDaysOfWeek(days) { day in
			resolutions += 1
			return day.fullDayName
		}
		XCTAssertEqual(sorted, [.Sunday, .Tuesday, .Tuesday, .Saturday])
		XCTAssertEqual(resolutions, days.count)
	}

	func testGraphPointGroupsDeduplicateAcrossManySeriesInFirstSeenOrder() throws {
		let first = try mood(1), second = try mood(2)
		first.note = "zeta"; second.note = "alpha"
		let grouper = SplitByListElementSampleGrouper(attributes: [MoodImpl.note])
		let generator = SingleSampleTypeXYGraphDataGenerator(seriesGrouper: nil, pointGrouper: grouper,
			xAxis: nil, yAxis: [], usePointGroupValueForXAxis: true)
		let series: [(Any, [Sample])] = (0..<256).map { ($0, [first, second]) }
		let values = try XCTUnwrap(generator.getAllSortedXGroupValuesIfPointGrouped(seriesGroups: series))
		XCTAssertEqual(values.compactMap { $0 as? String }, ["zeta", "alpha"])
		XCTAssertTrue(try XCTUnwrap(generator.getAllSortedXGroupValuesIfPointGrouped(seriesGroups: [])).isEmpty)
	}

	func testGraphPointGroupsPreserveNumericOrderingAndMissingGrouperBehavior() throws {
		let first = try mood(1), second = try mood(2)
		first.note = "10"; second.note = "2"
		let grouper = SplitByListElementSampleGrouper(attributes: [MoodImpl.note])
		let generator = SingleSampleTypeXYGraphDataGenerator(seriesGrouper: nil, pointGrouper: grouper,
			xAxis: nil, yAxis: [], usePointGroupValueForXAxis: true)
		let values = try XCTUnwrap(generator.getAllSortedXGroupValuesIfPointGrouped(seriesGroups: [("a", [first, second]), ("b", [second])]))
		XCTAssertEqual(values.compactMap { $0 as? String }, ["2", "10"])
		let ungrouped = SingleSampleTypeXYGraphDataGenerator(seriesGrouper: nil, pointGrouper: nil,
			xAxis: nil, yAxis: [], usePointGroupValueForXAxis: false)
		XCTAssertNil(try ungrouped.getAllSortedXGroupValuesIfPointGrouped(seriesGroups: [("a", [first])]))
	}

	func testGraphPointGroupsPropagateGroupingErrors() throws {
		let sample = try mood(1)
		let grouper = SplitByListElementSampleGrouper(attributes: [])
		let generator = SingleSampleTypeXYGraphDataGenerator(seriesGrouper: nil, pointGrouper: grouper,
			xAxis: nil, yAxis: [], usePointGroupValueForXAxis: true)
		XCTAssertThrowsError(try generator.getAllSortedXGroupValuesIfPointGrouped(seriesGroups: [("a", [sample])]))
	}

	func testTagGroupingPreservesFirstSeenOrderCaseAndDuplicateMembership() throws {
		let context = container.viewContext
		func tag(_ name: String) -> Tag {
			let tag = Tag(context: context)
			tag.name = name
			return tag
		}
		func activity(_ tag: Tag, inherited: Bool = false) -> Activity {
			let definition = ActivityDefinition(context: context)
			definition.name = "Fixture"
			definition.tags = inherited ? NSSet(object: tag) : NSSet()
			let activity = Activity(context: context)
			activity.definition = definition
			activity.tags = NSSet(object: tag)
			return activity
		}
		let focus = tag("Focus")
		let other = tag("other")
		let lower = tag("focus")
		let first = activity(focus, inherited: true)
		let second = activity(other)
		let third = activity(lower)
		let fourth = activity(focus)
		let grouper = PerTagSampleGrouper(attributes: [Activity.tagsAttribute])
		let groups = try grouper.group(samples: [first, second, third, fourth])
		XCTAssertEqual(groups.compactMap { $0.0 as? String }, ["Focus", "other", "focus"])
		// Direct and inherited occurrences both contributed before this optimization.
		XCTAssertEqual(groups[0].1.map { ($0 as! Activity).objectID },
			[first.objectID, first.objectID, fourth.objectID])
		XCTAssertEqual(groups[1].1.map { ($0 as! Activity).objectID }, [second.objectID])
		XCTAssertEqual(groups[2].1.map { ($0 as! Activity).objectID }, [third.objectID])
	}

	func testTagGroupingHandlesManyDistinctAndRepeatedNames() throws {
		let context = container.viewContext
		let definition = ActivityDefinition(context: context)
		definition.name = "Fixture"
		definition.tags = NSSet()
		var samples = [Sample]()
		for index in 0..<512 {
			let tag = Tag(context: context)
			tag.name = "tag-\(index)"
			let activity = Activity(context: context)
			activity.definition = definition
			activity.tags = NSSet(object: tag)
			samples.append(activity)
		}
		let grouper = PerTagSampleGrouper(attributes: [Activity.tagsAttribute])
		let groups = try grouper.group(samples: samples + samples)
		XCTAssertEqual(groups.compactMap { $0.0 as? String }, (0..<512).map { "tag-\($0)" })
		XCTAssertTrue(groups.allSatisfy { $0.1.count == 2 })
		XCTAssertTrue(try grouper.group(samples: []).isEmpty)
	}

	@MainActor private func loadChart(_ controller: BasicXYChartViewControllerImpl) {
		controller.chartType = .line
		controller.pleaseBePatientLabel = UILabel()
		controller.activityIndicator = UIActivityIndicatorView()
		controller.activityIndicator.startAnimating() // Match the storyboard loading state.
		controller.chartViewOutline = UIView(frame: CGRect(x: 10, y: 20, width: 300, height: 200))
		controller.loadViewIfNeeded()
	}

	@MainActor
	func testChartDataCanArriveBeforeTheViewLoads() {
		let controller = BasicXYChartViewControllerImpl()
		controller.dataSeries = []
		XCTAssertFalse(controller.isViewLoaded)
		loadChart(controller)
		XCTAssertTrue(controller.activityIndicator.isHidden)
		XCTAssertTrue(controller.pleaseBePatientLabel.isHidden)
		XCTAssertEqual(controller.view.subviews.filter { $0.accessibilityIdentifier == "xy chart" }.count, 1)
	}

	@MainActor
	func testChartDataArrivingDuringSetupWaitsUntilSetupFinishes() {
		let controller = BasicXYChartViewControllerImpl()
		controller.chartType = .line
		controller.pleaseBePatientLabel = UILabel()
		controller.activityIndicator = UIActivityIndicatorView()
		controller.activityIndicator.startAnimating() // Match the storyboard loading state.
		controller.chartViewOutline = UIView(frame: CGRect(x: 10, y: 20, width: 300, height: 200))
		let root = ChartInsertionProbeView()
		var insertions = 0
		root.onChartInsertion = { [weak controller] in
			guard let controller = controller else { XCTFail("Controller released during setup"); return }
			insertions += 1
			controller.dataSeries = []
			// The chart exists, but frame/outlet configuration is still in progress.
			XCTAssertFalse(controller.activityIndicator.isHidden)
			XCTAssertFalse(controller.pleaseBePatientLabel.isHidden)
		}
		controller.view = root
		if insertions == 0 { controller.viewDidLoad() }
		XCTAssertEqual(insertions, 1)
		XCTAssertTrue(controller.activityIndicator.isHidden)
		XCTAssertTrue(controller.pleaseBePatientLabel.isHidden)
	}

	@MainActor
	func testChartRepeatedLayoutsReuseOneChartView() throws {
		let controller = BasicXYChartViewControllerImpl()
		loadChart(controller)
		let original = try XCTUnwrap(controller.view.subviews.first { $0.accessibilityIdentifier == "xy chart" })
		for _ in 0..<50 { controller.viewDidLayoutSubviews() }
		let charts = controller.view.subviews.filter { $0.accessibilityIdentifier == "xy chart" }
		XCTAssertEqual(charts.count, 1)
		XCTAssertTrue(charts.first === original)
		XCTAssertFalse(controller.activityIndicator.isHidden)
	}

	@MainActor
	func testChartResizeUpdatesExistingViewAndControllerCanBeReleased() throws {
		weak var released: BasicXYChartViewControllerImpl?
		try autoreleasepool {
			let controller = BasicXYChartViewControllerImpl()
			released = controller
			loadChart(controller)
			let chart = try XCTUnwrap(controller.view.subviews.first { $0.accessibilityIdentifier == "xy chart" })
			let frame = CGRect(x: 30, y: 40, width: 500, height: 350)
			controller.chartViewOutline.frame = frame
			controller.viewDidLayoutSubviews()
			XCTAssertEqual(chart.frame, frame)
		}
		XCTAssertNil(released)
	}

	func testExportBufferPreservesOrderAcrossPauseAndResume() throws {
		let exporter = BaseExporter(dataTypePluralName: "Probes", url: directory.appendingPathComponent("export.csv"))
		let stream = OutputStream.toMemory()
		let csv = try CSVWriter(stream: stream, delimiter: ",", newline: .lf)
		var written = [Int]()
		var objects: [Exportable] = (0..<6).map { ExportBufferProbe($0, write: { written.append($0) }) }
		var headerWritten = false
		exporter.pauseOnRecord = 2
		try exporter.export(objects: &objects, using: csv, headerWritten: &headerWritten)
		XCTAssertEqual(written, [0, 1])
		XCTAssertEqual(objects.map { ($0 as! ExportBufferProbe).value }, [2, 3, 4, 5])
		XCTAssertEqual(exporter.recordsCompleted, 2)
		XCTAssertTrue(exporter.isPaused)
		exporter.isPaused = false
		try exporter.export(objects: &objects, using: csv, headerWritten: &headerWritten)
		XCTAssertEqual(written, Array(0..<6))
		XCTAssertTrue(objects.isEmpty)
		XCTAssertEqual(exporter.recordsCompleted, 6)
		let bytes = try XCTUnwrap(stream.property(forKey: .dataWrittenToMemoryStreamKey) as? Data)
		XCTAssertEqual(String(data: bytes, encoding: .utf8), "value\n0\n1\n2\n3\n4\n5")
	}

	func testExportBufferRestoresRemainingOrderAfterFailure() throws {
		let exporter = BaseExporter(dataTypePluralName: "Probes", url: directory.appendingPathComponent("export.csv"))
		let csv = try CSVWriter(stream: OutputStream.toMemory())
		var written = [Int]()
		var objects: [Exportable] = (0..<5).map { ExportBufferProbe($0, write: { value in
			if value == 2 { throw NSError(domain: "ExportBufferProbe", code: 1) }
			written.append(value)
		}) }
		var headerWritten = false
		XCTAssertThrowsError(try exporter.export(objects: &objects, using: csv, headerWritten: &headerWritten))
		XCTAssertEqual(written, [0, 1])
		// Match the previous behavior: the failed object was already removed.
		XCTAssertEqual(objects.map { ($0 as! ExportBufferProbe).value }, [3, 4])
		XCTAssertEqual(exporter.recordsCompleted, 2)
		try exporter.export(objects: &objects, using: csv, headerWritten: &headerWritten)
		XCTAssertEqual(written, [0, 1, 3, 4])
		XCTAssertTrue(objects.isEmpty)
	}

	func testExportBufferReleasesProcessedRowsAndStopsOnCancellation() throws {
		let exporter = BaseExporter(dataTypePluralName: "Probes", url: directory.appendingPathComponent("export.csv"))
		let csv = try CSVWriter(stream: OutputStream.toMemory())
		var released = 0
		var written = [Int]()
		var objects: [Exportable] = (0..<256).map { ExportBufferProbe($0, write: { value in
			// Every earlier row should have been released before this row starts.
			XCTAssertEqual(released, value)
			written.append(value)
			if value == 127 { exporter.isCancelled = true }
		}, released: { released += 1 }) }
		var headerWritten = false
		try exporter.export(objects: &objects, using: csv, headerWritten: &headerWritten)
		XCTAssertEqual(written, Array(0..<128))
		XCTAssertEqual(released, 128)
		XCTAssertEqual(objects.map { ($0 as! ExportBufferProbe).value }, Array(128..<256))
		XCTAssertEqual(exporter.recordsCompleted, 128)
	}

	func testSampleDateFilteringPreservesStrictBoundsAndInputOrder() throws {
		let first = try mood(1), second = try mood(2), third = try mood(3)
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		first.date = base; second.date = base.addingTimeInterval(60); third.date = base.addingTimeInterval(120)
		let samples = [third, first, second]
		let util = SampleUtilImpl()
		XCTAssertEqual(util.getOnly(samples: samples, from: nil, to: nil).map { $0.objectID }, samples.map { $0.objectID })
		XCTAssertEqual(util.getOnly(samples: samples, from: first.date, to: third.date).map { $0.objectID }, [second.objectID])
		XCTAssertEqual(util.getOnly(samples: samples, from: first.date, to: nil).map { $0.objectID }, [third.objectID, second.objectID])
		XCTAssertEqual(util.getOnly(samples: samples, from: nil, to: third.date).map { $0.objectID }, [first.objectID, second.objectID])
		XCTAssertTrue(util.getOnly(samples: samples, from: third.date, to: first.date).isEmpty)
		XCTAssertTrue(util.getOnly(samples: [MoodImpl](), from: base, to: base).isEmpty)
	}

	func testSampleDateFilteringUsesActivityEndWhenPresent() throws {
		let context = container.viewContext
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let ended = Activity(context: context)
		ended.start = base.addingTimeInterval(10)
		ended.end = base.addingTimeInterval(90)
		let ongoing = Activity(context: context)
		ongoing.start = base.addingTimeInterval(20)
		let boundary = Activity(context: context)
		boundary.start = base.addingTimeInterval(30)
		boundary.end = base.addingTimeInterval(60)
		let samples = [ended, ongoing, boundary]
		let util = SampleUtilImpl()
		XCTAssertEqual(util.getOnly(samples: samples, from: base, to: base.addingTimeInterval(60)).map { $0.objectID }, [ongoing.objectID])
		XCTAssertEqual(util.getOnly(samples: samples, from: nil, to: base.addingTimeInterval(61)).map { $0.objectID }, [ongoing.objectID, boundary.objectID])
	}

	func testNestedQueryAndBooleanGroupsSurviveDiskReopen() throws {
		let query = injected(QueryFactory.self).moodQuery()
		query.expression = AndExpression(
			GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 3),
			BooleanExpressionGroup(NotExpression(LessThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 1))))
		query.mostRecentEntryOnly = true
		let child = injected(QueryFactory.self).activityQuery()
		let grandchild = injected(QueryFactory.self).fatigueQuery()
		child.mostRecentEntryOnly = true
		child.subQuery = (SameEndDatesSubQueryMatcher(), grandchild)
		query.subQuery = (WithinXCalendarUnitsBeforeSubQueryMatcher(numberOfTimeUnits: 2, timeUnit: .day, mostRecentOnly: true), child)
		try dao.save(query, name: "Nested")
		try reopen()
		let stored = try XCTUnwrap(dao.getQueryWith(name: "Nested"))
		XCTAssertTrue(query.equalTo(try stored.convert()))
		XCTAssertEqual(try dao.getAllQueries().count, 1, "Subqueries must not appear as separate saved queries")
	}

	func testRestoredQueryRunsAgainstRecordedMoods() throws {
		try mood(2); try mood(6)
		let query = injected(QueryFactory.self).moodQuery()
		query.expression = GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 4)
		try dao.save(query, name: "Higher moods")
		try reopen()
		let restored = try XCTUnwrap(dao.getQueryWith(name: "Higher moods")).convert()
		var completed = false
		restored.runQuery { result, error in
			XCTAssertNil(error)
			XCTAssertEqual(result?.samples.count, 1)
			XCTAssertEqual((result?.samples.first as? MoodImpl)?.rating, 6)
			completed = true
		}
		XCTAssertTrue(completed)
	}

	func testNamesRenameAndCascadeDeletePreserveRecordedData() throws {
		try mood(5)
		let query = injected(QueryFactory.self).moodQuery()
		query.expression = NotExpression(LessThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 1))
		XCTAssertThrowsError(try dao.save(query, name: " \n "))
		try dao.save(query, name: "  Résumé  ")
		XCTAssertThrowsError(try dao.save(query, name: "RESUME"))
		let stored = try XCTUnwrap(dao.getQueryWith(name: "resume"))
		try dao.rename(stored, to: "Evening")
		XCTAssertNil(try dao.getQueryWith(name: "resume"))
		let renamed = try XCTUnwrap(dao.getQueryWith(name: "evening"))
		try dao.delete(renamed)
		XCTAssertTrue(try dao.getAllQueries().isEmpty)
		XCTAssertEqual(try container.viewContext.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "BooleanExpression")), 0)
		XCTAssertEqual(try injected(Database.self).count(MoodImpl.self), 1)
	}

	func testUpdatingSavedQueryIsAtomicAndClearsRemovedRestrictionsAndSubqueries() throws {
		let original = injected(QueryFactory.self).moodQuery()
		original.expression = GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 3)
		original.subQuery = (SameDatesSubQueryMatcher(), injected(QueryFactory.self).activityQuery())
		original.mostRecentEntryOnly = true
		try dao.save(original, name: "Editable")
		let saved = try XCTUnwrap(dao.getQueryWith(name: "Editable"))
		let id = saved.objectID
		let replacement = injected(QueryFactory.self).moodQuery()
		try dao.update(saved, with: replacement)
		let updated = try XCTUnwrap(dao.getQueryWith(name: "Editable"))
		XCTAssertEqual(updated.objectID, id)
		XCTAssertTrue(replacement.equalTo(try updated.convert()))
		XCTAssertEqual(try container.viewContext.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "Query")), 1)
		XCTAssertEqual(try container.viewContext.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "BooleanExpression")), 0)
		original.subQuery = (SameDatesSubQueryMatcher(), original)
		XCTAssertThrowsError(try dao.update(updated, with: original))
		original.subQuery = nil
		try reopen()
		XCTAssertTrue(replacement.equalTo(try XCTUnwrap(dao.getQueryWith(name: "Editable")).convert()))
	}

	func testAllDataTypesCanSaveWithoutRestrictions() throws {
		let samples = injected(SampleFactory.self)
		for (index, type) in samples.allTypes().enumerated() {
			let query = try injected(QueryFactory.self).queryFor(type)
			try dao.save(query, name: "Type \(index)")
			let loaded = try XCTUnwrap(dao.getQueryWith(name: "Type \(index)")).convert()
			XCTAssertTrue(query.equalTo(loaded))
		}
		XCTAssertEqual(try dao.getAllQueries().count, samples.allTypes().count)
	}

	func testEditorPartsPreserveNotAndMixedOperatorPrecedence() throws {
		let expression = NotExpression(OrExpression(
			GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 3),
			LessThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 1)))
		let originalParts = try expression.partsForEditing()
		let restored = try injected(BooleanExpressionParser.self).parse(originalParts)
		XCTAssertEqual(originalParts.map { String(describing: $0.type) },
			try restored.partsForEditing().map { String(describing: $0.type) })
		for rating in [0.0, 2.0, 6.0] {
			let sample = try mood(rating)
			XCTAssertEqual(try expression.evaluate([.sample: sample]), try restored.evaluate([.sample: sample]))
		}
	}

	func testEditorRoundTripKeepsRootRowsAndExplicitGroups() throws {
		let expression = AndExpression(
			GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 1),
			LessThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 5))
		let parts = try expression.partsForEditing()
		XCTAssertEqual(parts.map { String(describing: $0.type) }, ["expression", "and", "expression"])
		let parsed = try injected(BooleanExpressionParser.self).parse(parts)
		XCTAssertEqual(try parsed.partsForEditing().map { String(describing: $0.type) },
			parts.map { String(describing: $0.type) })
		let grouped = try BooleanExpressionGroup(expression).partsForEditing()
		XCTAssertEqual(grouped.count, 5)
		XCTAssertEqual(String(describing: grouped.first!.type), "groupStart")
		XCTAssertEqual(String(describing: grouped.last!.type), "groupEnd")
	}

	func testEditorRootWithoutExtraRowsPreservesNestedMixedOperators() throws {
		let a = GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 1)
		let b = LessThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 5)
		let c = EqualToDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 6)
		let expressions: [BooleanExpression] = [AndExpression(a, OrExpression(b, c)), OrExpression(AndExpression(a, b), c)]
		for expression in expressions {
			let parts = try expression.partsForEditing()
			let parsed = try injected(BooleanExpressionParser.self).parse(parts)
			XCTAssertEqual(try parsed.partsForEditing().map { String(describing: $0.type) },
				parts.map { String(describing: $0.type) })
			for rating in [0.0, 2.0, 5.0, 6.0] {
				let sample = try mood(rating)
				XCTAssertEqual(try expression.evaluate([.sample: sample]), try parsed.evaluate([.sample: sample]))
			}
		}
	}

	func testStoredExpressionEntitiesInstantiateTheirDeclaredClasses() throws {
		let context = container.viewContext
		for entity in Self.model.entities where entity.superentity?.name == "BooleanExpression" && !entity.isAbstract {
			let name = try XCTUnwrap(entity.name)
			let object = NSEntityDescription.insertNewObject(forEntityName: name, into: context)
			XCTAssertTrue(object is StoredBooleanExpression, "Wrong managed class for \(name)")
		}
		context.rollback()
	}

	func testNextAndPreviousDatesResolveEveryRequestedWeekday() throws {
		let calendar = Calendar(identifier: .gregorian)
		let base = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 6, day: 2, hour: 12)))
		let utility = CalendarUtilImpl()
		for weekday in DayOfWeek.allDays {
			let next = base.next(weekday), previous = base.previous(weekday)
			XCTAssertEqual(utility.dayOfWeek(forDate: next), weekday)
			XCTAssertEqual(utility.dayOfWeek(forDate: previous), weekday)
			XCTAssertGreaterThan(next, base)
			XCTAssertLessThan(previous, base)
			XCTAssertLessThan(next.timeIntervalSince(base), 8 * 24 * 3600)
			XCTAssertLessThan(base.timeIntervalSince(previous), 8 * 24 * 3600)
		}
	}

	func testSingleWeekdayChecksAgreeWithDayListsForEveryWeekday() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		let sunday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 6, day: 2, hour: 12)))
		let utility = CalendarUtilImpl()
		for (offset, expected) in DayOfWeek.allDays.enumerated() {
			let date = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: sunday))
			XCTAssertEqual(utility.dayOfWeek(forDate: date), expected)
			for candidate in DayOfWeek.allDays {
				XCTAssertEqual(utility.date(date, isOnA: candidate), candidate == expected)
				XCTAssertEqual(utility.date(date, isOnA: candidate), utility.date(date, isOnOneOf: [candidate]))
			}
		}
	}

	func testDateTimeDurationAndDosageConditionsSurviveDiskReopen() throws {
		let time = TimeOfDay()
		time.hour = 12; time.minute = 34; time.second = 56
		let dateAttribute = MoodImpl.defaultIndependentAttribute
		let expressions: [BooleanExpression] = [
			OnDateAttributeRestriction(restrictedAttribute: dateAttribute, date: Date(timeIntervalSince1970: 1_700_000_000)),
			BeforeTimeOfDayAttributeRestriction(restrictedAttribute: dateAttribute, timeOfDay: time),
			OnDayOfWeekAttributeRestriction(restrictedAttribute: dateAttribute, daysOfWeek: [DayOfWeek.Monday, DayOfWeek.Friday]),
			InThePastXTimeUnitsDateAttributeRestriction(restrictedAttribute: dateAttribute, 7, .day),
			InCurrentTimeUnitDateAttributeRestriction(restrictedAttribute: dateAttribute, .month),
		]
		var originals: [Query] = []
		for (index, expression) in expressions.enumerated() {
			let query = injected(QueryFactory.self).moodQuery()
			query.expression = expression
			originals.append(query)
			try dao.save(query, name: "Typed \(index)")
		}
		let activity = injected(QueryFactory.self).activityQuery()
		activity.expression = EqualToDurationAttributeRestriction(restrictedAttribute: Activity.durationAttribute, value: TimeDuration(5400))
		try dao.save(activity, name: "Duration")
		let dosage = injected(QueryFactory.self).medicationDoseQuery()
		dosage.expression = EqualToDosageAttributeRestriction(restrictedAttribute: MedicationDose.dosage, value: Dosage(2.5, "mg"))
		try dao.save(dosage, name: "Dosage")
		try reopen()
		for (index, query) in originals.enumerated() {
			XCTAssertTrue(query.equalTo(try XCTUnwrap(dao.getQueryWith(name: "Typed \(index)")).convert()))
		}
		XCTAssertTrue(activity.equalTo(try XCTUnwrap(dao.getQueryWith(name: "Duration")).convert()))
		XCTAssertTrue(dosage.equalTo(try XCTUnwrap(dao.getQueryWith(name: "Dosage")).convert()))
	}

	private func fixtureValue(for attribute: Attribute, tag: Tag) throws -> Any {
		if attribute is TagsAttribute { return [tag] }
		if attribute is DaysOfWeekAttribute { return Set([DayOfWeek.Monday, DayOfWeek.Friday]) }
		if let choice = attribute as? SelectOneAttribute { return try XCTUnwrap(choice.possibleValues.first) }
		let type = attribute.valueType
		if type == String.self { return "fixture" }
		if type == Double.self { return 2.5 }
		if type == Int.self { return 3 }
		if type == Bool.self { return true }
		if type == Date.self { return Date(timeIntervalSince1970: 1_700_000_000) }
		if type == TimeDuration.self { return TimeDuration(5400) }
		if type == Dosage.self { return Dosage(2.5, "mg") }
		if type == Frequency.self { return try XCTUnwrap(Frequency("2 per day")) }
		if type == TimeOfDay.self { let time = TimeOfDay(); time.hour = 12; time.minute = 34; return time }
		if type == Tag.self { return tag }
		if type == [Tag].self || type == Set<Tag>.self { return [tag] }
		throw NSError(domain: "Missing fixture for \(type)", code: 1)
	}

	func testBuilderRestrictionFamiliesRoundTripThroughDisk() throws {
		let createdTag = try injected(TagDAO.self).getOrCreateTag(named: "fixture;tag")
		// The builder selects tags fetched into the view context, not DAO transaction objects.
		let tag = try injected(Database.self).pull(savedObject: createdTag)
		let factory = injected(AttributeRestrictionFactory.self)
		var cases: [(name: String, label: String, query: Query, tagDescription: String?)] = []
		var failures: [String] = []
		var attempted = 0
		for sampleType in injected(SampleFactory.self).allTypes() {
			for attribute in sampleType.attributes {
				for type in factory.typesFor(attribute) {
					attempted += 1
					let label = "\(sampleType.name) / \(attribute.name) / \(type)"
					do {
						let restriction = factory.initialize(type: type, forAttribute: attribute)
						for valueAttribute in restriction.attributes {
							try restriction.set(attribute: valueAttribute, to: fixtureValue(for: valueAttribute, tag: tag))
						}
						guard restriction.isValid() else { throw NSError(domain: "Invalid configured restriction", code: 1) }
						let query = try injected(QueryFactory.self).queryFor(sampleType)
						query.expression = restriction
						let name = "Family \(attempted)"
						let usesTags = attribute is TagAttribute || attribute is TagsAttribute
						cases.append((name, label, query, usesTags ? restriction.description : nil))
					} catch {
						failures.append("\(label): \(error)")
						container.viewContext.rollback()
					}
				}
			}
		}
		if failures.isEmpty { XCTAssertEqual(cases.count, attempted, "Every configured family must be persisted") }
		// Exercise the same serializer and validation as DAO.save. Bounded batches
		// amortize disk commits without retaining every inserted graph at once.
		// Dedicated DAO tests cover individual saves, name validation, and transaction failures.
		let batchSize = 256
		for start in stride(from: 0, to: cases.count, by: batchSize) {
			let transaction = try injected(Database.self).viewContextTransaction(for: StoredQuery.self, sortedBy: "name")
			defer { transaction.reset() }
			for item in cases[start ..< min(start + batchSize, cases.count)] {
				do {
					_ = try item.query.stored(withName: item.name, using: transaction)
				} catch {
					XCTFail("\(item.name) / \(item.label) failed saving: \(error)")
					throw error
				}
			}
			try transaction.commit()
		}
		try reopen()
		// Fetch once: looking up each family by name repeatedly scans the growing fixture store.
		let savedQueries = try dao.getAllQueries()
		let savedQueriesByName = Dictionary(savedQueries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
		XCTAssertEqual(savedQueries.count, cases.count)
		XCTAssertEqual(savedQueriesByName.count, cases.count, "Every family must have a distinct saved name")
		for item in cases {
			do {
				let restored = try XCTUnwrap(savedQueriesByName[item.name], item.name).convert()
				if let text = item.tagDescription { XCTAssertEqual(restored.expression?.description, text, item.name) }
				else { XCTAssertTrue(item.query.equalTo(restored), item.name) }
			} catch { failures.append("\(item.name) failed after reopening: \(error)") }
		}
		XCTAssertGreaterThan(attempted, 30)
		XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
	}

	func testEveryMatcherKindRetainsItsOptions() throws {
		for (index, type) in SubQueryMatcherFactoryImpl.allMatcherTypes.enumerated() {
			var matcher = type.init()
			matcher.mostRecentOnly = true
			let query = injected(QueryFactory.self).moodQuery()
			query.subQuery = (matcher, injected(QueryFactory.self).activityQuery())
			try dao.save(query, name: "Matcher \(index)")
			let restored = try XCTUnwrap(dao.getQueryWith(name: "Matcher \(index)")).convert()
			XCTAssertTrue(query.equalTo(restored))
		}
	}

	func testTagIdentityAndActivityDefinitionSemanticsSurviveRenameAndReopen() throws {
		let tag = try injected(TagDAO.self).getOrCreateTag(named: "work;focus")
		let other = try injected(TagDAO.self).getOrCreateTag(named: "other")
		let query = injected(QueryFactory.self).activityQuery()
		query.expression = ActivityHasOneOfTagAttributeRestriction(tags: [tag, other], restrictedAttribute: Activity.tagsAttribute)
		try dao.save(query, name: "Tagged activities")
		let editable = try container.viewContext.existingObject(with: tag.objectID) as! Tag
		editable.name = "Renamed"
		try container.viewContext.save()
		try reopen()
		let loaded = try XCTUnwrap(dao.getQueryWith(name: "Tagged activities")).convert()
		let restriction = try XCTUnwrap(loaded.expression as? ActivityHasOneOfTagAttributeRestriction)
		XCTAssertEqual(Set(restriction.tags.map { $0.name }), Set(["Renamed", "other"]))
	}

	func testCyclicQueryFailsWithoutPersistingPartialExpressionGraph() throws {
		let query = injected(QueryFactory.self).moodQuery()
		query.expression = GreaterThanDoubleAttributeRestriction(restrictedAttribute: MoodImpl.rating, value: 3)
		query.subQuery = (SameDatesSubQueryMatcher(), query)
		XCTAssertThrowsError(try dao.save(query, name: "Cycle"))
		query.subQuery = nil
		XCTAssertTrue(try dao.getAllQueries().isEmpty)
		XCTAssertEqual(try container.viewContext.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "BooleanExpression")), 0)
	}

	func testMigrationFromHealthModelPreservesMoodAndHealthIdentity() throws {
		let directory = try XCTUnwrap(self.directory)
		let modelURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("HealthMood.mom")))
		let url = directory.appendingPathComponent("health-migration.sqlite")
		let old = try open(oldModel, at: url)
		let record = NSEntityDescription.insertNewObject(forEntityName: "Mood", into: old.viewContext)
		record.setValue(Date(timeIntervalSince1970: 1_700_000_000), forKey: "timestamp")
		record.setValue(5.0, forKey: "rating")
		record.setValue("Existing note", forKey: "note")
		record.setValue("health-sample-id", forKey: "healthKitUUID")
		try old.viewContext.save()
		old.viewContext.reset()
		for store in old.persistentStoreCoordinator.persistentStores { try old.persistentStoreCoordinator.remove(store) }
		let migrated = try open(Self.model, at: url)
		let moods = try migrated.viewContext.fetch(MoodImpl.fetchRequest())
		XCTAssertEqual(moods.count, 1)
		XCTAssertEqual(moods.first?.rating, 5)
		XCTAssertEqual(moods.first?.note, "Existing note")
		XCTAssertEqual(moods.first?.healthKitUUID, "health-sample-id")
		migrated.viewContext.reset()
		for store in migrated.persistentStoreCoordinator.persistentStores { try migrated.persistentStoreCoordinator.remove(store) }
	}
	func testMoodCreationPreservesRequestedTimestampAndScaleAfterReopen() throws {
		let date = Date(timeIntervalSince1970: 1_700_000_023.75)
		let created = try injected(MoodDAO.self).createMood(timestamp: date, rating: 2.5, min: 0, max: 5, note: "Missed check-in")
		XCTAssertEqual(created.date, date)
		try reopen()
		let restored = try XCTUnwrap(injected(MoodDAO.self).getMoods(from: date.addingTimeInterval(-1), to: date.addingTimeInterval(1)).first)
		XCTAssertEqual(restored.date, date)
		XCTAssertEqual(restored.minRating, 0)
		XCTAssertEqual(restored.maxRating, 5)
		XCTAssertEqual(restored.note, "Missed check-in")
	}

	func testMoodReviewNormalizesHistoricalScalesAndExcludesInvalidRatings() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
		let first = try mood(2)
		first.minRating = 0; first.maxRating = 4
		let second = try mood(75)
		second.minRating = 0; second.maxRating = 100
		second.date = calendar.date(byAdding: .day, value: 1, to: first.date)!
		let invalid = try mood(5)
		invalid.minRating = 5; invalid.maxRating = 5
		let summary = MoodReviewSummary(moods: [first, second, invalid], calendar: calendar)
		XCTAssertEqual(summary.checkInCount, 3)
		XCTAssertEqual(summary.recordedDayCount, 2)
		XCTAssertEqual(summary.ratedCheckInCount, 2)
		XCTAssertEqual(try XCTUnwrap(summary.averagePosition), 0.625, accuracy: 0.000001)
		XCTAssertNil(MoodReviewSummary(moods: []).averagePosition)
		XCTAssertNil(MoodReviewSummary(moods: [invalid]).averagePosition)
	}

	func testMoodReviewUsesCalendarBoundariesAcrossDaylightSaving() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
		let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 3, day: 10, hour: 12)))
		let today = MoodReviewSummary.dateInterval(forLastDays: 1, endingOn: date, calendar: calendar)
		XCTAssertEqual(today.duration, 23 * 3600)
		XCTAssertEqual(calendar.component(.hour, from: today.start), 0)
		let week = MoodReviewSummary.dateInterval(forLastDays: 7, endingOn: date, calendar: calendar)
		XCTAssertEqual(calendar.dateComponents([.day], from: week.start, to: week.end).day, 7)
		XCTAssertEqual(week.end, today.end)
	}

	func testEstimatedTimestampNormalizationClearsSecondsAndFractions() throws {
		let util = injected(CalendarUtil.self)
		for timestamp in [1_700_000_023.75, -0.125, 1_710_055_845.987] {
			let original = Date(timeIntervalSince1970: timestamp)
			let estimated = util.start(of: .minute, in: original)
			let components = Calendar.autoupdatingCurrent.dateComponents([.second, .nanosecond], from: estimated)
			XCTAssertEqual(components.second, 0)
			XCTAssertEqual(components.nanosecond, 0)
			XCTAssertLessThanOrEqual(estimated, original)
			XCTAssertLessThan(original.timeIntervalSince(estimated), 60)
			let wholeSecond = util.start(of: .second, in: original)
			XCTAssertEqual(Calendar.autoupdatingCurrent.component(.nanosecond, from: wholeSecond), 0)
			XCTAssertEqual(Calendar.autoupdatingCurrent.component(.second, from: wholeSecond),
				Calendar.autoupdatingCurrent.component(.second, from: original))
		}
	}

	func testSavedQuerySearchMatchesNamesTypesAndAllTermsAfterRename() throws {
		try dao.save(injected(QueryFactory.self).moodQuery(), name: "Evening Résumé")
		try dao.save(injected(QueryFactory.self).activityQuery(), name: "Morning walk")
		let queries = try dao.getAllQueries()
		XCTAssertEqual(queries.filter { $0.matchesSearchText("  resume MOOD\n") }.map { $0.name }, ["Evening Résumé"])
		XCTAssertEqual(queries.filter { $0.matchesSearchText("activity walk") }.map { $0.name }, ["Morning walk"])
		XCTAssertTrue(queries.filter { $0.matchesSearchText("evening activity") }.isEmpty)
		XCTAssertEqual(queries.filter { $0.matchesSearchText(" \n ") }.count, 2)
		let query = try XCTUnwrap(dao.getQueryWith(name: "Evening Résumé"))
		try dao.rename(query, to: "Bedtime")
		let renamed = try XCTUnwrap(dao.getQueryWith(name: "Bedtime"))
		XCTAssertFalse(renamed.matchesSearchText("resume"))
		XCTAssertTrue(renamed.matchesSearchText("bedtime mood"))
	}

	func testPainAndFatiguePreserveBackdatedTimestamps() throws {
		let date = Date(timeIntervalSince1970: 1_600_000_023.75)
		let fatigue = try injected(FatigueDAO.self).createFatigue(timestamp: date, rating: 3, min: 1, max: 5, note: "Earlier")
		let pain = try injected(PainDAO.self).createPain(timestamp: date, rating: 4, min: 0, max: 10, location: "Knee", note: "Earlier")
		XCTAssertEqual(fatigue.date, date)
		XCTAssertEqual(pain.date, date)
		try reopen()
		XCTAssertEqual(try injected(FatigueDAO.self).getFatigueRecords(from: date, to: date).first?.date, date)
		XCTAssertEqual(try injected(PainDAO.self).getPainRecords(from: date, to: date).first?.location, "Knee")
	}

	func testNestedQueryCanRunRepeatedlyWithoutStaleCompletions() throws {
		try mood(5)
		let query = injected(QueryFactory.self).moodQuery()
		query.subQuery = (SameDatesSubQueryMatcher(), injected(QueryFactory.self).moodQuery())
		var calls = 0
		for _ in 0..<3 {
			query.runQuery { (result: QueryResult?, error: Error?) in
				XCTAssertNil(error)
				XCTAssertEqual(result?.samples.count, 1)
				calls += 1
			}
		}
		XCTAssertEqual(calls, 3)
	}

	func testQueryCanRestartFromItsCompletion() throws {
		try mood(5)
		let query = injected(QueryFactory.self).moodQuery()
		var calls = 0
		query.runQuery { (_: QueryResult?, error: Error?) in
			XCTAssertNil(error)
			calls += 1
			query.runQuery { (result: QueryResult?, error: Error?) in
				XCTAssertNil(error)
				XCTAssertEqual(result?.samples.count, 1)
				calls += 1
			}
		}
		XCTAssertEqual(calls, 2)
	}

	func testStandardDeviationAcceptsUnitlessDoses() throws {
		let context = container.viewContext
		let first = NSEntityDescription.insertNewObject(forEntityName: MedicationDose.entityName, into: context) as! MedicationDose
		let second = NSEntityDescription.insertNewObject(forEntityName: MedicationDose.entityName, into: context) as! MedicationDose
		first.dosage = Dosage(2, "")
		second.dosage = Dosage(4, "")
		let info = StandardDeviationInformation(MedicationDose.dosage)
		XCTAssertEqual(Double(try info.computeGraphable(forSamples: [first, second])), 1)
		XCTAssertFalse(try info.compute(forSamples: [first, second]).isEmpty)
		context.rollback()
	}

	func testRepeatedExportsReceiveDistinctFileNames() throws {
		let directory = FileManager.default.temporaryDirectory
		let util = ExporterUtilImpl()
		let first = util.urlOfExportFile(for: MoodImpl.self, in: directory)
		let second = util.urlOfExportFile(for: MoodImpl.self, in: directory)
		XCTAssertNotEqual(first, second)
		XCTAssertEqual(first.pathExtension, "csv")
		XCTAssertEqual(first.deletingLastPathComponent().standardizedFileURL, directory.standardizedFileURL)
	}

	func testExportFileNameUsesGregorianAsciiTimeWithoutColons() throws {
		let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
		// 2026-03-05 14:07 UTC
		let date = Date(timeIntervalSince1970: 1_772_719_620)
		XCTAssertEqual(ExporterUtilImpl.fileNameDate(date, timeZone: utc), "2026-03-05_14-07")
		let url = ExporterUtilImpl().urlOfExportFile(for: MoodImpl.self, in: FileManager.default.temporaryDirectory,
			at: date, timeZone: utc)
		XCTAssertFalse(url.lastPathComponent.contains(":"))
		XCTAssertTrue(url.lastPathComponent.contains(" 2026-03-05_14-07 "))
	}

	func testOpenEndedDateRangeUsesLowerBoundRatherThanUpperBound() throws {
		let earlier = try mood(2)
		let later = try mood(6)
		let start = earlier.date
		later.date = start.addingTimeInterval(3600)
		try container.viewContext.save()
		let dao = injected(MoodDAO.self)
		XCTAssertEqual(try dao.getMoods(from: start.addingTimeInterval(1), to: nil).map { $0.rating }, [6])
		XCTAssertEqual(try dao.getMoods(from: nil, to: start).map { $0.rating }, [2])
		XCTAssertEqual(try dao.getMoods(from: start, to: later.date).count, 2)
	}

	func testTransactionResetDiscardsUnsavedRecordsWithoutAnUndoManager() throws {
		let transaction = try injected(Database.self).viewContextTransaction(for: MoodImpl.self, sortedBy: "timestamp")
		let record = try transaction.new(MoodImpl.self)
		record.date = Date()
		record.rating = 4; record.minRating = 0; record.maxRating = 7
		transaction.reset()
		try transaction.commit()
		XCTAssertEqual(try injected(Database.self).count(MoodImpl.self), 0)
	}

	func testCalendarGroupingEmptyResultsReturnsNoGroups() throws {
		let grouper = SameTimeUnitSampleGrouper(sampleType: MoodImpl.self)
		XCTAssertTrue(try grouper.group(samples: []).isEmpty)
	}

	func testHealthQueryCancellationBeforeAuthorizationReleasesClient() throws {
		let stub = ReviewHealthStub()
		DependencyInjector.register([stub])
		var query: Query? = injected(QueryFactory.self).stepsQuery()
		weak var weakQuery = query
		var client: NSObject? = NSObject()
		weak var weakClient = client
		query?.runQuery { [retained = client!] (_: QueryResult?, _: Error?) in _ = retained }
		client = nil
		query?.stop()
		XCTAssertNil(weakClient)
		stub.authorization?(nil)
		XCTAssertNil(stub.samples, "Cancellation must prevent starting a Health fetch")
		query = nil
		XCTAssertNil(weakQuery)
	}

	func testCompletedHealthQueryDoesNotRetainItselfThroughStopHandler() throws {
		let stub = ReviewHealthStub()
		DependencyInjector.register([stub])
		var query: Query? = injected(QueryFactory.self).stepsQuery()
		weak var weakQuery = query
		var calls = 0
		query?.runQuery { (_: QueryResult?, error: Error?) in XCTAssertNil(error); calls += 1 }
		stub.authorization?(nil)
		stub.samples?([], nil)
		XCTAssertEqual(calls, 1)
		query = nil
		XCTAssertNil(weakQuery)
	}

	func testHealthQueryErrorReleasesCapturedClientWhileQueryIsAlive() throws {
		let stub = ReviewHealthStub()
		DependencyInjector.register([stub])
		let query = injected(QueryFactory.self).stepsQuery()
		var client: NSObject? = NSObject()
		weak var weakClient = client
		var calls = 0
		query.runQuery { [retained = client!] (_: QueryResult?, error: Error?) in
			_ = retained
			XCTAssertNotNil(error)
			calls += 1
		}
		client = nil
		stub.authorization?(NSError(domain: "Review", code: 1))
		XCTAssertEqual(calls, 1)
		XCTAssertNil(weakClient)
		query.stop() // Authorization errors must not leave a spinning cancellation task.
	}

	func testReleasingActiveHealthQueryStopsItsUnderlyingFetch() throws {
		let stub = ReviewHealthStub()
		DependencyInjector.register([stub])
		var query: Query? = injected(QueryFactory.self).stepsQuery()
		weak var weakQuery = query
		query?.runQuery { (_: QueryResult?, _: Error?) in }
		stub.authorization?(nil)
		query = nil
		XCTAssertNil(weakQuery)
		XCTAssertEqual(stub.stopCount, 1)
	}

	func testEstimatedDatesPercentageIgnoresNonzeroSecondsAndFractions() throws {
		let exactMinute = try mood(3)
		exactMinute.date = Date(timeIntervalSince1970: 1_700_000_040)
		let seconds = try mood(4)
		seconds.date = exactMinute.date.addingTimeInterval(23)
		let fractions = try mood(5)
		fractions.date = exactMinute.date.addingTimeInterval(0.5)
		let info = EstimatedDatesInformation(CommonSampleAttributes.timestamp)
		XCTAssertEqual(try XCTUnwrap(Double(info.computeGraphable(forSamples: [exactMinute, seconds, fractions]))), 100.0 / 3.0, accuracy: 0.00001)
		XCTAssertThrowsError(try info.computeGraphable(forSamples: []))
	}

	func testEstimatedDateStatisticIsAvailableForResultsAndGraphs() throws {
		let factory = SampleGroupInformationFactoryImpl()
		let attribute = CommonSampleAttributes.timestamp
		XCTAssertTrue(factory.getApplicableInformationTypes(forAttribute: attribute).contains { $0 == EstimatedDatesInformation.self })
		XCTAssertTrue(factory.getApplicableNumericInformationTypes(forAttribute: attribute).contains { $0 == EstimatedDatesInformation.self })
	}

	func testSavedEndDateSetAtQueryUsesEndMetadataInsteadOfStartMetadata() throws {
		let calendar = Calendar.current
		let target = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000)).addingTimeInterval(3600)
		let other = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: target))
		let definition = ActivityDefinition(context: container.viewContext)
		definition.name = "Timing provenance"; definition.recordScreenIndex = 0
		for (name, startSet, endSet) in [("End matches", other, target), ("Start matches", target, other)] {
			let activity = Activity(context: container.viewContext)
			activity.definition = definition; activity.note = name
			activity.setValue(other, forKey: "startDate")
			activity.setValue(other.addingTimeInterval(600), forKey: "endDate")
			activity.setValue(startSet, forKey: "startDateSetAt")
			activity.setValue(endSet, forKey: "endDateSetAt")
		}
		try container.viewContext.save()
		let query = injected(QueryFactory.self).activityQuery()
		query.expression = OnDateAttributeRestriction(restrictedAttribute: Activity.endDateSetAttribute, date: target)
		try dao.save(query, name: "End entry timing")
		try reopen()
		let restored = try XCTUnwrap(dao.getQueryWith(name: "End entry timing")).convert()
		let request = Activity.fetchRequest()
		request.predicate = try XCTUnwrap(restored.expression).predicate()
		let matches = try container.viewContext.fetch(request)
		XCTAssertEqual(matches.map { $0.note }, ["End matches"])
		for activity in try container.viewContext.fetch(Activity.fetchRequest()) {
			XCTAssertEqual(try XCTUnwrap(restored.expression).evaluate([.sample: activity]), activity.note == "End matches")
		}
	}

	func testActivityEntryOffsetsKeepMissingMetadataUnknownAndPreserveSignedDelays() {
		let activity = Activity(context: container.viewContext)
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let end = start.addingTimeInterval(3600)
		activity.setValue(start, forKey: "startDate")
		activity.setValue(end, forKey: "endDate")
		activity.setValue(start.addingTimeInterval(120), forKey: "startDateSetAt")
		XCTAssertNil(activity.durationBetweenEndAndSet)
		XCTAssertEqual(activity.totalDurationOffset?.inUnit(.second), 120, "The legacy total is partial when only start provenance exists")
		activity.setValue(end.addingTimeInterval(300), forKey: "endDateSetAt")
		XCTAssertEqual(activity.durationBetweenEndAndSet?.inUnit(.second), 300)
		XCTAssertEqual(activity.totalDurationOffset?.inUnit(.second), 420)
		activity.setValue(end.addingTimeInterval(-60), forKey: "endDateSetAt")
		XCTAssertEqual(activity.durationBetweenEndAndSet?.inUnit(.second), -60, "Do not turn future event times into positive forgetting evidence")
		activity.setValue(nil, forKey: "endDate")
		XCTAssertNil(activity.durationBetweenEndAndSet)
	}

	func testTimeCoverageMergesNestedAdjacentAndOverlappingIntervals() throws {
		let start = Date(timeIntervalSince1970: 0)
		func interval(_ a: Double, _ b: Double) -> DateInterval {
			DateInterval(start: start.addingTimeInterval(a), end: start.addingTimeInterval(b))
		}
		let result = TimeCoverageSummary(interval: interval(0, 100), recordedIntervals: [interval(50, 90), interval(-10, 20), interval(10, 15), interval(20, 30), interval(80, 120)])
		XCTAssertEqual(result.covered, 80)
		XCTAssertEqual(result.unaccounted, 20)
		XCTAssertEqual(result.gaps, [interval(30, 50)])
	}

	func testTimeCoverageEmptyAndFullyCoveredPeriods() throws {
		let window = DateInterval(start: Date(timeIntervalSince1970: 100), duration: 3600)
		let empty = TimeCoverageSummary(interval: window, recordedIntervals: [])
		XCTAssertEqual(empty.unaccounted, 3600)
		XCTAssertEqual(empty.gaps, [window])
		let full = TimeCoverageSummary(interval: window, recordedIntervals: [window, window])
		XCTAssertEqual(full.covered, 3600)
		XCTAssertTrue(full.gaps.isEmpty)
	}

	func testTimeCoveragePreservesRealDaylightSavingDayLength() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
		let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 3, day: 10)))
		let window = MoodReviewSummary.dateInterval(forLastDays: 1, endingOn: date, calendar: calendar)
		XCTAssertEqual(TimeCoverageSummary(interval: window, recordedIntervals: []).unaccounted, 23 * 3600)
	}

	func testActiveEnergyConvertsJoulesAndExposesDuration() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let sample = HKQuantitySample(type: ActiveEnergy.quantityType, quantity: HKQuantity(unit: .joule(), doubleValue: 4184), start: start, end: start.addingTimeInterval(60))
		let energy = ActiveEnergy(sample)
		XCTAssertEqual(energy.quantityValue(), 1, accuracy: 0.00001)
		XCTAssertEqual((try energy.value(of: ActiveEnergy.durationAttribute) as? TimeDuration)?.inUnit(.second), 60)
		XCTAssertTrue(ActiveEnergy.writePermissions.isEmpty)
	}

	func testWorkoutPreservesIdentityMetricsAndSearchableType() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let raw = HKWorkout(activityType: .running, start: start, end: start.addingTimeInterval(120), duration: 90,
			totalEnergyBurned: HKQuantity(unit: .kilocalorie(), doubleValue: 20), totalDistance: HKQuantity(unit: .meter(), doubleValue: 400), metadata: nil)
		let workout = Workout(raw)
		XCTAssertEqual(workout.hkSample().uuid, raw.uuid)
		XCTAssertEqual((try workout.value(of: Workout.durationAttribute) as? TimeDuration)?.inUnit(.second), 90)
		XCTAssertEqual(try workout.value(of: Workout.energy) as? Double, 20)
		XCTAssertEqual(try workout.value(of: Workout.distance) as? Double, 400)
		XCTAssertTrue(workout.matchesSearchString("RUNNING"))
		XCTAssertThrowsError(try workout.set(attribute: Workout.kind, to: "Walking"))
	}

	func testAdditionalHealthQueriesPreserveStableIDsAndSavedRestrictions() throws {
		let factory = injected(SampleFactory.self)
		XCTAssertEqual(factory.sampleTypeId(for: Steps.self), 14)
		XCTAssertEqual(factory.sampleTypeId(for: ActiveEnergy.self), 15)
		XCTAssertEqual(factory.sampleTypeId(for: Workout.self), 16)
		for type: Sample.Type in [ActiveEnergy.self, Workout.self] {
			let query = try injected(QueryFactory.self).queryFor(type)
			try dao.save(query, name: type.name)
		}
		try reopen()
		XCTAssertTrue(try XCTUnwrap(dao.getQueryWith(name: "Active Energy")).convert() is ActiveEnergyQueryImpl)
		XCTAssertTrue(try XCTUnwrap(dao.getQueryWith(name: "Workout")).convert() is WorkoutQueryImpl)
	}

	func testLostItemCounterEventsPersistAndRemainQueryable() throws {
		let date = Date(timeIntervalSince1970: 1_700_000_023.5)
		try LostItemEvent.record(change: 1, at: date, note: "Keys")
		try LostItemEvent.record(change: 1, at: date.addingTimeInterval(60))
		try LostItemEvent.record(change: -1, at: date.addingTimeInterval(120), note: "Keys found")
		XCTAssertThrowsError(try LostItemEvent.record(change: 0))
		try reopen()
		let records = try injected(Database.self).query(LostItemEvent.fetchRequest())
		XCTAssertEqual(records.count, 3)
		XCTAssertEqual(records.reduce(0) { $0 + Int($1.delta) }, 1)
		XCTAssertEqual(records.first(where: { $0.note == "Keys" })?.timestamp, date)
		let query = try injected(QueryFactory.self).queryFor(LostItemEvent.self)
		query.expression = EqualToIntegerAttributeRestriction(restrictedAttribute: LostItemEvent.change, value: 1)
		try dao.save(query, name: "Losses")
		let restored = try XCTUnwrap(dao.getQueryWith(name: "Losses")).convert()
		var completed = false
		restored.runQuery { (result: QueryResult?, error: Error?) in
			XCTAssertNil(error); XCTAssertEqual(result?.samples.count, 2); completed = true
		}
		XCTAssertTrue(completed)
	}

	func testLostItemExportPreservesTimestampSignsAndQuotedMultilineNotes() throws {
		let date = Date(timeIntervalSince1970: 1_700_000_023.5)
		let lost = try LostItemEvent.record(change: 1, at: date, note: "Keys, \"front door\"\nfound later")
		let found = try LostItemEvent.record(change: -1, at: date.addingTimeInterval(60))
		let stream = OutputStream.toMemory()
		let csv = try CSVWriter(stream: stream, delimiter: ",", newline: .lf)
		try LostItemEvent.exportHeaderRow(to: csv)
		csv.beginNewRow()
		try lost.export(to: csv)
		csv.beginNewRow()
		try found.export(to: csv)
		let data = try XCTUnwrap(stream.property(forKey: .dataWrittenToMemoryStreamKey) as? Data)
		let expected = "\"Timestamp\",\"Change\",\"Note\"\n" +
			"\"2023-11-14T22:13:43.500Z\",\"1\",\"Keys, \"\"front door\"\"\nfound later\"\n" +
			"\"2023-11-14T22:14:43.500Z\",\"-1\",\"\""
		XCTAssertEqual(String(data: data, encoding: .utf8), expected)
	}

	func testLostItemModelMigratesExistingSavedQueriesAndMoods() throws {
		let modelURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("SavedQueries.mom")))
		let url = directory.appendingPathComponent("lost-items-migration.sqlite")
		let old = try open(oldModel, at: url)
		let mood = NSEntityDescription.insertNewObject(forEntityName: "Mood", into: old.viewContext)
		mood.setValue(Date(), forKey: "timestamp"); mood.setValue(4.0, forKey: "rating")
		let query = NSEntityDescription.insertNewObject(forEntityName: "Query", into: old.viewContext)
		query.setValue("Existing mood query", forKey: "name"); query.setValue(8, forKey: "sampleTypeId")
		try old.viewContext.save(); old.viewContext.reset()
		for store in old.persistentStoreCoordinator.persistentStores { try old.persistentStoreCoordinator.remove(store) }
		let migrated = try open(Self.model, at: url)
		XCTAssertEqual(try migrated.viewContext.fetch(MoodImpl.fetchRequest()).first?.rating, 4)
		XCTAssertEqual(try migrated.viewContext.fetch(StoredQuery.fetchRequest()).first?.name, "Existing mood query")
		XCTAssertEqual(try migrated.viewContext.count(for: LostItemEvent.fetchRequest()), 0)
		migrated.viewContext.reset()
		for store in migrated.persistentStoreCoordinator.persistentStores { try migrated.persistentStoreCoordinator.remove(store) }
	}

	func testOnDeviceQueryPlanCompilesRatingAndLiteralNotes() throws {
		let record = try mood(5)
		record.note = "worked on a project"
		let plan = try OnDeviceQueryPlan(dataType: "mood", minimumRating: 4, maximumRating: 6, noteContains: "project").resolve()
		XCTAssertTrue(plan.sampleType == MoodImpl.self)
		XCTAssertFalse(plan.mostRecentOnly)
		XCTAssertTrue(try XCTUnwrap(plan.expression).evaluate([.sample: record]))
		record.rating = 2
		XCTAssertFalse(try XCTUnwrap(plan.expression).evaluate([.sample: record]))
	}

	func testOnDeviceQueryPlanRejectsUnsupportedAndInvalidConditions() throws {
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "arbitrary SQL").resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "workout", minimumRating: 4).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", minimumDurationMinutes: 5).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", minimumEnergyKcal: 50).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", days: 0).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", minimumRating: .nan).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", minimumRating: 5, maximumRating: 1).resolve())
		XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: "mood", mostRecentOnly: true).resolve())
	}

	func testOnDeviceQueryPlanRefusesMostRecentRatherThanReturningAllMatchingRecords() throws {
		let first = try mood(5), second = try mood(6)
		let ids = [first.objectID, second.objectID]
		for type in ["mood", "pain", "fatigue", "activity", "workout", "activeEnergy", "lostItem"] {
			XCTAssertThrowsError(try OnDeviceQueryPlan(dataType: type, days: 7, mostRecentOnly: true).resolve()) { error in
				let displayable = error as? DisplayableError
				XCTAssertEqual(displayable?.displayableTitle, "Most-recent-only drafts are unsupported.")
				XCTAssertTrue(displayable?.displayableDescription?.contains("No broader query was created") == true)
			}
		}
		XCTAssertEqual(try injected(Database.self).count(MoodImpl.self), 2)
		XCTAssertEqual([first.objectID, second.objectID], ids)
		XCTAssertEqual(first.rating, 5); XCTAssertEqual(second.rating, 6)
		XCTAssertTrue(try dao.getAllQueries().isEmpty)
		XCTAssertFalse(container.viewContext.hasChanges)
	}

	func testOnDeviceQueryPlanSupportsDurationsAndEnergyWithoutRunning() throws {
		let energy = ActiveEnergy(50)
		let resolved = try OnDeviceQueryPlan(dataType: "activeEnergy", minimumEnergyKcal: 100).resolve()
		XCTAssertFalse(try XCTUnwrap(resolved.expression).evaluate([.sample: energy]))
		let duration = try OnDeviceQueryPlan(dataType: "workout", days: 7, minimumDurationMinutes: 30).resolve()
		XCTAssertTrue(try XCTUnwrap(duration.expression).isValid())
		XCTAssertEqual(try injected(Database.self).count(MoodImpl.self), 0)
	}

	func testNewSampleTypesSupportManualQueryRestrictionsAndStoredRoundTrips() throws {
		let types: [Sample.Type] = [ActiveEnergy.self, Workout.self, LostItemEvent.self, MetricContextEntry.self]
		let factory = injected(QueryFactory.self)
		for sampleType in types {
			let attribute = try XCTUnwrap(sampleType.defaultIndependentAttribute as? DateAttribute)
			let restriction = InThePastXTimeUnitsDateAttributeRestriction(restrictedAttribute: attribute, 7, .day)
			let query = try factory.queryFor(sampleType, parts: [(type: .expression, expression: restriction)])
			XCTAssertTrue(try factory.sampleTypeFor(query) == sampleType)
			XCTAssertTrue((query.expression as? InThePastXTimeUnitsDateAttributeRestriction) === restriction)
			try dao.save(query, name: "Manual " + sampleType.name)
			let saved = try XCTUnwrap(dao.getQueryWith(name: "Manual " + sampleType.name))
			let restored = try saved.convert()
			XCTAssertTrue(try factory.sampleTypeFor(restored) == sampleType)
			XCTAssertTrue(try XCTUnwrap(restored.expression).equalTo(restriction))
		}
	}

	func testGenericManualQueryAllowsNoRestrictionsAndRejectsIncompleteExpressions() throws {
		let factory = injected(QueryFactory.self)
		let types: [Sample.Type] = [ActiveEnergy.self, Workout.self, LostItemEvent.self, MetricContextEntry.self]
		let invalidParts: [[BooleanExpressionPart]] = [[(type: .and, expression: nil)], [(type: .expression, expression: nil)]]
		for sampleType in types {
			XCTAssertNil(try factory.queryFor(sampleType, parts: []).expression)
			for parts in invalidParts {
				XCTAssertThrowsError(try factory.queryFor(sampleType, parts: parts))
			}
		}
	}

	func testMetricContextPersistsAndCanBeSavedAndQueriedByNotes() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		try MetricContextEntry.record(category: .device, metric: .steps, at: start, until: start.addingTimeInterval(600), note: "Watch charging")
		try reopen()
		let entry = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertEqual(entry.timestamp, start); XCTAssertEqual(entry.endDate, start.addingTimeInterval(600))
		XCTAssertEqual(entry.category, ContextCategory.device.rawValue); XCTAssertEqual(entry.metric, .steps)
		let factory = injected(SampleFactory.self)
		XCTAssertEqual(factory.sampleTypeId(for: MetricContextEntry.self), 18)
		XCTAssertTrue(try factory.sampleType(for: 18) == MetricContextEntry.self)
		let query = try injected(QueryFactory.self).queryFor(MetricContextEntry.self)
		query.expression = ContainsStringAttributeRestriction(restrictedAttribute: MetricContextEntry.noteAttribute, substring: "charging")
		try dao.save(query, name: "Wearable context")
		let restored = try XCTUnwrap(dao.getQueryWith(name: "Wearable context")).convert()
		var completed = false
		restored.runQuery { (result: QueryResult?, error: Error?) in
			XCTAssertNil(error); XCTAssertEqual(result?.samples.count, 1); completed = true
		}
		XCTAssertTrue(completed)
		XCTAssertThrowsError(try MetricContextEntry.record(category: .other, metric: .all, at: start, until: start.addingTimeInterval(-1)))
		XCTAssertThrowsError(try entry.set(attribute: MetricContextEntry.metricAttribute, to: "unknown"))
		XCTAssertTrue(entry.matchesSearchString("CHARGING"))
		XCTAssertEqual(try injected(Database.self).count(MetricContextEntry.fetchRequest()), 1)
	}

	func testMetricContextFiltersPointAndOverlappingIntervalsAtExactBoundaries() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let interval = DateInterval(start: start, duration: 100)
		try MetricContextEntry.record(category: .illness, metric: .all, at: start, note: "Included point")
		try MetricContextEntry.record(category: .device, metric: .steps, at: start.addingTimeInterval(-10), until: start.addingTimeInterval(1), note: "Included overlap")
		try MetricContextEntry.record(category: .travel, metric: .workouts, at: start.addingTimeInterval(1))
		try MetricContextEntry.record(category: .other, metric: .all, at: interval.end)
		try MetricContextEntry.record(category: .other, metric: .all, at: start.addingTimeInterval(-10), until: start)
		try MetricContextEntry.record(category: .other, metric: .all, at: start.addingTimeInterval(-1))
		let database = injected(Database.self)
		let selected = try database.query(MetricContextEntry.request(metric: .steps, interval: interval))
		XCTAssertEqual(Set(selected.compactMap { $0.note }), Set(["Included point", "Included overlap"]))
		XCTAssertEqual(try database.count(MetricContextEntry.request(metric: .all, interval: interval)), 3)
		XCTAssertEqual(try database.count(MetricContextEntry.request(metric: .workouts, interval: interval)), 2)
		XCTAssertEqual(try database.count(MetricContextEntry.request()), 6)
		XCTAssertEqual(try database.count(MetricContextEntry.request(interval: DateInterval(start: start, duration: 0))), 0)
	}

	func testMetricContextCSVPreservesPreciseInstantsRangeAndQuotedNotes() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		let entry = try MetricContextEntry.record(category: .device, metric: .steps, at: start, until: start.addingTimeInterval(60), note: "Watch, \"charging\"\nthen worn")
		let stream = OutputStream.toMemory()
		let csv = try CSVWriter(stream: stream, delimiter: ",", newline: .lf)
		try MetricContextEntry.exportHeaderRow(to: csv); csv.beginNewRow(); try entry.export(to: csv)
		let data = try XCTUnwrap(stream.property(forKey: .dataWrittenToMemoryStreamKey) as? Data)
		XCTAssertEqual(String(data: data, encoding: .utf8), "\"Timestamp\",\"End\",\"Context\",\"Metric\",\"Note\"\n\"2023-11-14T22:13:43.500Z\",\"2023-11-14T22:14:43.500Z\",\"Device not worn\",\"steps\",\"Watch, \"\"charging\"\"\nthen worn\"")
	}

	private func exportRows(at url: URL) throws -> [[String]] {
		let reader = try CSVReader(stream: XCTUnwrap(InputStream(url: url)), hasHeaderRow: false)
		var rows = [[String]]()
		while let row = reader.next() { rows.append(row) }
		return rows
	}

	func testLostItemFileExportStreamsAcrossBatchBoundariesInTimestampOrder() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		for index in (0..<405).reversed() {
			let event = LostItemEvent(context: container.viewContext)
			event.timestamp = start.addingTimeInterval(Double(index))
			event.delta = index.isMultiple(of: 2) ? 1 : -1
			event.note = "Item \(index), \"keys\"\n🧠"
		}
		try container.viewContext.save()
		let url = directory.appendingPathComponent("lost-items.csv")
		let exporter = LostItemExporter(coordinator: container.persistentStoreCoordinator, url: url)
		let done = expectation(description: "Background export completed")
		DispatchQueue.global().async {
			do { try exporter.exportData() } catch { XCTFail("Background export failed: \(error)") }
			done.fulfill()
		}
		wait(for: [done], timeout: 10)
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows.count, 406)
		XCTAssertEqual(rows.first, ["Timestamp", "Change", "Note"])
		for index in 0..<405 {
			XCTAssertEqual(rows[index + 1][1], index.isMultiple(of: 2) ? "1" : "-1")
			XCTAssertEqual(rows[index + 1][2], "Item \(index), \"keys\"\n🧠")
		}
		XCTAssertEqual(rows[1][0], "2023-11-14T22:13:43.500Z")
		XCTAssertEqual(exporter.percentComplete(), 1)
		XCTAssertFalse(exporter.isPaused)
		XCTAssertFalse(exporter.isCancelled)
	}

	func testContextFileExportPauseResumePinsSnapshotAcrossEditsAndInsertions() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		let entry = try MetricContextEntry.record(category: .device, metric: .steps,
			at: start, until: start.addingTimeInterval(60), note: "Watch, \"charging\"\nthen worn")
		let url = directory.appendingPathComponent("context.csv")
		let exporter = MetricContextExporter(coordinator: container.persistentStoreCoordinator, url: url)
		exporter.pause()
		try exporter.exportData()
		XCTAssertTrue(exporter.isPaused)
		XCTAssertEqual(exporter.percentComplete(), 0)
		entry.note = "Changed after export began"
		try container.viewContext.save()
		try MetricContextEntry.record(category: .travel, metric: .all, at: start.addingTimeInterval(100))
		try exporter.resume()
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows, [["Timestamp", "End", "Context", "Metric", "Note"],
			["2023-11-14T22:13:43.500Z", "2023-11-14T22:14:43.500Z", "Device not worn", "steps", "Watch, \"charging\"\nthen worn"]])
		XCTAssertEqual(exporter.percentComplete(), 1)
		exporter.pause()
		XCTAssertFalse(exporter.isPaused, "A late expiration cannot turn a finished file into a paused export")
		try exporter.resume()
		XCTAssertEqual(try exportRows(at: url), rows, "A stale Continue must not append another header or duplicate rows")
	}

	func testRecordExportResumesMidBatchWithoutDuplicatingEqualTimestampRows() throws {
		let date = Date(timeIntervalSince1970: 1_700_000_023.5)
		for index in 0..<405 {
			let event = LostItemEvent(context: container.viewContext)
			event.timestamp = date; event.delta = 1; event.note = String(index)
		}
		try container.viewContext.save()
		let url = directory.appendingPathComponent("resumed.csv")
		let exporter = LostItemExporter(coordinator: container.persistentStoreCoordinator, url: url)
		var requestedPause = false
		DependencyInjector.register([ObservedExportIO { [weak exporter] in
			guard let exporter = exporter, !requestedPause, exporter.percentComplete() > 0.4 else { return }
			requestedPause = true
			exporter.pause()
		}])
		try exporter.exportData()
		XCTAssertTrue(requestedPause)
		XCTAssertTrue(exporter.isPaused)
		XCTAssertGreaterThan(exporter.percentComplete(), 0)
		XCTAssertLessThan(exporter.percentComplete(), 1)
		// Deleting source records must not change the pinned export's remaining rows.
		for record in try container.viewContext.fetch(LostItemEvent.fetchRequest()) { container.viewContext.delete(record) }
		try container.viewContext.save()
		try exporter.resume()
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows.count, 406)
		XCTAssertEqual(Set(rows.dropFirst().map { $0[2] }), Set((0..<405).map(String.init)))
		XCTAssertEqual(exporter.percentComplete(), 1)
	}

	func testCancellingPausedRecordExportRemovesPartialFileAndCannotResume() throws {
		try LostItemEvent.record(change: 1)
		let url = directory.appendingPathComponent("cancelled.csv")
		let exporter = LostItemExporter(coordinator: container.persistentStoreCoordinator, url: url)
		exporter.pauseOnRecord = 0
		try exporter.exportData()
		XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
		exporter.cancel()
		XCTAssertTrue(exporter.isCancelled)
		XCTAssertFalse(exporter.isPaused)
		XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
		try exporter.resume()
		XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
	}

	func testRecordExportEmptyStoreAndWriteErrorsNeverLeaveSuccessfulFiles() throws {
		let emptyURL = directory.appendingPathComponent("empty.csv")
		let empty = MetricContextExporter(coordinator: container.persistentStoreCoordinator, url: emptyURL)
		XCTAssertThrowsError(try empty.exportData())
		XCTAssertFalse(FileManager.default.fileExists(atPath: emptyURL.path))
		try LostItemEvent.record(change: -1)
		let invalidURL = directory.appendingPathComponent("missing-directory/export.csv")
		let invalid = LostItemExporter(coordinator: container.persistentStoreCoordinator, url: invalidURL)
		XCTAssertThrowsError(try invalid.exportData())
		XCTAssertThrowsError(try invalid.resume())
		XCTAssertFalse(FileManager.default.fileExists(atPath: invalidURL.path))
	}

	@MainActor
	func testRecordExporterInjectionCreatesIndependentInstancesForBothNewTypes() throws {
		DependencyInjector.register([DataExportInjectionProvider()])
		let contexts = injected(MetricContextExporter.self)
		let otherContext = injected(MetricContextExporter.self)
		let lost = injected(LostItemExporter.self)
		XCTAssertFalse(contexts.equalTo(otherContext))
		XCTAssertTrue(contexts.equalTo(contexts))
		XCTAssertNotEqual(contexts.url, otherContext.url)
		XCTAssertTrue(contexts.url.lastPathComponent.hasPrefix("Metric Context "))
		XCTAssertTrue(lost.url.lastPathComponent.hasPrefix("Lost Item Events "))
	}

	private func exportFixtureObject<Record: NSManagedObject & CoreDataObject>(_ type: Record.Type, in context: NSManagedObjectContext) throws -> Record {
		let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Record.entityName, in: context))
		return try XCTUnwrap(NSManagedObject(entity: entity, insertInto: context) as? Record)
	}

	private func legacyExportFixtures(count: Int) throws -> (activities: [Activity], doses: [MedicationDose], moods: [MoodImpl]) {
		let context = container.viewContext
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let firstTag = try exportFixtureObject(Tag.self, in: context); firstTag.name = "zebra"
		let secondTag = try exportFixtureObject(Tag.self, in: context); secondTag.name = "calm 🧠"
		let extraTag = try exportFixtureObject(Tag.self, in: context); extraTag.name = "extra"
		var activities = [Activity](), doses = [MedicationDose](), moods = [MoodImpl]()
		for index in (0..<count).reversed() {
			let date = base.addingTimeInterval(Double(index * 60))
			let definition = try exportFixtureObject(ActivityDefinition.self, in: context)
			definition.name = "Activity \(index)"; definition.activityDescription = "Description, \"quoted\"\nnext line"
			definition.recordScreenIndex = Int16(index); definition.autoNote = index.isMultiple(of: 2)
			definition.setSource(.aTracker); definition.tags = NSSet(array: [firstTag, secondTag])
			let activity = try exportFixtureObject(Activity.self, in: context)
			activity.definition = definition; activity.setSource(.introspective)
			activity.start = date; activity.startSetAt = date.addingTimeInterval(5)
			activity.end = index.isMultiple(of: 2) ? date.addingTimeInterval(30) : nil
			activity.endSetAt = activity.end.map { $0.addingTimeInterval(5) }
			activity.note = "Activity note \(index), \"quoted\"\n🧠"; activity.tags = NSSet(object: extraTag)
			activities.append(activity)
			let medication = try exportFixtureObject(Medication.self, in: context)
			medication.name = "Medication \(index)"; medication.recordScreenIndex = Int16(index)
			medication.setSource(.introspective); medication.startedOn = date.addingTimeInterval(-86_400)
			medication.dosage = Dosage(10, "mg"); medication.frequency = Frequency("2 per day")
			medication.notes = "Medication note, \"quoted\"\n🧠"
			let dose = try exportFixtureObject(MedicationDose.self, in: context)
			dose.medication = medication; dose.setSource(.easyPill); dose.date = date
			dose.timeZone = TimeZone(secondsFromGMT: 0); dose.dosage = Dosage(5, "mg")
			doses.append(dose)
			let mood = try exportFixtureObject(MoodImpl.self, in: context)
			mood.setSource(.wellness); mood.date = date; mood.timeZone = TimeZone(secondsFromGMT: 0)
			mood.rating = Double(index % 10) - 2.5; mood.minRating = -3; mood.maxRating = 7
			mood.note = "Mood note \(index), \"quoted\"\n🧠"; moods.append(mood)
		}
		try context.save()
		return (Array(activities.reversed()), Array(doses.reversed()), Array(moods.reversed()))
	}

	private func encodedExport<Record: Exportable>(_ records: [Record]) throws -> Data {
		let stream = OutputStream.toMemory()
		let csv = try CSVWriter(stream: stream, delimiter: ",", newline: .lf)
		try Record.exportHeaderRow(to: csv); csv.beginNewRow()
		for record in records { try record.export(to: csv); csv.beginNewRow() }
		return try XCTUnwrap(stream.property(forKey: .dataWrittenToMemoryStreamKey) as? Data)
	}

	private func exportOnBackground(_ exporter: Exporter) {
		let done = expectation(description: "Background legacy export completed")
		DispatchQueue.global().async {
			do { try exporter.exportData() } catch { XCTFail("Export failed: \(error)") }
			done.fulfill()
		}
		wait(for: [done], timeout: 30)
	}

	func testLargeActivityExportPreservesExistingColumnsRelationshipsAndOrdering() throws {
		let fixtures = try legacyExportFixtures(count: 405)
		let expected = try encodedExport(fixtures.activities)
		let url = directory.appendingPathComponent("activities.csv")
		let exporter = ActivityExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exportOnBackground(exporter)
		XCTAssertEqual(try Data(contentsOf: url), expected)
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows.count, 406); XCTAssertTrue(rows.allSatisfy { $0.count == 18 })
		XCTAssertEqual(rows[1][0], "Activity 0"); XCTAssertEqual(rows[405][0], "Activity 404")
		XCTAssertEqual(rows[1][2], "calm 🧠|zebra"); XCTAssertEqual(rows[1][16], "extra")
		XCTAssertNil(exporter.context); XCTAssertEqual(exporter.percentComplete(), 1)
	}

	func testLargeMedicationExportAlignsHeaderAndDoseColumnsWithoutChangingValues() throws {
		let fixtures = try legacyExportFixtures(count: 405)
		let expected = try encodedExport(fixtures.doses)
		let url = directory.appendingPathComponent("medication.csv")
		let exporter = MedicationExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exportOnBackground(exporter)
		XCTAssertEqual(try Data(contentsOf: url), expected)
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows.count, 406); XCTAssertTrue(rows.allSatisfy { $0.count == 12 })
		XCTAssertEqual(rows[0], ["Name", "Normal Dosage", "Frequency", "Started On", "Started On Time Zone", "Notes", "Definition Source", "Record Screen Index", "Dosage", "Timestamp", "Time Zone", "Instance Source"])
		for index in 0..<405 {
			XCTAssertEqual(rows[index + 1][0], "Medication \(index)")
			XCTAssertEqual(rows[index + 1][7], String(index))
			XCTAssertEqual(rows[index + 1][8], Dosage(5, "mg").description)
			XCTAssertEqual(rows[index + 1][11], "EasyPill")
		}
		XCTAssertEqual(exporter.dataTypePluralName, "Medications"); XCTAssertNil(exporter.context)
	}

	func testLargeMoodExportPreservesCustomScalesSourcesQuotedNotesAndOrdering() throws {
		let fixtures = try legacyExportFixtures(count: 405)
		let expected = try encodedExport(fixtures.moods)
		let url = directory.appendingPathComponent("moods.csv")
		let exporter = MoodExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exportOnBackground(exporter)
		XCTAssertEqual(try Data(contentsOf: url), expected)
		let rows = try exportRows(at: url)
		XCTAssertEqual(rows.count, 406); XCTAssertTrue(rows.allSatisfy { $0.count == 7 })
		XCTAssertEqual(Array(rows[1][2...4]), ["-2.5", "-3.0", "7.0"])
		XCTAssertEqual(rows[1][5], "Mood note 0, \"quoted\"\n🧠"); XCTAssertEqual(rows[405][6], "Wellness")
		XCTAssertNil(exporter.context)
	}

	func testActivityExportPauseReleasesMaterializedRelationshipGraphsAndRetainsSnapshot() throws {
		let fixtures = try legacyExportFixtures(count: 405)
		let expected = try encodedExport(fixtures.activities)
		let url = directory.appendingPathComponent("paused-activities.csv")
		let exporter = ActivityExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exporter.pauseOnRecord = 201
		try exporter.exportData()
		XCTAssertTrue(exporter.isPaused); XCTAssertEqual(exporter.percentComplete(), 201.0 / 405)
		let reader = try XCTUnwrap(exporter.context)
		reader.performAndWait {
			XCTAssertEqual(reader.concurrencyType, .privateQueueConcurrencyType)
			XCTAssertTrue(reader.registeredObjects.allSatisfy { $0.isFault }, "Paused exports must release materialized records, definitions, and tags")
		}
		// Both relationship edits and deletions must leave the pinned output unchanged.
		for activity in fixtures.activities { activity.definition.name = "Changed"; container.viewContext.delete(activity) }
		try container.viewContext.save()
		try exporter.resume()
		XCTAssertEqual(try Data(contentsOf: url), expected); XCTAssertNil(exporter.context)
		try exporter.resume()
		XCTAssertEqual(try Data(contentsOf: url), expected)
	}

	func testSharedActivityTagsSurviveSQLiteReopenAndExportForEveryActivity() throws {
		let fixtures = try legacyExportFixtures(count: 405)
		let expected = try encodedExport(fixtures.activities)
		try reopen()
		let request = Activity.fetchRequest()
		request.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: true)]
		let activities = try container.viewContext.fetch(request)
		XCTAssertEqual(activities.count, 405)
		XCTAssertTrue(activities.allSatisfy { $0.tagsArray().map { $0.name } == ["extra"] })
		let tag = try XCTUnwrap(container.viewContext.fetch(Tag.fetchRequest()).first { $0.name == "extra" })
		XCTAssertEqual(tag.activities.count, 405)
		let url = directory.appendingPathComponent("reopened-shared-tags.csv")
		let exporter = ActivityExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exportOnBackground(exporter)
		XCTAssertEqual(try Data(contentsOf: url), expected)
		XCTAssertTrue(try exportRows(at: url).dropFirst().allSatisfy { $0[16] == "extra" })
	}

	func testActivityTagInverseMigrationPreservesExistingDataAndAllowsSharedTags() throws {
		let modelURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("MetricContext.mom")))
		let url = directory.appendingPathComponent("activity-tags-migration.sqlite")
		let old = try open(oldModel, at: url)
		let date = Date(timeIntervalSince1970: 1_700_000_023.5)
		for index in 0..<2 {
			let definition = NSEntityDescription.insertNewObject(forEntityName: "ActivityDefinition", into: old.viewContext)
			definition.setValue("Existing \(index)", forKey: "name")
			definition.setValue(index, forKey: "recordScreenIndex")
			let activity = NSEntityDescription.insertNewObject(forEntityName: "Activity", into: old.viewContext)
			activity.setValue(definition, forKey: "definition"); activity.setValue(date.addingTimeInterval(Double(index * 60)), forKey: "startDate")
			let tag = NSEntityDescription.insertNewObject(forEntityName: "Tag", into: old.viewContext)
			tag.setValue("existing-\(index)", forKey: "name")
			activity.setValue(NSSet(object: tag), forKey: "tags")
		}
		let mood = NSEntityDescription.insertNewObject(forEntityName: "Mood", into: old.viewContext)
		mood.setValue(date, forKey: "timestamp"); mood.setValue(4.5, forKey: "rating"); mood.setValue("Keep mood", forKey: "note")
		let query = NSEntityDescription.insertNewObject(forEntityName: "Query", into: old.viewContext)
		query.setValue("Keep query", forKey: "name"); query.setValue(8, forKey: "sampleTypeId")
		let context = NSEntityDescription.insertNewObject(forEntityName: "MetricContextEntry", into: old.viewContext)
		context.setValue(date, forKey: "timestamp"); context.setValue("Device not worn", forKey: "category")
		context.setValue("steps", forKey: "metricKey"); context.setValue("Keep context", forKey: "note")
		let lost = NSEntityDescription.insertNewObject(forEntityName: "LostItemEvent", into: old.viewContext)
		lost.setValue(date, forKey: "timestamp"); lost.setValue(1, forKey: "delta")
		try old.viewContext.save(); old.viewContext.reset()
		for store in old.persistentStoreCoordinator.persistentStores { try old.persistentStoreCoordinator.remove(store) }
		let migrated = try open(Self.model, at: url)
		let request = Activity.fetchRequest(); request.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: true)]
		let activities = try migrated.viewContext.fetch(request)
		XCTAssertEqual(activities.map { $0.definition.name }, ["Existing 0", "Existing 1"])
		XCTAssertEqual(activities.map { $0.definition.recordScreenIndex }, [0, 1])
		XCTAssertEqual(activities.map { $0.tagsArray().map { $0.name } }, [["existing-0"], ["existing-1"]])
		XCTAssertEqual(try migrated.viewContext.fetch(MoodImpl.fetchRequest()).first?.note, "Keep mood")
		XCTAssertEqual(try migrated.viewContext.fetch(StoredQuery.fetchRequest()).first?.name, "Keep query")
		XCTAssertEqual(try migrated.viewContext.fetch(MetricContextEntry.fetchRequest()).first?.note, "Keep context")
		XCTAssertEqual(try migrated.viewContext.fetch(LostItemEvent.fetchRequest()).first?.delta, 1)
		let shared = try exportFixtureObject(Tag.self, in: migrated.viewContext); shared.name = "shared"
		for activity in activities { activity.addToTags(shared) }
		try migrated.viewContext.save(); migrated.viewContext.reset()
		for store in migrated.persistentStoreCoordinator.persistentStores { try migrated.persistentStoreCoordinator.remove(store) }
		let reopened = try open(Self.model, at: url)
		let restored = try reopened.viewContext.fetch(request)
		XCTAssertEqual(restored.map { $0.tagsArray().map { $0.name }.sorted() }, [["existing-0", "shared"], ["existing-1", "shared"]])
		XCTAssertEqual(try reopened.viewContext.fetch(Tag.fetchRequest()).first { $0.name == "shared" }?.activities.count, 2)
		reopened.viewContext.reset()
		for store in reopened.persistentStoreCoordinator.persistentStores { try reopened.persistentStoreCoordinator.remove(store) }
	}

	func testMedicationExportPinsRelatedDefinitionsAcrossPauseAndEdits() throws {
		let fixtures = try legacyExportFixtures(count: 3)
		let expected = try encodedExport(fixtures.doses)
		let url = directory.appendingPathComponent("paused-medication.csv")
		let exporter = MedicationExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		exporter.pauseOnRecord = 1
		try exporter.exportData()
		for dose in fixtures.doses { dose.medication.notes = "Edited"; dose.medication.dosage = Dosage(20, "mg") }
		try container.viewContext.save()
		try exporter.resume()
		XCTAssertEqual(try Data(contentsOf: url), expected)
	}

	func testActivityAndMedicationExportsCaptureTimeZoneSettingsBeforeBackgroundWork() throws {
		let fixtures = try legacyExportFixtures(count: 1)
		let zone = TimeZone(identifier: "America/New_York")!
		fixtures.activities[0].setValue(zone.identifier, forKey: "startDateTimeZoneId")
		fixtures.activities[0].setValue(zone.identifier, forKey: "endDateTimeZoneId")
		fixtures.doses[0].medication.startedOnTimeZone = zone
		try container.viewContext.save()
		let settings = injected(Settings.self)
		let previous = settings.convertTimeZones
		defer { settings.setConvertTimeZones(previous) }
		for enabled in [false, true] {
			settings.setConvertTimeZones(enabled)
			let expectedActivity = try encodedExport(fixtures.activities)
			let expectedMedication = try encodedExport(fixtures.doses)
			DependencyInjector.register([DataExportInjectionProvider()])
			let activity = try ActivityExporterImpl()
			let medication = try MedicationExporterImpl()
			defer {
				try? FileManager.default.removeItem(at: activity.url)
				try? FileManager.default.removeItem(at: medication.url)
			}
			settings.setConvertTimeZones(!enabled)
			exportOnBackground(activity); exportOnBackground(medication)
			XCTAssertEqual(try Data(contentsOf: activity.url), expectedActivity)
			XCTAssertEqual(try Data(contentsOf: medication.url), expectedMedication)
		}
	}

	func testPrivateExportReaderAlsoSupportsExistingInMemoryFunctionalFixtures() throws {
		let memory = NSPersistentContainer(name: "ExportMemoryTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription()
		description.type = NSInMemoryStoreType; description.shouldAddStoreAsynchronously = false
		memory.persistentStoreDescriptions = [description]
		var failure: Error?
		memory.loadPersistentStores { _, error in failure = error }
		if let error = failure { throw error }
		defer {
			memory.viewContext.reset()
			for store in memory.persistentStoreCoordinator.persistentStores { try? memory.persistentStoreCoordinator.remove(store) }
		}
		let row = try exportFixtureObject(MoodImpl.self, in: memory.viewContext)
		row.setSource(.introspective); row.date = Date(timeIntervalSince1970: 1_700_000_000)
		row.minRating = 0; row.maxRating = 7; row.rating = 4.5; row.note = "Memory fixture"
		try memory.viewContext.save()
		let expected = try encodedExport([row])
		let url = directory.appendingPathComponent("memory.csv")
		let exporter = MoodExporterImpl(coordinator: memory.persistentStoreCoordinator, url: url)
		exporter.pauseOnRecord = 0; try exporter.exportData()
		XCTAssertTrue(exporter.isPaused)
		try exporter.resume()
		XCTAssertEqual(try Data(contentsOf: url), expected)
	}

	func testLegacyExportsCancelledDuringWriteRemovePartialFilesAndReleaseReaders() throws {
		_ = try legacyExportFixtures(count: 8)
		let store = container.persistentStoreCoordinator
		let exporters: [Exporter] = [ActivityExporterImpl(coordinator: store, url: directory.appendingPathComponent("cancel-activity.csv")),
			MedicationExporterImpl(coordinator: store, url: directory.appendingPathComponent("cancel-medication.csv")),
			MoodExporterImpl(coordinator: store, url: directory.appendingPathComponent("cancel-mood.csv"))]
		for exporter in exporters {
			DependencyInjector.register([ObservedExportIO {
				if exporter.percentComplete() > 0.2 { exporter.cancel() }
			}])
			try exporter.exportData()
			XCTAssertTrue(exporter.isCancelled); XCTAssertFalse(FileManager.default.fileExists(atPath: exporter.url.path))
			let reader = (exporter as? ActivityExporterImpl)?.context ?? (exporter as? MedicationExporterImpl)?.context ?? (exporter as? MoodExporterImpl)?.context
			XCTAssertNil(reader)
			try exporter.resume()
			XCTAssertFalse(FileManager.default.fileExists(atPath: exporter.url.path))
		}
	}

	func testLegacyExportsPropagateMidWriteFailuresAndDiscardPartialFiles() throws {
		_ = try legacyExportFixtures(count: 8)
		let store = container.persistentStoreCoordinator
		let exporters: [Exporter] = [ActivityExporterImpl(coordinator: store, url: directory.appendingPathComponent("error-activity.csv")),
			MedicationExporterImpl(coordinator: store, url: directory.appendingPathComponent("error-medication.csv")),
			MoodExporterImpl(coordinator: store, url: directory.appendingPathComponent("error-mood.csv"))]
		for exporter in exporters {
			DependencyInjector.register([ObservedExportIO(failWrite: { exporter.percentComplete() > 0.2 }, didWrite: {})])
			XCTAssertThrowsError(try exporter.exportData()); XCTAssertThrowsError(try exporter.resume())
			XCTAssertFalse(FileManager.default.fileExists(atPath: exporter.url.path))
		}
	}

	func testConcurrentResumeCannotStartASecondWriterOrDuplicateRows() throws {
		let fixtures = try legacyExportFixtures(count: 3)
		let expected = try encodedExport(fixtures.moods)
		let url = directory.appendingPathComponent("serialized-moods.csv")
		let exporter = MoodExporterImpl(coordinator: container.persistentStoreCoordinator, url: url)
		var attemptedResume = false
		DependencyInjector.register([ObservedExportIO { [weak exporter] in
			guard let exporter = exporter, !attemptedResume, exporter.percentComplete() > 0 else { return }
			attemptedResume = true
			do {
				try exporter.resume()
				XCTFail("A concurrent execution must fail immediately")
			} catch {
				guard let rejection = error as? GenericError else {
					XCTFail("Unexpected concurrent-resume error: \(error)")
					return
				}
				XCTAssertTrue(rejection.description.hasPrefix("This export is already running."))
			}
		}])
		try exporter.exportData()
		XCTAssertTrue(attemptedResume); XCTAssertEqual(try Data(contentsOf: url), expected)
	}

	func testLegacyExporterNamesAndDistinctInstancesRemainAvailableThroughInjection() throws {
		DependencyInjector.register([DataExportInjectionProvider()])
		let activity = injected(ActivityExporter.self), mood = injected(MoodExporter.self), medication = injected(MedicationExporter.self)
		XCTAssertEqual(activity.dataTypePluralName, "Activities"); XCTAssertEqual(mood.dataTypePluralName, "Moods")
		XCTAssertEqual(medication.dataTypePluralName, "Medications")
		XCTAssertFalse(activity.equalTo(injected(ActivityExporter.self)))
		XCTAssertFalse(mood.equalTo(injected(MoodExporter.self)))
		XCTAssertFalse(medication.equalTo(injected(MedicationExporter.self)))
		XCTAssertTrue(medication.url.lastPathComponent.hasPrefix("Medication Dosage History "))
	}

	func testMetricContextModelMigrationPreservesMoodsSavedQueriesAndLostItems() throws {
		let modelURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("LostItems.mom")))
		let url = directory.appendingPathComponent("context-migration.sqlite")
		let old = try open(oldModel, at: url)
		let mood = NSEntityDescription.insertNewObject(forEntityName: "Mood", into: old.viewContext)
		mood.setValue(Date(), forKey: "timestamp"); mood.setValue(4.0, forKey: "rating")
		let query = NSEntityDescription.insertNewObject(forEntityName: "Query", into: old.viewContext)
		query.setValue("Existing query", forKey: "name"); query.setValue(8, forKey: "sampleTypeId")
		let event = NSEntityDescription.insertNewObject(forEntityName: "LostItemEvent", into: old.viewContext)
		event.setValue(Date(), forKey: "timestamp"); event.setValue(-1, forKey: "delta"); event.setValue("Keys", forKey: "note")
		try old.viewContext.save(); old.viewContext.reset()
		for store in old.persistentStoreCoordinator.persistentStores { try old.persistentStoreCoordinator.remove(store) }
		let migrated = try open(Self.model, at: url)
		XCTAssertEqual(try migrated.viewContext.fetch(MoodImpl.fetchRequest()).first?.rating, 4)
		XCTAssertEqual(try migrated.viewContext.fetch(StoredQuery.fetchRequest()).first?.name, "Existing query")
		XCTAssertEqual(try migrated.viewContext.fetch(LostItemEvent.fetchRequest()).first?.delta, -1)
		XCTAssertEqual(try migrated.viewContext.count(for: MetricContextEntry.fetchRequest()), 0)
		migrated.viewContext.reset()
		for store in migrated.persistentStoreCoordinator.persistentStores { try migrated.persistentStoreCoordinator.remove(store) }
	}

	@MainActor
	func testMetricContextManualDateEditsClearSecondsAndFractions() throws {
		let editor = MetricContextEditor(metric: .steps)
		editor.loadViewIfNeeded()
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		editor.startPicker.date = start; editor.startChanged()
		editor.includeEnd.isOn = true; editor.toggleEnd()
		editor.endPicker.date = start.addingTimeInterval(600); editor.endChanged(); editor.save()
		let stored = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertEqual(stored.timestamp.timeIntervalSince1970, floor(start.timeIntervalSince1970 / 60) * 60)
		XCTAssertEqual(stored.endDate?.timeIntervalSince1970, floor(start.addingTimeInterval(600).timeIntervalSince1970 / 60) * 60)
	}

	@MainActor
	func testMetricContextTogglingExistingEndPreservesItsFullPrecision() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.125)
		let end = start.addingTimeInterval(600.75)
		try MetricContextEntry.record(category: .travel, metric: .all, at: start, until: end)
		let entry = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		let editor = MetricContextEditor(entry: entry, metric: .all)
		editor.loadViewIfNeeded()
		editor.includeEnd.isOn = false; editor.toggleEnd()
		editor.includeEnd.isOn = true; editor.toggleEnd(); editor.save()
		XCTAssertEqual(entry.timestamp, start)
		XCTAssertEqual(entry.endDate, end)
	}

	@MainActor
	func testMetricContextEnablingAnEndAfterNowNeverCreatesAnEarlierBoundary() throws {
		let editor = MetricContextEditor(metric: .all)
		editor.loadViewIfNeeded()
		editor.startPicker.date = Date(timeIntervalSince1970: 0); editor.startChanged()
		let before = Date(); editor.now(); let after = Date()
		editor.includeEnd.isOn = true; editor.toggleEnd(); editor.save()
		let entry = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertGreaterThanOrEqual(entry.timestamp, before)
		XCTAssertLessThanOrEqual(entry.timestamp, after)
		// Equal boundaries are stored as a point; no invisible rounded end predates Now.
		XCTAssertNil(entry.endDate)
	}

	@MainActor
	func testMetricContextNowKeepsFullPrecision() throws {
		let editor = MetricContextEditor(metric: .all)
		editor.loadViewIfNeeded()
		editor.startPicker.date = Date(timeIntervalSince1970: 0); editor.startChanged()
		let before = Date(); editor.now(); let after = Date()
		editor.save()
		let stored = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertGreaterThanOrEqual(stored.timestamp, before)
		XCTAssertLessThanOrEqual(stored.timestamp, after)
	}

	func testMetricContextEditsAndDeletionPersistWithoutChangingOtherRecords() throws {
		let existingMood = try mood(4)
		let start = Date(timeIntervalSince1970: 1_700_000_023.125)
		let entry = try MetricContextEntry.record(category: .device, metric: .steps, at: start, note: "Charging")
		let identifier = entry.objectID
		let end = start.addingTimeInterval(600.75)
		let updated = try entry.update(category: .illness, metric: .all, at: start, until: end, note: "Resting, at home")
		XCTAssertEqual(updated.objectID, identifier)
		try reopen()
		let stored = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertEqual(stored.timestamp, start); XCTAssertEqual(stored.endDate, end)
		XCTAssertEqual(stored.category, ContextCategory.illness.rawValue)
		XCTAssertEqual(stored.metric, .all); XCTAssertEqual(stored.note, "Resting, at home")
		try stored.delete()
		try reopen()
		XCTAssertEqual(try injected(Database.self).count(MetricContextEntry.self), 0)
		XCTAssertEqual(try container.viewContext.fetch(MoodImpl.fetchRequest()).first?.rating, 4)
		_ = existingMood // Keep an unrelated pre-reopen record alive as well.
	}

	func testMetricContextRejectsInvalidDatesWithoutCreatingOrChangingRecords() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let entry = try MetricContextEntry.record(category: .travel, metric: .workouts, at: start, note: "Original")
		for value in [Double.nan, Double.infinity, -Double.infinity] {
			let invalid = Date(timeIntervalSinceReferenceDate: value)
			XCTAssertThrowsError(try MetricContextEntry.record(category: .other, metric: .all, at: invalid))
			XCTAssertThrowsError(try entry.update(category: .other, metric: .all, at: start, until: invalid))
		}
		XCTAssertThrowsError(try entry.update(category: .other, metric: .all, at: start, until: start.addingTimeInterval(-1)))
		XCTAssertEqual(entry.timestamp, start); XCTAssertNil(entry.endDate)
		XCTAssertEqual(entry.category, ContextCategory.travel.rawValue)
		XCTAssertEqual(entry.metric, .workouts); XCTAssertEqual(entry.note, "Original")
		XCTAssertEqual(try injected(Database.self).count(MetricContextEntry.self), 1)
	}

	func testMetricContextEqualBoundariesRemainPointsAndClearedNotesStayOptional() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		let entry = try MetricContextEntry.record(category: .routine, metric: .lostItems, at: start, until: start)
		XCTAssertNil(entry.endDate)
		XCTAssertEqual(entry.dates(), [.start: start])
		try entry.set(attribute: MetricContextEntry.noteAttribute, to: "Café routine")
		XCTAssertTrue(entry.matchesSearchString("CAFE"))
		XCTAssertTrue(entry.matchesSearchString("lost items"))
		try entry.set(attribute: MetricContextEntry.noteAttribute, to: nil)
		XCTAssertNil(try entry.value(of: MetricContextEntry.noteAttribute))
		XCTAssertTrue(entry.attributeValuesAreValid())
	}

	func testMetricContextNonfiniteFilterIntervalsMatchNothing() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		try MetricContextEntry.record(category: .other, metric: .all, at: start)
		let request = MetricContextEntry.request(interval: DateInterval(start: start, duration: .infinity))
		XCTAssertEqual(try injected(Database.self).count(request), 0)
	}

	func testMetricContextCategoryAndMetricRestrictionsSurviveSavedQueryReopen() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		try MetricContextEntry.record(category: .device, metric: .steps, at: start, note: "Charging")
		try MetricContextEntry.record(category: .device, metric: .workouts, at: start)
		try MetricContextEntry.record(category: .travel, metric: .steps, at: start)
		let query = try injected(QueryFactory.self).queryFor(MetricContextEntry.self)
		query.expression = AndExpression(
			EqualToSelectOneAttributeRestriction(restrictedAttribute: MetricContextEntry.categoryAttribute,
				value: ContextCategory.device.rawValue, valueAttribute: MetricContextEntry.categoryAttribute),
			EqualToSelectOneAttributeRestriction(restrictedAttribute: MetricContextEntry.metricAttribute,
				value: ContextMetric.steps.rawValue, valueAttribute: MetricContextEntry.metricAttribute))
		try dao.save(query, name: "Steps device context")
		try reopen()
		let restored = try XCTUnwrap(dao.getQueryWith(name: "Steps device context")).convert()
		var completed = false
		restored.runQuery { (result: QueryResult?, error: Error?) in
			XCTAssertNil(error)
			XCTAssertEqual(result?.samples.count, 1)
			XCTAssertEqual((result?.samples.first as? MetricContextEntry)?.note, "Charging")
			completed = true
		}
		XCTAssertTrue(completed)
	}

	@MainActor
	func testMetricContextListKeepsHistoricalPeriodBoundaries() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		try MetricContextEntry.record(category: .illness, metric: .all, at: start.addingTimeInterval(1), note: "Inside")
		try MetricContextEntry.record(category: .travel, metric: .all, at: start.addingTimeInterval(101), note: "Outside")
		let list = MetricContextViewController(metric: .steps, interval: DateInterval(start: start, duration: 100))
		list.loadViewIfNeeded(); list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 1)
		let cell = list.tableView(list.tableView, cellForRowAt: IndexPath(row: 0, section: 0))
		XCTAssertTrue(cell.textLabel?.text?.contains("Inside") == true)
		XCTAssertTrue(list.tableView(list.tableView, titleForHeaderInSection: 0)?.contains("1 entries") == true)
	}

	@MainActor
	func testMetricContextAllTimeScopeRetainsTheMetricFilter() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		try MetricContextEntry.record(category: .illness, metric: .all, at: start)
		try MetricContextEntry.record(category: .travel, metric: .steps, at: start.addingTimeInterval(-1))
		try MetricContextEntry.record(category: .device, metric: .steps, at: start.addingTimeInterval(100))
		try MetricContextEntry.record(category: .exercise, metric: .workouts, at: start)
		let list = MetricContextViewController(metric: .steps, interval: DateInterval(start: start, duration: 100))
		list.loadViewIfNeeded(); list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 1)
		let scope = try XCTUnwrap(list.tableView.tableHeaderView?.subviews.compactMap { $0 as? UISegmentedControl }.first)
		scope.selectedSegmentIndex = 1; list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 3)
		scope.selectedSegmentIndex = 0; list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 1)
	}

	@MainActor
	func testMetricContextLivePeriodIncludesAnEntryAddedAfterOpening() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		let list = MetricContextViewController(metric: .steps, interval: DateInterval(start: start, duration: 100), tracksPresent: true)
		list.loadViewIfNeeded(); list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 0)
		try MetricContextEntry.record(category: .device, metric: .steps, at: Date())
		list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 1)
	}

	@MainActor
	func testMetricContextListBoundsLoadedRowsWhileCountingEveryEntry() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_000)
		for index in 0..<201 {
			let entry = MetricContextEntry(context: container.viewContext)
			entry.timestamp = start.addingTimeInterval(Double(index))
			entry.category = ContextCategory.other.rawValue; entry.metricKey = ContextMetric.all.rawValue
			entry.note = "Entry \(index)"
		}
		try container.viewContext.save()
		let list = MetricContextViewController()
		list.loadViewIfNeeded(); list.reload()
		XCTAssertEqual(list.tableView(list.tableView, numberOfRowsInSection: 0), 200)
		XCTAssertTrue(list.tableView(list.tableView, titleForHeaderInSection: 0)?.contains("201 entries") == true)
		XCTAssertTrue(list.tableView(list.tableView, cellForRowAt: IndexPath(row: 0, section: 0)).textLabel?.text?.contains("Entry 200") == true)
	}

	@MainActor
	func testMetricContextEditorSavesSelectedCategoryMetricAndNoteToTheSameRecord() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		let entry = try MetricContextEntry.record(category: .device, metric: .steps, at: start, note: "Original")
		let editor = MetricContextEditor(entry: entry, metric: .steps)
		editor.loadViewIfNeeded()
		let categoryRow = try XCTUnwrap(ContextCategory.allCases.firstIndex(of: .illness))
		let metricRow = try XCTUnwrap(ContextMetric.allCases.firstIndex(of: .lostItems))
		editor.tableView(editor.tableView, didSelectRowAt: IndexPath(row: categoryRow, section: 0))
		editor.tableView(editor.tableView, didSelectRowAt: IndexPath(row: metricRow, section: 1))
		let cell = editor.tableView(editor.tableView, cellForRowAt: IndexPath(row: 0, section: 3))
		let note = try XCTUnwrap(cell.contentView.subviews.compactMap { $0 as? UITextView }.first)
		note.text = "Travelling, tired\nExtra context"
		var savedID: NSManagedObjectID?
		editor.onSave = { savedID = $0.objectID }
		editor.save()
		XCTAssertEqual(savedID, entry.objectID)
		XCTAssertEqual(entry.timestamp, start, "Unedited timestamps keep their precision")
		try reopen()
		let stored = try XCTUnwrap(injected(Database.self).query(MetricContextEntry.fetchRequest()).first)
		XCTAssertEqual(stored.category, ContextCategory.illness.rawValue)
		XCTAssertEqual(stored.metric, .lostItems)
		XCTAssertEqual(stored.note, "Travelling, tired\nExtra context")
	}

	@MainActor
	func testAbandoningMetricContextEditsDoesNotMutateTheStoredEntry() throws {
		let start = Date(timeIntervalSince1970: 1_700_000_023.5)
		let entry = try MetricContextEntry.record(category: .device, metric: .steps, at: start, note: "Original")
		let editor = MetricContextEditor(entry: entry, metric: .steps)
		editor.loadViewIfNeeded()
		editor.startPicker.date = start.addingTimeInterval(3600); editor.startChanged()
		editor.includeEnd.isOn = true; editor.toggleEnd()
		let cell = editor.tableView(editor.tableView, cellForRowAt: IndexPath(row: 0, section: 3))
		try XCTUnwrap(cell.contentView.subviews.compactMap { $0 as? UITextView }.first).text = "Not saved"
		XCTAssertEqual(entry.timestamp, start); XCTAssertNil(entry.endDate)
		XCTAssertEqual(entry.note, "Original")
		XCTAssertEqual(try injected(Database.self).count(MetricContextEntry.self), 1)
	}

	@MainActor
	func testActivityLevelsExplainSpecificLimitationsBesideEachMetric() {
		let controller = ActivityLevelsViewController()
		XCTAssertEqual(controller.numberOfSections(in: controller.tableView), 3)
		let footers = (0..<3).map { controller.tableView(controller.tableView, titleForFooterInSection: $0) ?? "" }
		XCTAssertTrue(footers[0].contains("time worn"))
		XCTAssertTrue(footers[1].contains("false steps"))
		XCTAssertTrue(footers[2].contains("duplicate imports"))
		XCTAssertTrue(footers[2].contains("Phone motion is not collected"))
		XCTAssertTrue(footers[2].contains("not an ADHD or restfulness score"))
	}

	@MainActor
	func testLostItemsExposeContextAndLimitationsAlongsideTheSummary() {
		let controller = LostItemsViewController()
		controller.loadViewIfNeeded()
		XCTAssertEqual(controller.tableView(controller.tableView, numberOfRowsInSection: 0), 2)
		let cell = controller.tableView(controller.tableView, cellForRowAt: IndexPath(row: 1, section: 0))
		XCTAssertEqual(cell.textLabel?.text, "Context and limitations")
		XCTAssertTrue(cell.detailTextLabel?.text?.contains("opportunities to lose or find") == true)
		XCTAssertEqual(cell.accessoryType, .disclosureIndicator)
	}


}

private final class TransferProgressProbe: NSObject, Importer, Exporter {
	let dataTypePluralName = "test records"
	let sourceName = "test source"
	let customImportMessage: String? = nil
	let lastImport: Date? = nil
	let isPaused = false
	let isCancelled = false
	var importOnlyNewData = true
	let url = URL(fileURLWithPath: "/unused-test-export")
	var progress = 0.25
	var progressReads = 0
	func percentComplete() -> Double { progressReads += 1; return progress }
	func importData(from url: URL) throws {}
	func exportData() throws {}
	func resetLastImportDate() throws {}
	func cancel() {}
	func pause() {}
	func resume() throws {}
}

final class TransferCellLifecycleTests: XCTestCase {
	@MainActor private func importCell() -> ActiveImportTableViewCell {
		let cell = ActiveImportTableViewCell()
		cell.cancelButton = UIButton()
		cell.descriptionLabel = UILabel()
		cell.progressView = UIProgressView()
		cell.percentLabel = UILabel()
		return cell
	}

	@MainActor private func exportCell() -> ActiveExportTableViewCell {
		let cell = ActiveExportTableViewCell()
		cell.cancelButton = UIButton()
		cell.descriptionLabel = UILabel()
		cell.progressView = UIProgressView()
		cell.percentLabel = UILabel()
		cell.toolbar = UIToolbar()
		return cell
	}

	@MainActor
	func testActiveTransferTimersDoNotRetainCells() {
		DependencyInjector.register([CommonInjectionProvider()])
		weak var weakImport: ActiveImportTableViewCell?
		weak var weakExport: ActiveExportTableViewCell?
		autoreleasepool {
			let importing = importCell()
			let exporting = exportCell()
			importing.importer = TransferProgressProbe()
			exporting.exporter = TransferProgressProbe()
			weakImport = importing
			weakExport = exporting
		}
		XCTAssertNil(weakImport)
		XCTAssertNil(weakExport)
	}

	@MainActor
	func testReuseReleasesTransferObjectsAndStopsPolling() {
		DependencyInjector.register([CommonInjectionProvider()])
		let importing = importCell()
		let exporting = exportCell()
		weak var weakImporter: TransferProgressProbe?
		weak var weakExporter: TransferProgressProbe?
		autoreleasepool {
			let importer = TransferProgressProbe()
			let exporter = TransferProgressProbe()
			weakImporter = importer
			weakExporter = exporter
			importing.importer = importer
			exporting.exporter = exporter
			importing.prepareForReuse()
			exporting.prepareForReuse()
		}
		XCTAssertNil(weakImporter)
		XCTAssertNil(weakExporter)
		XCTAssertNil(importing.importer)
		XCTAssertNil(exporting.exporter)
		// A stale timer must not poll a nil or recycled transfer.
		RunLoop.main.run(until: Date().addingTimeInterval(1.2))
	}

	@MainActor
	func testRebindingExportIgnoresPreviousCompletionNotification() {
		DependencyInjector.register([CommonInjectionProvider()])
		let cell = exportCell()
		let previous = TransferProgressProbe()
		let current = TransferProgressProbe()
		cell.toolbar.isHidden = true
		cell.exporter = previous
		cell.exporter = current
		NotificationCenter.default.post(name: NotificationName.backgroundExportFinished.toName(), object: previous)
		XCTAssertTrue(cell.toolbar.isHidden)
		NotificationCenter.default.post(name: NotificationName.backgroundExportFinished.toName(), object: current)
		XCTAssertFalse(cell.toolbar.isHidden)
		XCTAssertFalse(cell.cancelButton.isEnabled)
	}

	@MainActor
	func testCompletedTransfersDoNotStartPollingTimers() {
		DependencyInjector.register([CommonInjectionProvider()])
		let importing = importCell()
		let exporting = exportCell()
		let importer = TransferProgressProbe()
		let exporter = TransferProgressProbe()
		importer.progress = 1
		exporter.progress = 1
		importing.importer = importer
		exporting.exporter = exporter
		RunLoop.main.run(until: Date().addingTimeInterval(1.2))
		XCTAssertEqual(importer.progressReads, 1)
		XCTAssertEqual(exporter.progressReads, 1)
	}
}

final class ClosestItemSearchTests: XCTestCase {
	func testClosestItemEvaluatesEachDistanceOnceWithoutSorting() {
		let items = Array((0..<10_000).reversed())
		var calls = 0
		let closest = SearchUtilImpl().closestItem(to: 4_321, in: items) { item, target in
			calls += 1
			return abs(item - target)
		}
		XCTAssertEqual(closest, 4_321)
		XCTAssertEqual(calls, items.count)
		XCTAssertEqual(items.first, 9_999)
	}

	func testClosestItemPreservesFirstTieAndCallerDistanceOrdering() {
		let util = SearchUtilImpl()
		XCTAssertEqual(util.closestItem(to: 5, in: [10, 0, 20]) { abs($0 - $1) }, 10)
		XCTAssertEqual(util.closestItem(to: 5, in: [0, 10, 20]) { abs($0 - $1) }, 0)
		// The caller supplies the ordering score; do not reinterpret its sign.
		XCTAssertEqual(util.closestItem(to: 0, in: [4, -7, 2]) { item, _ in item }, -7)
		XCTAssertEqual(util.closestItem(to: 20, in: [7]) { abs($0 - $1) }, 7)
	}
}

private final class ReorderTableProbe: UITableViewController {
	var moves = [(IndexPath, IndexPath)]()
	var cellWasVisibleBeforeMove = false
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 3 }
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
		cell.textLabel?.text = "Row \(indexPath.row)"
		return cell
	}
	override func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
		let cell = tableView.cellForRow(at: source)
		cellWasVisibleBeforeMove = cell?.isHidden == false && cell?.alpha == 1
		moves.append((source, destination))
	}
}

final class ReorderGestureTests: XCTestCase {
	@MainActor private func table() -> ReorderTableProbe {
		let controller = ReorderTableProbe(style: .plain)
		controller.loadViewIfNeeded()
		controller.tableView.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
		controller.tableView.reloadData()
		controller.tableView.layoutIfNeeded()
		return controller
	}

	@MainActor private func point(_ row: Int, in controller: ReorderTableProbe) -> CGPoint {
		let rect = controller.tableView.rectForRow(at: IndexPath(row: row, section: 0))
		return CGPoint(x: rect.midX, y: rect.midY)
	}

	@MainActor
	func testLongPressOutsideRowsDoesNotStartMoveOrCrashOnLaterEvents() {
		let controller = table()
		let gesture = LongPressReorderGestureRecognizer(controller)
		let outside = CGPoint(x: 10, y: -100)
		gesture.beginDragging(at: outside)
		gesture.updateDrag(at: point(1, in: controller))
		gesture.finishDragging(at: point(1, in: controller))
		XCTAssertTrue(controller.moves.isEmpty)
	}

	@MainActor
	func testRejectedStartRemainsSafeThroughChangeAndEnd() {
		let controller = table()
		let gesture = LongPressReorderGestureRecognizer(controller, allowReorder: { _, _ in false })
		gesture.beginDragging(at: point(0, in: controller))
		gesture.updateDrag(at: point(1, in: controller))
		gesture.finishDragging(at: point(1, in: controller))
		XCTAssertTrue(controller.moves.isEmpty)
		XCTAssertFalse(controller.tableView.cellForRow(at: IndexPath(row: 0, section: 0))!.isHidden)
	}

	@MainActor
	func testCancelRestoresCellAndRemovesSnapshotWithoutMoving() {
		let controller = table()
		let gesture = LongPressReorderGestureRecognizer(controller)
		let cell = controller.tableView.cellForRow(at: IndexPath(row: 0, section: 0))!
		let originalSubviews = controller.tableView.subviews.count
		UIView.performWithoutAnimation { gesture.beginDragging(at: point(0, in: controller)) }
		gesture.updateDrag(at: point(2, in: controller))
		gesture.cancelDragging()
		XCTAssertFalse(cell.isHidden)
		XCTAssertEqual(cell.alpha, 1)
		XCTAssertEqual(controller.tableView.subviews.count, originalSubviews)
		XCTAssertTrue(controller.moves.isEmpty)
	}

	@MainActor
	func testEndOutsideRowsAndRejectedDestinationRestoreCellWithoutMoving() {
		let controller = table()
		let gesture = LongPressReorderGestureRecognizer(controller, allowReorder: { _, destination in destination?.row != 2 })
		let cell = controller.tableView.cellForRow(at: IndexPath(row: 0, section: 0))!
		for destination in [CGPoint(x: 10, y: -100), point(2, in: controller), point(0, in: controller)] {
			UIView.performWithoutAnimation { gesture.beginDragging(at: point(0, in: controller)) }
			gesture.finishDragging(at: destination)
			XCTAssertFalse(cell.isHidden)
			XCTAssertEqual(cell.alpha, 1)
		}
		XCTAssertTrue(controller.moves.isEmpty)
	}

	@MainActor
	func testSuccessfulMoveRestoresCellBeforeCallingDelegate() {
		let controller = table()
		let gesture = LongPressReorderGestureRecognizer(controller)
		UIView.performWithoutAnimation { gesture.beginDragging(at: point(0, in: controller)) }
		gesture.updateDrag(at: point(2, in: controller))
		gesture.finishDragging(at: point(2, in: controller))
		XCTAssertEqual(controller.moves.count, 1)
		XCTAssertEqual(controller.moves.first?.0, IndexPath(row: 0, section: 0))
		XCTAssertEqual(controller.moves.first?.1, IndexPath(row: 2, section: 0))
		XCTAssertTrue(controller.cellWasVisibleBeforeMove)
	}
}

private final class KeyboardDismissalProbeView: UIView {
	var endEditingCalls = 0
	override func endEditing(_ force: Bool) -> Bool {
		endEditingCalls += 1
		return true
	}
}

private final class KeyboardDismissalTap: UITapGestureRecognizer {
	var point = CGPoint.zero
	override func location(in view: UIView?) -> CGPoint { point }
}

final class KeyboardDismissalTests: XCTestCase {
	@MainActor
	func testDismissalRecognizerRejectsInteractiveTouchesBeforeRecognition() throws {
		let controller = UIViewController()
		let root = KeyboardDismissalProbeView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
		controller.view = root
		controller.hideKeyboardOnTapNonTextInput()
		let recognizer = try XCTUnwrap(root.gestureRecognizers?.first as? KeyboardDismissalGestureRecognizer)
		XCTAssertTrue(recognizer.delegate === recognizer)
		XCTAssertFalse(recognizer.cancelsTouchesInView)
		let controls: [UIView] = [UITextField(), UITextView(), UISwitch(), UIButton(type: .system), UISlider()]
		for control in controls {
			root.addSubview(control)
			XCTAssertFalse(recognizer.acceptsTouch(on: control))
			let renderingView = UIView(); control.addSubview(renderingView)
			XCTAssertFalse(recognizer.acceptsTouch(on: renderingView))
			control.removeFromSuperview()
		}
		XCTAssertTrue(recognizer.acceptsTouch(on: root))
		XCTAssertTrue(recognizer.acceptsTouch(on: nil))
	}

	@MainActor
	func testTappingInteractiveControlsAndDescendantsDoesNotDismissKeyboard() {
		let controller = UIViewController()
		let root = KeyboardDismissalProbeView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
		controller.view = root
		let tap = KeyboardDismissalTap(); root.addGestureRecognizer(tap)
		let controls: [UIControl] = [UIControl(), UISwitch(), UIButton(type: .system), UISlider(), UISegmentedControl(items: ["One", "Two"])]
		for control in controls {
			control.frame = CGRect(x: 20, y: 20, width: 200, height: 100); root.addSubview(control)
			control.layoutIfNeeded(); tap.point = CGPoint(x: 30, y: 30)
			controller.dismissKeyboard(tap)
			let renderingView = UIView(frame: CGRect(x: 5, y: 5, width: 40, height: 30))
			control.addSubview(renderingView)
			controller.dismissKeyboard(tap)
			XCTAssertEqual(root.endEditingCalls, 0)
			control.removeFromSuperview()
		}
	}

	@MainActor
	func testTappingTextControlDescendantsKeepsTheKeyboardOpen() {
		let controller = UIViewController()
		let root = KeyboardDismissalProbeView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
		controller.view = root
		let tap = KeyboardDismissalTap()
		root.addGestureRecognizer(tap)
		let controls: [UIView] = [UITextField(), UITextView()]
		for control in controls {
			control.frame = CGRect(x: 20, y: 20, width: 200, height: 100)
			root.addSubview(control)
			control.layoutIfNeeded()
			let renderingView = UIView(frame: CGRect(x: 5, y: 5, width: 40, height: 30))
			control.addSubview(renderingView)
			tap.point = CGPoint(x: 30, y: 30)
			XCTAssertTrue(root.hitTest(tap.point, with: nil) === renderingView)

			controller.dismissKeyboard(tap)

			XCTAssertEqual(root.endEditingCalls, 0)
			control.removeFromSuperview()
		}
	}

	@MainActor
	func testTappingBackgroundAndOutsideTheViewStillDismissesTheKeyboard() {
		let controller = UIViewController()
		let root = KeyboardDismissalProbeView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
		controller.view = root
		let tap = KeyboardDismissalTap()
		root.addGestureRecognizer(tap)
		for point in [CGPoint(x: 100, y: 100), CGPoint(x: -10, y: -10)] {
			tap.point = point
			controller.dismissKeyboard(tap)
		}
		XCTAssertEqual(root.endEditingCalls, 2)
	}
}

/// Counts formatter creations from the cache's Sendable factory closure.
private final class FormatterCreationCounter: @unchecked Sendable {
	private let lock = NSLock()
	/// Read and written only while holding lock.
	private var count = 0

	/// Adds one creation and returns the new total.
	func increment() -> Int { lock.withLock { count += 1; return count } }

	var value: Int { lock.withLock { count } }
}
