import XCTest
import CoreData
import Common
import DependencyInjection
@testable import Persistence
@testable import Samples

private final class MoodWheelTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self]
	let database: Database
	init(_ database: Database) { self.database = database }
	func get<T>(_ type: T.Type) throws -> T {
		guard type == Database.self else { throw NSError(domain: "MoodWheelTestProvider", code: 1) }
		return database as! T
	}
}

final class MoodWheelStorageTests: XCTestCase {
	private static let bundle = Bundle(for: MoodWheelStorageTests.self)
	private static let model = NSManagedObjectModel.mergedModel(from: [bundle])!
	private var container: NSPersistentContainer!
	private var directory: URL!
	private let timestamp = Date(timeIntervalSince1970: 1_700_000_023.125)

	override func setUpWithError() throws {
		_ = CommonInjectionProvider()
		directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		container = try open(Self.model, at: directory.appendingPathComponent("mood-wheel.sqlite"))
		register()
	}

	override func tearDownWithError() throws {
		if let container = container { try close(container) }
		container = nil
		if let directory = directory { try FileManager.default.removeItem(at: directory) }
	}

	private func open(_ model: NSManagedObjectModel, at url: URL) throws -> NSPersistentContainer {
		let value = NSPersistentContainer(name: "MoodWheelTests", managedObjectModel: model)
		let description = NSPersistentStoreDescription(url: url)
		description.shouldAddStoreAsynchronously = false
		description.shouldMigrateStoreAutomatically = true
		description.shouldInferMappingModelAutomatically = true
		value.persistentStoreDescriptions = [description]
		var failure: Error?
		value.loadPersistentStores { _, error in failure = error }
		if let failure = failure { throw failure }
		value.viewContext.automaticallyMergesChangesFromParent = true
		return value
	}

	private func close(_ value: NSPersistentContainer) throws {
		value.viewContext.reset()
		for store in value.persistentStoreCoordinator.persistentStores { try value.persistentStoreCoordinator.remove(store) }
	}

	private func register() {
		DependencyInjector.register([CommonInjectionProvider(), SamplesInjectionProvider(), MoodWheelTestProvider(DatabaseImpl(container))])
	}

	private func reopen() throws {
		let url = try XCTUnwrap(container.persistentStoreDescriptions.first?.url)
		try close(container)
		container = try open(Self.model, at: url)
		register()
	}

	private func entries() throws -> [MoodWheelEntry] {
		try MoodWheelStore.checkIns(from: timestamp.addingTimeInterval(-60), to: timestamp.addingTimeInterval(3600))
	}

	func testClockwiseWheelOrderContainsEveryNonneutralEmotionExactlyOnce() {
		let order = MoodWheelEmotion.wheelOrder
		XCTAssertEqual(order, [.joy, .interest, .confidence, .calm, .anticipation, .attraction,
			.sadness, .boredom, .fear, .anger, .surprise, .disgust])
		XCTAssertEqual(order.count, 12)
		XCTAssertEqual(Set(order).count, order.count)
		XCTAssertFalse(order.contains(.neutral))
		XCTAssertEqual(Set(order), Set(MoodWheelEmotion.allCases).subtracting([.neutral]))
	}

	func testOppositePairsAreSymmetricAndExactlyHalfAWheelApart() throws {
		let pairs: [(MoodWheelEmotion, MoodWheelEmotion)] = [
			(.joy, .sadness), (.interest, .boredom), (.confidence, .fear),
			(.calm, .anger), (.anticipation, .surprise), (.attraction, .disgust),
		]
		let order = MoodWheelEmotion.wheelOrder
		for (first, second) in pairs {
			XCTAssertEqual(first.opposite, second)
			XCTAssertEqual(second.opposite, first)
			let firstIndex = try XCTUnwrap(order.firstIndex(of: first))
			let secondIndex = try XCTUnwrap(order.firstIndex(of: second))
			XCTAssertEqual((firstIndex + 6) % 12, secondIndex, "\(first.title) and \(second.title) must face one another")
		}
		XCTAssertNil(MoodWheelEmotion.neutral.opposite)
	}

	func testExistingEmotionIdentifiersKeepTheirStoredRawValues() throws {
		let identifiers: [(MoodWheelEmotion, String)] = [
			(.joy, "joy"), (.interest, "interest"), (.calm, "calm"), (.sadness, "sadness"),
			(.fear, "fear"), (.anger, "anger"), (.disgust, "disgust"), (.surprise, "surprise"), (.neutral, "neutral"),
		]
		for (emotion, identifier) in identifiers {
			XCTAssertEqual(emotion.rawValue, identifier)
			XCTAssertEqual(MoodWheelEmotion(rawValue: identifier), emotion)
			let payload = try PropertyListSerialization.data(fromPropertyList: ["emotion": identifier, "level": emotion == .neutral ? 0 : 3],
				format: .binary, options: 0)
			XCTAssertEqual(try PropertyListDecoder().decode(MoodWheelFeeling.self, from: payload),
				MoodWheelFeeling(emotion: emotion, level: emotion == .neutral ? 0 : 3))
		}
	}

	func testExpandedFeelingsRoundTripWithoutRewritingPreviouslyStoredPayloads() throws {
		// Construct the earlier wire format directly, without the current enum encoder.
		let legacyFeelings: [[String: Any]] = [
			["emotion": "joy", "level": 1], ["emotion": "interest", "level": 2],
			["emotion": "calm", "level": 3], ["emotion": "sadness", "level": 4],
			["emotion": "fear", "level": 5], ["emotion": "anger", "level": 1],
			["emotion": "disgust", "level": 2], ["emotion": "surprise", "level": 3],
		]
		let legacyPayload = try PropertyListSerialization.data(fromPropertyList: legacyFeelings, format: .binary, options: 0)
		let neutralPayload = try PropertyListSerialization.data(fromPropertyList: [["emotion": "neutral", "level": 0]],
			format: .binary, options: 0)
		let oldNote = "  Earlier mixed feelings\nKeep this note 🧠  "
		let old = NSEntityDescription.insertNewObject(forEntityName: "MoodWheelCheckIn", into: container.viewContext)
		old.setValue(timestamp, forKey: "timestamp")
		old.setValue(legacyPayload, forKey: "feelingsData")
		old.setValue(oldNote, forKey: "note")
		let neutral = NSEntityDescription.insertNewObject(forEntityName: "MoodWheelCheckIn", into: container.viewContext)
		neutral.setValue(timestamp.addingTimeInterval(30), forKey: "timestamp")
		neutral.setValue(neutralPayload, forKey: "feelingsData")
		try container.viewContext.save()
		let oldIdentity = old.objectID.uriRepresentation(), neutralIdentity = neutral.objectID.uriRepresentation()
		let expanded = MoodWheelDraft(feelings: [.init(emotion: .confidence, level: 1),
			.init(emotion: .anticipation, level: 2), .init(emotion: .attraction, level: 4), .init(emotion: .boredom, level: 5)],
			note: "  A new combination\nStill independently rated  ")
		let created = try MoodWheelStore.save(expanded, at: timestamp.addingTimeInterval(60))
		let createdIdentity = created.id.uriRepresentation()

		try reopen()
		let values = try entries()
		XCTAssertEqual(values.count, 3)
		let restored = try XCTUnwrap(values.first { $0.id.uriRepresentation() == createdIdentity })
		XCTAssertEqual(restored.draft, expanded)
		XCTAssertEqual(restored.date, timestamp.addingTimeInterval(60))
		let earlier = try XCTUnwrap(values.first { $0.id.uriRepresentation() == oldIdentity })
		XCTAssertEqual(earlier.date, timestamp)
		XCTAssertEqual(earlier.draft.note, oldNote)
		XCTAssertEqual(earlier.draft.feelings, [.init(emotion: .joy, level: 1), .init(emotion: .interest, level: 2),
			.init(emotion: .calm, level: 3), .init(emotion: .sadness, level: 4), .init(emotion: .fear, level: 5),
			.init(emotion: .anger, level: 1), .init(emotion: .disgust, level: 2), .init(emotion: .surprise, level: 3)])
		let earlierNeutral = try XCTUnwrap(values.first { $0.id.uriRepresentation() == neutralIdentity })
		XCTAssertEqual(earlierNeutral.date, timestamp.addingTimeInterval(30))
		XCTAssertEqual(earlierNeutral.draft, MoodWheelDraft(feelings: [.init(emotion: .neutral, level: 0)]))
		let rawRecords = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "MoodWheelCheckIn"))
		XCTAssertEqual(rawRecords.first { $0.objectID.uriRepresentation() == oldIdentity }?.value(forKey: "feelingsData") as? Data,
			legacyPayload)
		XCTAssertEqual(rawRecords.first { $0.objectID.uriRepresentation() == neutralIdentity }?.value(forKey: "feelingsData") as? Data,
			neutralPayload)
	}

	func testValidationRejectsEmptyDuplicateAndInvalidLevelsWithoutSavingPartialRecords() throws {
		let invalid = [
			MoodWheelDraft(),
			MoodWheelDraft(feelings: [.init(emotion: .joy, level: 1), .init(emotion: .joy, level: 4)]),
			MoodWheelDraft(feelings: [.init(emotion: .anger, level: -1)]),
			MoodWheelDraft(feelings: [.init(emotion: .calm, level: 0)]),
			MoodWheelDraft(feelings: [.init(emotion: .fear, level: 6)]),
			MoodWheelDraft(feelings: [.init(emotion: .neutral, level: 1)]),
			MoodWheelDraft(feelings: [.init(emotion: .neutral, level: 0), .init(emotion: .sadness, level: 3)]),
		]
		for draft in invalid {
			XCTAssertThrowsError(try draft.validate())
			XCTAssertThrowsError(try MoodWheelStore.save(draft, at: timestamp))
		}
		XCTAssertTrue(try entries().isEmpty)
		XCTAssertNoThrow(try MoodWheelDraft(feelings: [.init(emotion: .neutral, level: 0)]).validate())
		for emotion in MoodWheelEmotion.allCases where emotion != .neutral {
			XCTAssertNoThrow(try MoodWheelDraft(feelings: [.init(emotion: emotion, level: 1)]).validate())
			XCTAssertNoThrow(try MoodWheelDraft(feelings: [.init(emotion: emotion, level: 5)]).validate())
		}
	}

	func testMixedIndependentLevelsAndNotesRoundTripThenEditAndDeleteOnlyTheSelectedRecord() throws {
		let draft = MoodWheelDraft(feelings: [.init(emotion: .joy, level: 1), .init(emotion: .sadness, level: 5),
			.init(emotion: .calm, level: 2)], note: "  Mixed, \"feelings\"\nKeep this note 🧠  ")
		let saved = try MoodWheelStore.save(draft, at: timestamp), identity = saved.id.uriRepresentation()
		let otherDraft = MoodWheelDraft(feelings: [.init(emotion: .neutral, level: 0)])
		let other = try MoodWheelStore.save(otherDraft, at: timestamp.addingTimeInterval(60))
		let otherIdentity = other.id.uriRepresentation()
		XCTAssertFalse(saved.id.isTemporaryID); XCTAssertEqual(saved.date, timestamp); XCTAssertEqual(saved.draft, draft)

		try reopen()
		let restored = try XCTUnwrap(entries().first { $0.id.uriRepresentation() == identity })
		XCTAssertEqual(restored.date, timestamp); XCTAssertEqual(restored.draft, draft)
		var revised = restored.draft
		revised.feelings = [.init(emotion: .interest, level: 4), .init(emotion: .fear, level: 2)]
		revised.note = "Revised without replacing its original date"
		let updated = try MoodWheelStore.save(revised, editing: restored, at: timestamp.addingTimeInterval(120))
		XCTAssertEqual(updated.id.uriRepresentation(), identity); XCTAssertEqual(updated.date, timestamp)
		try reopen()
		let values = try entries(), persisted = try XCTUnwrap(values.first { $0.id.uriRepresentation() == identity })
		XCTAssertEqual(values.count, 2); XCTAssertEqual(persisted.draft, revised); XCTAssertEqual(persisted.date, timestamp)
		XCTAssertEqual(values.first { $0.id.uriRepresentation() == otherIdentity }?.draft, otherDraft)

		try MoodWheelStore.delete(persisted)
		try reopen()
		let remaining = try entries()
		XCTAssertEqual(remaining.count, 1); XCTAssertEqual(remaining.first?.id.uriRepresentation(), otherIdentity)
		XCTAssertEqual(remaining.first?.draft, otherDraft); XCTAssertEqual(remaining.first?.date, other.date)
	}

	func testDateRangeIsHalfOpenAndReturnsNewestFirst() throws {
		let draft = MoodWheelDraft(feelings: [.init(emotion: .surprise, level: 3)])
		_ = try MoodWheelStore.save(draft, at: timestamp.addingTimeInterval(-0.125))
		let first = try MoodWheelStore.save(draft, at: timestamp)
		let latest = try MoodWheelStore.save(draft, at: timestamp.addingTimeInterval(59.875))
		_ = try MoodWheelStore.save(draft, at: timestamp.addingTimeInterval(60))
		let values = try MoodWheelStore.checkIns(from: timestamp, to: timestamp.addingTimeInterval(60))
		XCTAssertEqual(values.map { $0.id }, [latest.id, first.id])
		XCTAssertTrue(try MoodWheelStore.checkIns(from: timestamp, to: timestamp).isEmpty)
	}

	func testStaleAndDeletedSnapshotsCannotOverwriteOrDeleteANewerCheckIn() throws {
		let original = MoodWheelDraft(feelings: [.init(emotion: .joy, level: 2)], note: "Original")
		let saved = try MoodWheelStore.save(original, at: timestamp)
		let revised = MoodWheelDraft(feelings: [.init(emotion: .disgust, level: 4)], note: "Newer saved edit")
		let updated = try MoodWheelStore.save(revised, editing: saved)
		XCTAssertThrowsError(try MoodWheelStore.save(original, editing: saved))
		XCTAssertThrowsError(try MoodWheelStore.delete(saved))
		XCTAssertEqual(try entries(), [updated])
		try MoodWheelStore.delete(updated)
		XCTAssertThrowsError(try MoodWheelStore.save(revised, editing: updated))
		XCTAssertThrowsError(try MoodWheelStore.delete(updated))
		XCTAssertTrue(try entries().isEmpty)
	}

	func testAdditiveMigrationPreservesExistingNumericMoodAndKeepsWheelRecordsSeparate() throws {
		let modelURL = try XCTUnwrap(Self.bundle.url(forResource: "Introspective", withExtension: "momd"))
		let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("StressCheckIns.mom")))
		for entity in oldModel.entities {
			XCTAssertEqual(Self.model.entitiesByName[entity.name!]?.versionHash, entity.versionHash)
		}
		let url = directory.appendingPathComponent("migration.sqlite"), old = try open(oldModel, at: url)
		let mood = NSEntityDescription.insertNewObject(forEntityName: "Mood", into: old.viewContext)
		let healthID = UUID().uuidString
		mood.setValue(timestamp, forKey: "timestamp"); mood.setValue("America/New_York", forKey: "timestampTimeZoneId")
		mood.setValue(3.5, forKey: "rating"); mood.setValue(-1.0, forKey: "minRating"); mood.setValue(6.0, forKey: "maxRating")
		mood.setValue("Keep the numeric mood", forKey: "note"); mood.setValue(healthID, forKey: "healthKitUUID")
		mood.setValue(0, forKey: "source")
		try old.viewContext.save()
		let identity = mood.objectID.uriRepresentation()
		try close(old); try close(container)
		container = try open(Self.model, at: url)
		register()
		XCTAssertTrue(try entries().isEmpty, "Migrating numeric moods must not invent wheel selections")
		let wheelDraft = MoodWheelDraft(feelings: [.init(emotion: .sadness, level: 2), .init(emotion: .interest, level: 5)])
		_ = try MoodWheelStore.save(wheelDraft, at: timestamp)
		try reopen()

		let moods = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "Mood"))
		let kept = try XCTUnwrap(moods.first)
		XCTAssertEqual(moods.count, 1); XCTAssertEqual(kept.objectID.uriRepresentation(), identity)
		XCTAssertEqual(kept.value(forKey: "timestamp") as? Date, timestamp)
		XCTAssertEqual(kept.value(forKey: "timestampTimeZoneId") as? String, "America/New_York")
		XCTAssertEqual(kept.value(forKey: "rating") as? Double, 3.5)
		XCTAssertEqual(kept.value(forKey: "minRating") as? Double, -1); XCTAssertEqual(kept.value(forKey: "maxRating") as? Double, 6)
		XCTAssertEqual(kept.value(forKey: "note") as? String, "Keep the numeric mood")
		XCTAssertEqual(kept.value(forKey: "healthKitUUID") as? String, healthID); XCTAssertEqual(kept.value(forKey: "source") as? Int16, 0)
		XCTAssertEqual(try entries().map { $0.draft }, [wheelDraft])
	}
}
