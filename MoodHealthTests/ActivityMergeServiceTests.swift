import XCTest
import CoreData
import Common
import DependencyInjection
@testable import Persistence
@testable import Samples
import Settings

private final class MergeTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self, Settings.self]
	let database: Database
	let settings: Settings
	init(database: Database, settings: Settings) { self.database = database; self.settings = settings }
	func get<T>(_ type: T.Type) throws -> T {
		if type == Database.self { return database as! T }
		if type == Settings.self { return settings as! T }
		throw GenericError("Unexpected activity merge dependency")
	}
}

private final class MergeFailingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		throw NSError(domain: "ActivityMergeWriteFailure", code: 1)
	}
}

private final class MergeCountingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		try super.save()
	}
}

private final class MergeDisplayShift: CoreDataSampleUtil, InjectionProvider {
	let types: [Any.Type] = [CoreDataSampleUtil.self]
	func get<T>(_ type: T.Type) throws -> T { self as! T }
	func convertTimeZoneIfApplicable(for date: Date, timeZoneId: String?) -> Date {
		date.addingTimeInterval(2 * 86400)
	}
}

final class ActivityMergeServiceTests: XCTestCase {
	private static let model = NSManagedObjectModel.mergedModel(from: [Bundle(for: ActivityMergeServiceTests.self)])!
	private var container: NSPersistentContainer!
	private var directory: URL!
	private var settings: SettingsImpl!
	private let now = Date(timeIntervalSince1970: 1_700_000_023.875)
	private var start: Date { now.addingTimeInterval(-7200.75) }
	private var boundary: Date { now.addingTimeInterval(-3600.5) }
	private var end: Date { now.addingTimeInterval(-600.125) }

	private struct StoredActivity: Equatable {
		var id: String
		let definitionID: String
		let start: Date
		let startSetAt: Date?
		let startZone: String?
		let end: Date?
		let endSetAt: Date?
		let endZone: String?
		let note: String?
		let source: Int16
		let tagIDs: Set<String>
	}

	override func setUpWithError() throws {
		_ = CommonInjectionProvider()
		directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try openStore()
	}

	override func tearDownWithError() throws {
		if container != nil { try closeStore() }
		settings = nil
		if let directory = directory { try FileManager.default.removeItem(at: directory) }
	}

	private func openStore() throws {
		container = NSPersistentContainer(name: "ActivityMergeServiceTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("merge.sqlite"))
		description.shouldAddStoreAsynchronously = false
		container.persistentStoreDescriptions = [description]
		var failure: Error?
		container.loadPersistentStores { _, error in failure = error }
		if let failure = failure { throw failure }
		container.viewContext.automaticallyMergesChangesFromParent = true
		settings = try container.viewContext.fetch(SettingsImpl.fetchRequest()).first
		if settings == nil {
			settings = SettingsImpl(entity: try entity(SettingsImpl.entityName), insertInto: container.viewContext)
			try container.viewContext.save()
		}
		settings.setAutoIgnoreEnabled(false)
		DependencyInjector.register([CommonInjectionProvider(), SamplesInjectionProvider(),
			MergeTestProvider(database: DatabaseImpl(container), settings: settings)])
	}

	private func closeStore() throws {
		container.viewContext.reset()
		for store in container.persistentStoreCoordinator.persistentStores {
			try container.persistentStoreCoordinator.remove(store)
		}
		container = nil
	}

	private func entity(_ name: String) throws -> NSEntityDescription {
		try XCTUnwrap(NSEntityDescription.entity(forEntityName: name, in: container.viewContext))
	}
	private func id(_ value: NSManagedObject) -> String { value.objectID.uriRepresentation().absoluteString }
	private func definition(_ name: String, autoNote: Bool = false) throws -> ActivityDefinition {
		let value = ActivityDefinition(entity: try entity(ActivityDefinition.entityName), insertInto: container.viewContext)
		value.name = name; value.recordScreenIndex = 0; value.autoNote = autoNote; value.setSource(.introspective)
		try container.viewContext.save()
		return value
	}
	private func activity(_ definition: ActivityDefinition, from: Date? = nil, to: Date? = nil,
		note: String? = nil) throws -> Activity {
		let value = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
		value.definition = definition; value.setSource(.introspective)
		value.start = from ?? start; value.startSetAt = now.addingTimeInterval(-120)
		value.end = to; value.endSetAt = to == nil ? nil : now.addingTimeInterval(-60)
		value.note = note
		try container.viewContext.save()
		return value
	}
	private func tag(_ name: String, on value: Activity) throws -> Tag {
		let result = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext)
		result.name = name; value.addToTags(result)
		try container.viewContext.save()
		return result
	}
	private func independentContext() -> NSManagedObjectContext {
		let value = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
		value.persistentStoreCoordinator = container.persistentStoreCoordinator
		value.mergePolicy = NSMergePolicy(merge: .errorMergePolicyType)
		return value
	}
	private func object<T: NSManagedObject>(_ identifier: String, type: T.Type,
		in context: NSManagedObjectContext) throws -> T {
		let coordinator = try XCTUnwrap(context.persistentStoreCoordinator)
		let objectID = try XCTUnwrap(coordinator.managedObjectID(forURIRepresentation: XCTUnwrap(URL(string: identifier))))
		let request = NSFetchRequest<T>(entityName: try XCTUnwrap(objectID.entity.name))
		request.predicate = NSPredicate(format: "SELF == %@", objectID)
		request.fetchLimit = 1
		return try XCTUnwrap(context.fetch(request).first)
	}
	private func mutate(_ identifier: String, _ body: (Activity, NSManagedObjectContext) throws -> Void) throws {
		let writer = independentContext(); defer { writer.reset() }
		try body(object(identifier, type: Activity.self, in: writer), writer)
		try writer.save()
	}
	private func stored() throws -> [StoredActivity] {
		let reader = independentContext(); defer { reader.reset() }
		return try reader.fetch(Activity.fetchRequest()).map { value in
			StoredActivity(id: id(value), definitionID: id(value.definition), start: value.storedStartDate,
				startSetAt: value.value(forKey: "startDateSetAt") as? Date,
				startZone: value.value(forKey: "startDateTimeZoneId") as? String,
				end: value.storedEndDate, endSetAt: value.value(forKey: "endDateSetAt") as? Date,
				endZone: value.value(forKey: "endDateTimeZoneId") as? String, note: value.note,
				source: value.source, tagIDs: Set(value.tagsArray().map(id)))
		}.sorted { $0.id < $1.id }
	}
	private func state(_ identifier: String) throws -> StoredActivity {
		try XCTUnwrap(stored().first { $0.id == identifier })
	}
	private func choice(_ first: Activity, _ second: Activity) throws -> ActivityMergeSnapshot {
		try XCTUnwrap(ActivityMergeService.choices(activityID: id(first), asOf: now).first {
			$0.firstID == id(first) && $0.secondID == id(second)
		})
	}
	private func token(_ result: ActivityUndoableRecordingResult) throws -> ActivityRecordingUndoToken {
		XCTAssertTrue(result.recording.didChange)
		return try XCTUnwrap(result.undoToken)
	}
	private func withoutID(_ value: StoredActivity) -> StoredActivity {
		var result = value; result.id = ""
		return result
	}

	func testChoicesFindBothExactNeighborsAcrossCalendarDayBoundaries() throws {
		let work = try definition("Work")
		let previousStart = start.addingTimeInterval(-86400.125)
		let first = try activity(work, from: previousStart, to: start)
		let middle = try activity(work, to: boundary)
		let last = try activity(work, from: boundary, to: end)
		let choices = try ActivityMergeService.choices(activityID: id(middle), asOf: now)
		XCTAssertEqual(choices.count, 2)
		XCTAssertTrue(choices.contains { $0.firstID == id(first) && $0.secondID == id(middle) })
		XCTAssertTrue(choices.contains { $0.firstID == id(middle) && $0.secondID == id(last) })
		let fromLast = try ActivityMergeService.choices(activityID: id(last), asOf: now)
		XCTAssertEqual(fromLast.count, 1)
		XCTAssertEqual(fromLast.first?.firstID, id(middle)); XCTAssertEqual(fromLast.first?.secondID, id(last))
	}

	func testAnyFractionalGapOrOverlapIsExcludedRatherThanRoundedIntoAdjacency() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		_ = try activity(work, from: boundary.addingTimeInterval(0.125), to: end)
		_ = try activity(work, from: boundary.addingTimeInterval(-0.125), to: end)
		_ = try activity(work, from: boundary.addingTimeInterval(1), to: end)
		XCTAssertTrue(try ActivityMergeService.choices(activityID: id(first), asOf: now).isEmpty)
	}

	func testDifferentDefinitionSourceAndInvalidFutureIntervalsAreNotChoices() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		_ = try activity(definition("Work with another identity"), from: boundary, to: end)
		let imported = try activity(work, from: boundary, to: end)
		imported.setSource(.aTracker); try container.viewContext.save()
		_ = try activity(work, from: boundary, to: boundary)
		_ = try activity(work, from: boundary, to: boundary.addingTimeInterval(-1))
		_ = try activity(work, from: boundary, to: now.addingTimeInterval(1))
		XCTAssertTrue(try ActivityMergeService.choices(activityID: id(first), asOf: now).isEmpty)
		let justStarted = try definition("Just started")
		let endingNow = try activity(justStarted, to: now)
		_ = try activity(justStarted, from: now)
		XCTAssertTrue(try ActivityMergeService.choices(activityID: id(endingNow), asOf: now).isEmpty)
	}

	func testCompletedMergePreservesExactOuterMetadataAndUnionTagsAfterSQLiteReopen() throws {
		let work = try definition("Imported")
		let first = try activity(work, to: boundary, note: "  First note\n"), firstID = id(first)
		let second = try activity(work, from: boundary, to: end, note: "Second note  "), secondID = id(second)
		let a = try tag("Alpha", on: first), b = try tag("Beta", on: second)
		let tagIDs = Set([id(a), id(b)])
		second.addToTags(a)
		for value in [first, second] { value.setSource(.aTracker) }
		first.setValue(nil, forKey: "startDateSetAt")
		first.setValue("Asia/Tokyo", forKey: "startDateTimeZoneId")
		second.setValue(now.addingTimeInterval(-0.125), forKey: "endDateSetAt")
		second.setValue(nil, forKey: "endDateTimeZoneId")
		try container.viewContext.save()
		let beforeFirst = try state(firstID), beforeSecond = try state(secondID)
		let preview = try choice(first, second)
		XCTAssertEqual(preview.start, start); XCTAssertEqual(preview.boundary, boundary); XCTAssertEqual(preview.end, end)
		XCTAssertEqual(preview.firstNote, "  First note\n"); XCTAssertEqual(preview.secondNote, "Second note  ")
		XCTAssertEqual(preview.mergedNote, "  First note\n\n\nSecond note  ")
		XCTAssertEqual(Set(preview.tagNames), ["Alpha", "Beta"])
		let result = try ActivityMergeService.merge(preview, recordedAt: now)
		XCTAssertEqual(result.recording.stoppedActivityIDs, [secondID])
		XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		try closeStore(); try openStore()
		XCTAssertEqual(try stored().count, 1)
		let merged = try state(firstID)
		XCTAssertEqual(merged.definitionID, beforeFirst.definitionID); XCTAssertEqual(merged.source, beforeFirst.source)
		XCTAssertEqual(merged.start, beforeFirst.start); XCTAssertEqual(merged.startSetAt, beforeFirst.startSetAt)
		XCTAssertEqual(merged.startZone, beforeFirst.startZone); XCTAssertEqual(merged.end, beforeSecond.end)
		XCTAssertEqual(merged.endSetAt, beforeSecond.endSetAt); XCTAssertEqual(merged.endZone, beforeSecond.endZone)
		XCTAssertEqual(merged.note, preview.mergedNote); XCTAssertEqual(merged.tagIDs, tagIDs)
	}

	func testRunningMergeKeepsTheFirstIdentityRunningAndLeavesOtherTimersAlone() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary), firstID = id(first)
		let second = try activity(work, from: boundary), secondID = id(second)
		let concurrent = try activity(work, from: start.addingTimeInterval(1), note: "Other Work")
		let music = try activity(definition("Music"), note: "Independent")
		let concurrentBefore = try state(id(concurrent)), musicBefore = try state(id(music))
		let result = try ActivityMergeService.merge(choice(first, second), recordedAt: now)
		XCTAssertEqual(result.recording.startedActivityID, firstID)
		XCTAssertEqual(result.recording.stoppedActivityIDs, [secondID])
		XCTAssertEqual(try stored().count, 3)
		let merged = try state(firstID)
		XCTAssertEqual(merged.start, start); XCTAssertNil(merged.end)
		XCTAssertNil(merged.endSetAt); XCTAssertNil(merged.endZone)
		XCTAssertEqual(try state(id(concurrent)), concurrentBefore); XCTAssertEqual(try state(id(music)), musicBefore)
	}

	func testNotesKeepVerbatimChronologicalContentAndDeduplicateOnlyExactEquality() throws {
		let cases: [(String?, String?, String?)] = [
			(nil, nil, nil), (nil, "", ""), ("", nil, ""), ("", "", ""),
			("Same", "Same", "Same"), (nil, "Keep second", "Keep second"), ("Keep first", "", "Keep first"),
			(" a ", "a", " a \n\na"), ("\n", " ", "\n\n\n "),
		]
		for (index, input) in cases.enumerated() {
			let work = try definition("Notes \(index)")
			let first = try activity(work, to: boundary, note: input.0)
			let second = try activity(work, from: boundary, to: end, note: input.1)
			let preview = try choice(first, second)
			XCTAssertEqual(preview.mergedNote, input.2)
			_ = try ActivityMergeService.merge(preview, recordedAt: now)
			XCTAssertEqual(try state(id(first)).note, input.2)
		}
	}

	func testUndoRestoresBothCompletedPayloadsUnderANewSecondIdentity() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary, note: "First"), firstID = id(first)
		let second = try activity(work, from: boundary, to: end, note: "Second"), secondID = id(second)
		_ = try tag("Only first", on: first); _ = try tag("Only second", on: second)
		let beforeFirst = try state(firstID), beforeSecond = try state(secondID)
		let result = try ActivityMergeService.merge(choice(first, second), recordedAt: now), receipt = try token(result)
		try closeStore(); try openStore()
		_ = try ActivityQuickRecorder.undo(receipt)
		let restored = try stored()
		XCTAssertEqual(restored.count, 2); XCTAssertEqual(try state(firstID), beforeFirst)
		let later = try XCTUnwrap(restored.first { $0.id != firstID })
		XCTAssertNotEqual(later.id, secondID); XCTAssertEqual(withoutID(later), withoutID(beforeSecond))
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt))
	}

	func testUndoRunningMergeRestoresTheSecondTimerAndItsOldStopActionRemainsStale() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary), firstID = id(first)
		let second = try activity(work, from: boundary, note: "Running"), secondID = id(second)
		let beforeFirst = try state(firstID), beforeSecond = try state(secondID)
		let result = try ActivityMergeService.merge(choice(first, second), recordedAt: now)
		let undone = try ActivityQuickRecorder.undo(token(result)), restoredID = try XCTUnwrap(undone.startedActivityID)
		XCTAssertNotEqual(restoredID, secondID); XCTAssertEqual(try state(firstID), beforeFirst)
		XCTAssertEqual(withoutID(try state(restoredID)), withoutID(beforeSecond))
		let afterUndo = try stored()
		let stale = try ActivityQuickRecorder.stop(activityID: secondID, at: now, recordedAt: now)
		XCTAssertFalse(stale.didChange); XCTAssertEqual(try stored(), afterUndo)
		XCTAssertNil(try state(restoredID).end)
	}

	func testExplicitShortMergeBypassesAutoIgnoreAndDoesNotRequestAutoNote() throws {
		settings.setAutoIgnoreEnabled(true); settings.setAutoIgnoreSeconds(60)
		let work = try definition("Short", autoNote: true)
		let first = try activity(work, from: now.addingTimeInterval(-10), to: now.addingTimeInterval(-6))
		let second = try activity(work, from: now.addingTimeInterval(-6), to: now.addingTimeInterval(-2))
		let result = try ActivityMergeService.merge(choice(first, second), recordedAt: now)
		XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try stored().count, 1)
		let merged = try state(id(first))
		XCTAssertEqual(try XCTUnwrap(merged.end).timeIntervalSince(merged.start), 8)
	}

	func testLegacyDisplayConversionCannotShiftAdjacencyOrTheMergedOuterBounds() throws {
		let work = try definition("Legacy"), first = try activity(work, to: boundary), firstID = id(first)
		let second = try activity(work, from: boundary, to: end)
		for value in [first, second] {
			for key in ["startDateSetAt", "startDateTimeZoneId", "endDateSetAt", "endDateTimeZoneId"] { value.setValue(nil, forKey: key) }
		}
		try container.viewContext.save()
		DependencyInjector.register([MergeDisplayShift()])
		XCTAssertGreaterThan(first.start, now)
		let preview = try choice(first, second)
		XCTAssertEqual(preview.start, start); XCTAssertEqual(preview.boundary, boundary); XCTAssertEqual(preview.end, end)
		_ = try ActivityMergeService.merge(preview, recordedAt: now)
		let merged = try state(firstID)
		XCTAssertEqual(merged.start, start); XCTAssertEqual(merged.end, end)
		XCTAssertNil(merged.startSetAt); XCTAssertNil(merged.startZone); XCTAssertNil(merged.endSetAt); XCTAssertNil(merged.endZone)
	}

	func testChoiceRefreshUsesCurrentSavedNamesNeighborsAndDoesNotSaveUnrelatedDrafts() throws {
		let work = try definition("Old work"), first = try activity(work, to: boundary), firstID = id(first)
		let second = try activity(work, from: boundary, to: end), secondID = id(second)
		let writer = independentContext(); defer { writer.reset() }
		try object(id(work), type: ActivityDefinition.self, in: writer).name = "Renamed work"
		try writer.save()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let before = try stored()
		let preview = try XCTUnwrap(ActivityMergeService.choices(activityID: firstID, asOf: now).first)
		XCTAssertEqual(preview.name, "Renamed work"); XCTAssertEqual(try stored(), before)
		XCTAssertTrue(pending.isInserted); XCTAssertTrue(container.viewContext.hasChanges)
		try mutate(secondID) { value, _ in value.start = self.boundary.addingTimeInterval(0.125) }
		XCTAssertTrue(try ActivityMergeService.choices(activityID: firstID, asOf: now).isEmpty)
		let reader = independentContext(); defer { reader.reset() }
		XCTAssertEqual(try reader.count(for: Tag.fetchRequest()), 0)
	}

	func testSavedChangesToEitherRecordRefuseTheOldPreviewAndPreserveNewHistory() throws {
		for firstHalf in [true, false] {
			for kind in ["note", "boundary", "metadata", "source", "tags"] {
				let work = try definition("\(firstHalf)-\(kind)")
				let first = try activity(work, to: boundary), second = try activity(work, from: boundary, to: end)
				let preview = try choice(first, second), editedID = id(firstHalf ? first : second)
				try mutate(editedID) { value, context in
					switch kind {
					case "note": value.note = "Saved later"
					case "boundary": value.setValue(value.storedStartDate.addingTimeInterval(0.125), forKey: "startDate")
					case "metadata": value.setValue(nil, forKey: "endDateSetAt")
					case "source": value.setSource(.aTracker)
					default:
						let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Tag.entityName, in: context))
						let tag = Tag(entity: entity, insertInto: context); tag.name = "Saved tag"; value.addToTags(tag)
					}
				}
				let newer = try stored()
				XCTAssertThrowsError(try ActivityMergeService.merge(preview, recordedAt: now))
				XCTAssertEqual(try stored(), newer)
			}
		}
	}

	func testDeletionOfEitherRecordOrRequiredReferenceRefusesTheSavedPreview() throws {
		for kind in ["first", "second", "definition", "tag"] {
			let work = try definition("Delete \(kind)")
			let first = try activity(work, to: boundary), second = try activity(work, from: boundary, to: end)
			let originalTag = try tag("Delete tag \(kind)", on: first)
			let preview = try choice(first, second), writer = independentContext(); defer { writer.reset() }
			switch kind {
			case "first": writer.delete(try object(id(first), type: Activity.self, in: writer))
			case "second": writer.delete(try object(id(second), type: Activity.self, in: writer))
			case "definition": writer.delete(try object(id(work), type: ActivityDefinition.self, in: writer))
			default: writer.delete(try object(id(originalTag), type: Tag.self, in: writer))
			}
			try writer.save()
			let newer = try stored()
			XCTAssertThrowsError(try ActivityMergeService.merge(preview, recordedAt: now)); XCTAssertEqual(try stored(), newer)
		}
	}

	func testPendingEditsToEitherRecordAreNotSavedOrDiscardedByMerge() throws {
		for firstHalf in [true, false] {
			let work = try definition("Pending \(firstHalf)")
			let first = try activity(work, to: boundary), second = try activity(work, from: boundary, to: end)
			let preview = try choice(first, second), before = try stored(), pending = firstHalf ? first : second
			pending.note = "Pending text"
			XCTAssertThrowsError(try ActivityMergeService.merge(preview, recordedAt: now))
			XCTAssertEqual(pending.note, "Pending text"); XCTAssertTrue(container.viewContext.hasChanges)
			XCTAssertEqual(try stored(), before)
			container.viewContext.rollback()
		}
	}

	func testMergePreservesUnrelatedPendingEditsIncludingSharedInverseCollections() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		let second = try activity(work, from: boundary, to: end), shared = try tag("Shared", on: first)
		let other = try activity(definition("Music"), note: "Saved music"), otherID = id(other)
		let preview = try choice(first, second)
		other.note = "Pending music"
		let pending = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
		pending.definition = work; pending.start = now; pending.note = "Pending Work"; pending.addToTags(shared)
		_ = try ActivityMergeService.merge(preview, recordedAt: now)
		XCTAssertEqual(try stored().count, 2); XCTAssertEqual(try state(otherID).note, "Saved music")
		XCTAssertEqual(other.note, "Pending music"); XCTAssertTrue(pending.isInserted)
		XCTAssertTrue(container.viewContext.hasChanges)
		XCTAssertFalse(try stored().contains { $0.note == "Pending Work" })
	}

	func testFailedMergeSaveRollsBackBothRecordsAndCannotPublishAnUndoReceipt() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		let second = try activity(work, from: boundary, to: end)
		let preview = try choice(first, second), before = try stored()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let writer = MergeFailingContext(concurrencyType: .mainQueueConcurrencyType)
		var published: ActivityUndoableRecordingResult?
		do {
			published = try ActivityMergeService.merge(preview, recordedAt: now, contextFactory: { writer })
			XCTFail("A failed merge must throw")
		} catch { XCTAssertEqual((error as NSError).domain, "ActivityMergeWriteFailure") }
		XCTAssertNil(published); XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges)
		XCTAssertEqual(try stored(), before); XCTAssertTrue(pending.isInserted)
		try container.viewContext.save()
		XCTAssertEqual(try stored(), before)
		_ = try ActivityMergeService.merge(preview, recordedAt: now)
		XCTAssertEqual(try stored().count, 1)
	}

	func testMergeAndUndoEachPublishAfterOneAtomicSaveAndFailedUndoCanBeRetried() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		let second = try activity(work, from: boundary, to: end)
		let preview = try choice(first, second), beforeFirst = try state(id(first)), beforeSecond = try state(id(second))
		var counts: [Int] = []
		let observer = NotificationCenter.default.addObserver(forName: .activityRecordingChanged, object: nil, queue: nil) { _ in
			if let count = try? self.stored().count { counts.append(count) }
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		let writer = MergeCountingContext(concurrencyType: .mainQueueConcurrencyType)
		let result = try ActivityMergeService.merge(preview, recordedAt: now, contextFactory: { writer }), receipt = try token(result)
		XCTAssertEqual(writer.saveAttempts, 1); XCTAssertEqual(counts, [1])
		let afterMerge = try stored(), failure = MergeFailingContext(concurrencyType: .mainQueueConcurrencyType)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt, contextFactory: { failure }))
		XCTAssertEqual(failure.saveAttempts, 1); XCTAssertFalse(failure.hasChanges)
		XCTAssertEqual(try stored(), afterMerge); XCTAssertEqual(counts, [1])
		let undoWriter = MergeCountingContext(concurrencyType: .mainQueueConcurrencyType)
		_ = try ActivityQuickRecorder.undo(receipt, contextFactory: { undoWriter })
		XCTAssertEqual(undoWriter.saveAttempts, 1); XCTAssertEqual(counts, [1, 2])
		XCTAssertEqual(try state(id(first)), beforeFirst)
		let restoredSecond = try XCTUnwrap(stored().first { $0.id != id(first) })
		XCTAssertEqual(withoutID(restoredSecond), withoutID(beforeSecond))
	}

	func testMalformedDeletedAndWrongEntitySelectionCannotProduceMergeChoices() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary), firstID = id(first)
		let second = try activity(work, from: boundary, to: end), preview = try choice(first, second)
		for invalid in ["", "not-an-object-id", id(work), id(settings)] {
			XCTAssertThrowsError(try ActivityMergeService.choices(activityID: invalid, asOf: now))
		}
		for invalid in [Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: .infinity),
			Date.distantFuture.addingTimeInterval(1)] {
			XCTAssertThrowsError(try ActivityMergeService.choices(activityID: firstID, asOf: invalid))
			XCTAssertThrowsError(try ActivityMergeService.merge(preview, recordedAt: invalid))
		}
		container.viewContext.delete(first); try container.viewContext.save()
		XCTAssertThrowsError(try ActivityMergeService.choices(activityID: firstID, asOf: now))
	}

	func testSavedDefinitionAndTagRenamesSurviveMergeWithoutOverwritingTheirNames() throws {
		let work = try definition("Old work"), first = try activity(work, to: boundary)
		let second = try activity(work, from: boundary, to: end), originalTag = try tag("Old tag", on: second)
		let preview = try choice(first, second), writer = independentContext(); defer { writer.reset() }
		try object(id(work), type: ActivityDefinition.self, in: writer).name = "Renamed work"
		try object(id(originalTag), type: Tag.self, in: writer).name = "Renamed tag"
		try writer.save()
		_ = try ActivityMergeService.merge(preview, recordedAt: now)
		let reader = independentContext(); defer { reader.reset() }
		XCTAssertEqual(try object(id(work), type: ActivityDefinition.self, in: reader).name, "Renamed work")
		XCTAssertEqual(try object(id(originalTag), type: Tag.self, in: reader).name, "Renamed tag")
		XCTAssertEqual(try state(id(first)).tagIDs, [id(originalTag)])
	}

	func testLaterMergedRecordEditsOrANewRunningInstancePreventUndoWithoutLosingNewHistory() throws {
		for editNote in [true, false] {
			let work = try definition("New history \(editNote)")
			let first = try activity(work, to: boundary), second = try activity(work, from: boundary, to: end)
			let result = try ActivityMergeService.merge(choice(first, second), recordedAt: now)
			if editNote { try mutate(id(first)) { value, _ in value.note = "Saved after merge" } }
			else { _ = try ActivityQuickRecorder.start(definitionID: id(work), at: now, recordedAt: now) }
			let newer = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertEqual(try stored(), newer)
		}
	}
}
