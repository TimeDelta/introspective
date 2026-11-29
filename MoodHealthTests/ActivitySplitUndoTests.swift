import XCTest
import CoreData
import Common
import DependencyInjection
@testable import Persistence
@testable import Samples
import Settings

private final class SplitUndoTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self, Settings.self]
	let database: Database
	let settings: Settings
	init(database: Database, settings: Settings) { self.database = database; self.settings = settings }
	func get<T>(_ type: T.Type) throws -> T {
		if type == Database.self { return database as! T }
		if type == Settings.self { return settings as! T }
		throw GenericError("Unexpected activity split undo dependency")
	}
}

private final class SplitUndoFailingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		throw NSError(domain: "ActivitySplitUndoWriteFailure", code: 1)
	}
}

private final class SplitUndoCountingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		try super.save()
	}
}

private final class SplitUndoDisplayShift: CoreDataSampleUtil, InjectionProvider {
	let types: [Any.Type] = [CoreDataSampleUtil.self]
	func get<T>(_ type: T.Type) throws -> T { self as! T }
	func convertTimeZoneIfApplicable(for date: Date, timeZoneId: String?) -> Date {
		date.addingTimeInterval(2 * 86400)
	}
}

final class ActivitySplitUndoTests: XCTestCase {
	private static let model = NSManagedObjectModel.mergedModel(from: [Bundle(for: ActivitySplitUndoTests.self)])!
	private var container: NSPersistentContainer!
	private var directory: URL!
	private var settings: SettingsImpl!
	private let now = Date(timeIntervalSince1970: 1_700_000_023.875)
	private var start: Date { now.addingTimeInterval(-7200.75) }
	private var boundary: Date { now.addingTimeInterval(-3600.5) }
	private var end: Date { now.addingTimeInterval(-600.125) }

	private struct StoredActivity: Equatable {
		let id: String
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
		container = NSPersistentContainer(name: "ActivitySplitUndoTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("split-undo.sqlite"))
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
			SplitUndoTestProvider(database: DatabaseImpl(container), settings: settings)])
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
	private func split(_ source: Activity, to destination: ActivityDefinition? = nil,
		at chosen: Date? = nil) throws -> ActivityUndoableRecordingResult {
		try ActivitySplitService.splitWithUndo(ActivitySplitService.snapshot(activityID: id(source)),
			at: chosen ?? boundary, secondDefinitionID: id(destination ?? source.definition), recordedAt: now)
	}
	private func token(_ result: ActivityUndoableRecordingResult) throws -> ActivityRecordingUndoToken {
		XCTAssertTrue(result.recording.didChange)
		return try XCTUnwrap(result.undoToken)
	}

	func testUndoCompletedSplitRestoresExactRawRecordAfterReopeningTheSameSQLiteStore() throws {
		let work = try definition("Imported", autoNote: true), walk = try definition("Walk", autoNote: true)
		let source = try activity(work, to: end, note: "Keep original note"), sourceID = id(source)
		_ = try tag("Original tag", on: source)
		source.setSource(.aTracker)
		source.setValue(nil, forKey: "startDateSetAt")
		source.setValue("Asia/Tokyo", forKey: "startDateTimeZoneId")
		source.setValue(now.addingTimeInterval(-0.125), forKey: "endDateSetAt")
		source.setValue(nil, forKey: "endDateTimeZoneId")
		try container.viewContext.save()
		let before = try stored(), result = try split(source, to: walk)
		let receipt = try token(result), secondID = try XCTUnwrap(result.recording.startedActivityID)
		XCTAssertEqual(try stored().count, 2)
		XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		try closeStore(); try openStore()

		let undone = try ActivityQuickRecorder.undo(receipt)

		XCTAssertTrue(undone.didChange); XCTAssertNil(undone.startedActivityID)
		XCTAssertEqual(undone.stoppedActivityIDs, [secondID]); XCTAssertTrue(undone.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try stored(), before)
		XCTAssertEqual(try state(sourceID).end, end)
	}

	func testUndoRunningSplitRestoresSourceAndPreservesExistingTargetAndOtherRunningTimers() throws {
		let work = try definition("Work"), walk = try definition("Walk")
		let source = try activity(work, note: "Source"), sourceID = id(source)
		let target = try activity(walk, from: start.addingTimeInterval(50.125), note: "Existing target")
		let music = try activity(definition("Music"), from: start.addingTimeInterval(200.875), note: "Concurrent")
		let targetID = id(target), musicID = id(music), before = try stored()
		let result = try split(source, to: walk), secondID = try XCTUnwrap(result.recording.startedActivityID)

		let undone = try ActivityQuickRecorder.undo(token(result))

		XCTAssertEqual(undone.startedActivityID, sourceID); XCTAssertEqual(undone.stoppedActivityIDs, [secondID])
		XCTAssertEqual(try stored(), before)
		XCTAssertNil(try state(sourceID).end); XCTAssertNil(try state(targetID).end); XCTAssertNil(try state(musicID).end)
	}

	func testUndoSameDefinitionSplitRestoresTheOriginalRunningIdentity() throws {
		let source = try activity(definition("Work"), note: "Keep"), sourceID = id(source)
		let before = try stored(), result = try split(source)
		let secondID = try XCTUnwrap(result.recording.startedActivityID)
		XCTAssertNotEqual(secondID, sourceID)
		let undone = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(undone.startedActivityID, sourceID)
		XCTAssertEqual(undone.stoppedActivityIDs, [secondID]); XCTAssertEqual(try stored(), before)
	}

	func testUndoBackdatedSplitRestoresOriginalPrecisionAfterBothHalvesUseTheZeroedBoundary() throws {
		let source = try activity(definition("Work"), to: end), sourceID = id(source)
		var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		let chosen = try ActivityBackdate.date(value: 30, unit: .minute, now: now, calendar: calendar)
		let before = try stored(), result = try split(source, at: chosen)
		let secondID = try XCTUnwrap(result.recording.startedActivityID)
		XCTAssertEqual(calendar.component(.second, from: chosen), 0)
		XCTAssertEqual(chosen.timeIntervalSince1970.rounded(.down), chosen.timeIntervalSince1970)
		XCTAssertEqual(try state(sourceID).end, chosen); XCTAssertEqual(try state(secondID).start, chosen)
		_ = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(try stored(), before)
		XCTAssertEqual(try state(sourceID).start, start); XCTAssertEqual(try state(sourceID).end, end)
	}

	func testUndoShortSplitKeepsTheOriginalRecordAndDoesNotRequestAnotherAutoNote() throws {
		settings.setAutoIgnoreEnabled(true); settings.setAutoIgnoreSeconds(60)
		let source = try activity(definition("Short", autoNote: true), from: now.addingTimeInterval(-10),
			to: now.addingTimeInterval(-2), note: "Keep this explicit record")
		let before = try stored(), result = try split(source, at: now.addingTimeInterval(-6))
		XCTAssertEqual(try stored().count, 2); XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		let undone = try ActivityQuickRecorder.undo(token(result))
		XCTAssertTrue(undone.autoNoteActivityIDs.isEmpty); XCTAssertEqual(try stored(), before)
	}

	func testUndoUsesStoredValuesDespiteLegacyDisplayConversion() throws {
		let source = try activity(definition("Legacy"), to: end), sourceID = id(source)
		for key in ["startDateSetAt", "startDateTimeZoneId", "endDateSetAt", "endDateTimeZoneId"] {
			source.setValue(nil, forKey: key)
		}
		try container.viewContext.save()
		let before = try stored()
		DependencyInjector.register([SplitUndoDisplayShift()])
		XCTAssertGreaterThan(source.start, now)
		let result = try split(source)
		_ = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(try stored(), before); XCTAssertEqual(try state(sourceID).start, start)
	}

	func testSavedEditsToEitherSplitHalfRejectUndoWithoutOverwritingThoseEdits() throws {
		for firstHalf in [true, false] {
			for kind in ["note", "boundary", "metadata", "source", "tags"] {
				let source = try activity(definition("\(firstHalf)-\(kind)"), to: end)
				let result = try split(source)
				let editedID = firstHalf ? id(source) : try XCTUnwrap(result.recording.startedActivityID)
				try mutate(editedID) { value, context in
					switch kind {
					case "note": value.note = "Saved after split"
					case "boundary": value.setValue(value.storedStartDate.addingTimeInterval(0.125), forKey: "startDate")
					case "metadata": value.setValue(nil, forKey: "endDateSetAt")
					case "source": value.setSource(.aTracker)
					default:
						let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Tag.entityName, in: context))
						let tag = Tag(entity: entity, insertInto: context); tag.name = "Added after split"; value.addToTags(tag)
					}
				}
				let afterEdit = try stored()
				XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
				XCTAssertEqual(try stored(), afterEdit)
			}
		}
	}

	func testDeletingEitherSplitHalfRejectsUndoWithoutRecreatingOrDeletingTheOtherHalf() throws {
		for firstHalf in [true, false] {
			let source = try activity(definition(firstHalf ? "Deleted first" : "Deleted second"), to: end)
			let result = try split(source)
			let deletedID = firstHalf ? id(source) : try XCTUnwrap(result.recording.startedActivityID)
			try mutate(deletedID) { value, context in context.delete(value) }
			let afterDelete = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertEqual(try stored(), afterDelete)
		}
	}

	func testDeletedDefinitionsOrTagsRejectUndoWithoutChangingTheRemainingSavedRecords() throws {
		for kind in ["original definition", "second definition", "tag"] {
			let work = try definition("Work \(kind)"), walk = try definition("Walk \(kind)")
			let source = try activity(work, to: end), originalTag = try tag("Original \(kind)", on: source)
			let result = try split(source, to: walk)
			let writer = independentContext(); defer { writer.reset() }
			if kind == "tag" { writer.delete(try object(id(originalTag), type: Tag.self, in: writer)) }
			else { writer.delete(try object(id(kind == "original definition" ? work : walk), type: ActivityDefinition.self, in: writer)) }
			try writer.save()
			let afterDelete = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertEqual(try stored(), afterDelete)
		}
	}

	func testPendingEditsOnEitherHalfArePreservedAndUndoWorksAfterTheyAreDiscarded() throws {
		for firstHalf in [true, false] {
			let source = try activity(definition(firstHalf ? "First draft" : "Second draft"), to: end)
			let before = try stored(), result = try split(source), receipt = try token(result)
			let editedID = firstHalf ? id(source) : try XCTUnwrap(result.recording.startedActivityID)
			let value = try object(editedID, type: Activity.self, in: container.viewContext)
			container.viewContext.refresh(value, mergeChanges: false)
			value.note = "Pending editor note"
			let afterSplit = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt))
			XCTAssertEqual(value.note, "Pending editor note"); XCTAssertTrue(container.viewContext.hasChanges)
			XCTAssertEqual(try stored(), afterSplit)
			container.viewContext.rollback()
			_ = try ActivityQuickRecorder.undo(receipt)
			XCTAssertEqual(try stored(), before)
		}
	}

	func testUndoPreservesUnrelatedUnsavedNotesAndNewTagsWithoutSavingThem() throws {
		let source = try activity(definition("Work"), to: end)
		let other = try activity(definition("Music"), note: "Saved music"), otherID = id(other)
		let before = try stored(), result = try split(source)
		other.note = "Pending music"
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending tag"
		_ = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(try stored(), before); XCTAssertEqual(try state(otherID).note, "Saved music")
		XCTAssertEqual(other.note, "Pending music"); XCTAssertTrue(pending.isInserted)
		XCTAssertTrue(container.viewContext.hasChanges)
		let reader = independentContext(); defer { reader.reset() }
		XCTAssertEqual(try reader.count(for: Tag.fetchRequest()), 0)
	}

	func testNewRunningInstanceOfEitherSplitDefinitionRejectsUndoWithoutStoppingIt() throws {
		for restartOriginal in [true, false] {
			let work = try definition("Work \(restartOriginal)"), walk = try definition("Walk \(restartOriginal)")
			let source = try activity(work, to: end), result = try split(source, to: walk)
			let restarted = try ActivityQuickRecorder.start(definitionID: id(restartOriginal ? work : walk), at: now, recordedAt: now)
			let restartedID = try XCTUnwrap(restarted.startedActivityID), afterRestart = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertEqual(try stored(), afterRestart); XCTAssertNil(try state(restartedID).end)
		}
	}

	func testPendingNewRecordForEitherSplitDefinitionRejectsUndoWithoutSavingTheDraft() throws {
		for useOriginal in [true, false] {
			let work = try definition("Work \(useOriginal)"), walk = try definition("Walk \(useOriginal)")
			let source = try activity(work, to: end), result = try split(source, to: walk)
			let pending = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
			pending.definition = useOriginal ? work : walk; pending.start = now; pending.note = "Pending restart"
			let afterSplit = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertTrue(pending.isInserted); XCTAssertEqual(pending.note, "Pending restart")
			XCTAssertEqual(try stored(), afterSplit)
			container.viewContext.rollback()
		}
	}

	func testSavedDefinitionAndTagRenamesSurviveUndoOfTheSplit() throws {
		let work = try definition("Old work"), walk = try definition("Old walk")
		let source = try activity(work, to: end), originalTag = try tag("Old tag", on: source)
		let before = try stored(), workID = id(work), walkID = id(walk), tagID = id(originalTag)
		let result = try split(source, to: walk), writer = independentContext(); defer { writer.reset() }
		try object(workID, type: ActivityDefinition.self, in: writer).name = "New work"
		try object(walkID, type: ActivityDefinition.self, in: writer).name = "New walk"
		try object(tagID, type: Tag.self, in: writer).name = "New tag"
		try writer.save()
		_ = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(try stored(), before)
		let reader = independentContext(); defer { reader.reset() }
		XCTAssertEqual(try object(workID, type: ActivityDefinition.self, in: reader).name, "New work")
		XCTAssertEqual(try object(walkID, type: ActivityDefinition.self, in: reader).name, "New walk")
		XCTAssertEqual(try object(tagID, type: Tag.self, in: reader).name, "New tag")
	}

	func testFailedUndoSaveRollsBackBothHalvesAndOnlySuccessfulUndoConsumesTheReceipt() throws {
		let source = try activity(definition("Work"), to: end), before = try stored()
		let result = try split(source), receipt = try token(result), afterSplit = try stored()
		let writer = SplitUndoFailingContext(concurrencyType: .mainQueueConcurrencyType)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt, contextFactory: { writer })) { error in
			XCTAssertEqual((error as NSError).domain, "ActivitySplitUndoWriteFailure")
		}
		XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges)
		XCTAssertEqual(try stored(), afterSplit)
		_ = try ActivityQuickRecorder.undo(receipt)
		XCTAssertEqual(try stored(), before)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt))
		XCTAssertEqual(try stored(), before)
	}

	func testFailedSplitSaveCannotPublishAReceiptOrLeaveEitherHalfToALaterRootSave() throws {
		let work = try definition("Work"), source = try activity(work, to: end)
		let snapshot = try ActivitySplitService.snapshot(activityID: id(source)), before = try stored()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let writer = SplitUndoFailingContext(concurrencyType: .mainQueueConcurrencyType)
		var published: ActivityUndoableRecordingResult?
		do {
			published = try ActivitySplitService.splitWithUndo(snapshot, at: boundary, secondDefinitionID: id(work),
				recordedAt: now, contextFactory: { writer })
			XCTFail("A failed split save must throw")
		} catch { XCTAssertEqual((error as NSError).domain, "ActivitySplitUndoWriteFailure") }
		XCTAssertNil(published); XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges)
		XCTAssertEqual(try stored(), before); XCTAssertTrue(pending.isInserted)
		try container.viewContext.save()
		XCTAssertEqual(try stored(), before)
		let later = try ActivitySplitService.splitWithUndo(snapshot, at: boundary, secondDefinitionID: id(work), recordedAt: now)
		_ = try ActivityQuickRecorder.undo(token(later)); XCTAssertEqual(try stored(), before)
	}

	func testInvalidBoundariesAndAStaleSnapshotCannotCreateAnUndoableSplit() throws {
		let work = try definition("Work"), source = try activity(work, to: end), sourceID = id(source)
		let snapshot = try ActivitySplitService.snapshot(activityID: sourceID), before = try stored()
		for chosen in [start, end, now, Date(timeIntervalSinceReferenceDate: .nan)] {
			XCTAssertThrowsError(try ActivitySplitService.splitWithUndo(snapshot, at: chosen,
				secondDefinitionID: id(work), recordedAt: now))
			XCTAssertEqual(try stored(), before)
		}
		try mutate(sourceID) { value, _ in value.note = "Saved after opening Split" }
		let newer = try stored()
		XCTAssertThrowsError(try ActivitySplitService.splitWithUndo(snapshot, at: boundary,
			secondDefinitionID: id(work), recordedAt: now))
		XCTAssertEqual(try stored(), newer)
	}

	func testSplitAndUndoEachCommitBothHalvesOnceBeforePublishingRecordingChanges() throws {
		let work = try definition("Work"), source = try activity(work, to: end)
		let snapshot = try ActivitySplitService.snapshot(activityID: id(source)), before = try stored()
		var publishedCounts: [Int] = []
		let observer = NotificationCenter.default.addObserver(forName: .activityRecordingChanged,
			object: nil, queue: nil) { _ in
				if let count = try? self.stored().count { publishedCounts.append(count) }
			}
		defer { NotificationCenter.default.removeObserver(observer) }
		let splitWriter = SplitUndoCountingContext(concurrencyType: .mainQueueConcurrencyType)
		let result = try ActivitySplitService.splitWithUndo(snapshot, at: boundary, secondDefinitionID: id(work),
			recordedAt: now, contextFactory: { splitWriter })
		XCTAssertEqual(splitWriter.saveAttempts, 1); XCTAssertEqual(publishedCounts, [2])
		let undoWriter = SplitUndoCountingContext(concurrencyType: .mainQueueConcurrencyType)
		_ = try ActivityQuickRecorder.undo(token(result), contextFactory: { undoWriter })
		XCTAssertEqual(undoWriter.saveAttempts, 1); XCTAssertEqual(publishedCounts, [2, 1])
		XCTAssertEqual(try stored(), before)
	}
}
