import XCTest
import CoreData
import Common
import DependencyInjection
@testable import Persistence
@testable import Samples
import Settings

private final class CopyTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self, Settings.self]
	let database: Database
	let settings: Settings
	init(database: Database, settings: Settings) { self.database = database; self.settings = settings }
	func get<T>(_ type: T.Type) throws -> T {
		if type == Database.self { return database as! T }
		if type == Settings.self { return settings as! T }
		throw GenericError("Unexpected activity copy dependency")
	}
}

private final class CopyFailingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		throw NSError(domain: "ActivityCopyWriteFailure", code: 1)
	}
}

private final class CopyCountingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		try super.save()
	}
}

private final class CopyDisplayShift: CoreDataSampleUtil, InjectionProvider {
	let types: [Any.Type] = [CoreDataSampleUtil.self]
	func get<T>(_ type: T.Type) throws -> T { self as! T }
	func convertTimeZoneIfApplicable(for date: Date, timeZoneId: String?) -> Date {
		date.addingTimeInterval(7 * 86400)
	}
}

final class ActivityCopyServiceTests: XCTestCase {
	private static let model = NSManagedObjectModel.mergedModel(from: [Bundle(for: ActivityCopyServiceTests.self)])!
	private var container: NSPersistentContainer!
	private var directory: URL!
	private var settings: SettingsImpl!
	private let now = Date(timeIntervalSince1970: 1_700_000_023.875)
	private var start: Date { now.addingTimeInterval(-172800.75) }
	private var end: Date { start.addingTimeInterval(3600.5) }
	private var destinationStart: Date { now.addingTimeInterval(-7200.125) }
	private var destinationEnd: Date { now.addingTimeInterval(-3600.375) }

	private struct StoredActivity: Equatable {
		var id: String
		var definitionID: String
		var start: Date
		var startSetAt: Date?
		var startZone: String?
		var end: Date?
		var endSetAt: Date?
		var endZone: String?
		var note: String?
		var source: Int16
		var tagIDs: Set<String>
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
		container = NSPersistentContainer(name: "ActivityCopyServiceTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("copy.sqlite"))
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
			CopyTestProvider(database: DatabaseImpl(container), settings: settings)])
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
	private func completed(_ definition: ActivityDefinition, note: String? = nil) throws -> Activity {
		try activity(definition, to: end, note: note)
	}
	private func snapshot(_ source: Activity) throws -> ActivityCopySnapshot {
		try ActivityCopyService.snapshot(activityID: id(source), asOf: now)
	}
	private func copy(_ source: Activity, from: Date? = nil, to: Date? = nil) throws -> ActivityUndoableRecordingResult {
		try ActivityCopyService.copy(snapshot(source), from: from ?? destinationStart,
			to: to ?? destinationEnd, recordedAt: now)
	}
	private func token(_ result: ActivityUndoableRecordingResult) throws -> ActivityRecordingUndoToken {
		XCTAssertTrue(result.recording.didChange)
		return try XCTUnwrap(result.undoToken)
	}

	func testSnapshotReadsCurrentSavedNamesAndDirectTagsWithoutSavingDrafts() throws {
		let work = try definition("Old work"), source = try completed(work, note: "  Keep this note\n")
		_ = try tag("Direct", on: source)
		let inherited = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext)
		inherited.name = "Definition tag"; work.addToTags(inherited)
		try container.viewContext.save()
		let writer = independentContext(); defer { writer.reset() }
		try object(id(work), type: ActivityDefinition.self, in: writer).name = "Current work"
		try writer.save()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let before = try stored(), preview = try snapshot(source)
		XCTAssertEqual(preview.activityID, id(source)); XCTAssertEqual(preview.definitionID, id(work))
		XCTAssertEqual(preview.name, "Current work"); XCTAssertEqual(preview.start, start); XCTAssertEqual(preview.end, end)
		XCTAssertEqual(preview.note, "  Keep this note\n"); XCTAssertEqual(preview.tagNames, ["Direct"])
		XCTAssertEqual(try stored(), before); XCTAssertTrue(pending.isInserted); XCTAssertTrue(container.viewContext.hasChanges)
	}

	func testCopyCreatesNewIdentityAndFreshProvenanceWhileImportedOriginalStaysExactAfterReopen() throws {
		let work = try definition("Imported work"), source = try completed(work, note: "  Original\ncontent  ")
		let sourceID = id(source), originalTag = try tag("Direct", on: source), tagID = id(originalTag)
		let inherited = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext)
		inherited.name = "Definition-only tag"; work.addToTags(inherited)
		source.setSource(.aTracker)
		source.setValue(nil, forKey: "startDateSetAt"); source.setValue(nil, forKey: "startDateTimeZoneId")
		source.setValue(now.addingTimeInterval(-20.125), forKey: "endDateSetAt")
		source.setValue("Asia/Tokyo", forKey: "endDateTimeZoneId")
		try container.viewContext.save()
		let before = try state(sourceID), result = try copy(source)
		let copiedID = try XCTUnwrap(result.recording.startedActivityID)
		XCTAssertNotEqual(copiedID, sourceID); XCTAssertTrue(result.recording.stoppedActivityIDs.isEmpty)
		XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		try closeStore(); try openStore()
		XCTAssertEqual(try stored().count, 2); XCTAssertEqual(try state(sourceID), before)
		let copied = try state(copiedID)
		XCTAssertEqual(copied.definitionID, before.definitionID); XCTAssertEqual(copied.start, destinationStart)
		XCTAssertEqual(copied.end, destinationEnd); XCTAssertEqual(copied.startSetAt, now); XCTAssertEqual(copied.endSetAt, now)
		XCTAssertEqual(copied.startZone, injected(CalendarUtil.self).currentTimeZone().identifier)
		XCTAssertEqual(copied.endZone, copied.startZone); XCTAssertEqual(copied.source, Sources.ActivitySourceNum.introspective.rawValue)
		XCTAssertEqual(copied.note, before.note); XCTAssertEqual(copied.tagIDs, [tagID])
	}

	func testNilEmptyAndVerbatimNotesAreCopiedWithoutTrimmingOrInventingOriginalMetadata() throws {
		for note: String? in [nil, "", "  Whitespace\n\nkept  "] {
			let source = try completed(definition("Notes \(String(describing: note))"), note: note)
			for key in ["startDateSetAt", "startDateTimeZoneId", "endDateSetAt", "endDateTimeZoneId"] { source.setValue(nil, forKey: key) }
			try container.viewContext.save()
			let before = try state(id(source)), result = try copy(source)
			XCTAssertEqual(try state(id(source)), before)
			XCTAssertEqual(try state(XCTUnwrap(result.recording.startedActivityID)).note, note)
		}
	}

	func testAnySameDefinitionPositiveOverlapIncludingRunningRecordsPreventsCopy() throws {
		let intervals: [(Date, Date?)] = [
			(destinationStart, destinationEnd), (destinationStart.addingTimeInterval(-1), destinationStart.addingTimeInterval(0.125)),
			(destinationEnd.addingTimeInterval(-0.125), destinationEnd.addingTimeInterval(1)),
			(destinationStart.addingTimeInterval(-1), nil),
		]
		for (index, interval) in intervals.enumerated() {
			let work = try definition("Overlap \(index)"), source = try completed(work)
			_ = try activity(work, from: interval.0, to: interval.1)
			let before = try stored()
			XCTAssertThrowsError(try copy(source)); XCTAssertEqual(try stored(), before)
		}
	}

	func testExactlyTouchingSameActivityAndOverlappingOtherActivitiesAreAllowed() throws {
		let work = try definition("Work"), source = try completed(work)
		_ = try activity(work, from: destinationStart.addingTimeInterval(-600), to: destinationStart)
		_ = try activity(work, from: destinationEnd, to: destinationEnd.addingTimeInterval(600))
		let music = try activity(definition("Music"), from: destinationStart.addingTimeInterval(-1), note: "Concurrent")
		let otherBefore = try state(id(music)), sourceBefore = try state(id(source))
		let result = try copy(source)
		XCTAssertEqual(try stored().count, 5); XCTAssertEqual(try state(id(music)), otherBefore)
		XCTAssertEqual(try state(id(source)), sourceBefore)
		XCTAssertEqual(try state(XCTUnwrap(result.recording.startedActivityID)).end, destinationEnd)
	}

	func testFreshOverlapAndRepeatedSaveCannotCreateADuplicateCopy() throws {
		let work = try definition("Work"), source = try completed(work), preview = try snapshot(source)
		let blocker = try activity(work, from: destinationStart, to: destinationEnd), blockerID = id(blocker)
		let blocked = try stored()
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertEqual(try stored(), blocked)
		try mutate(blockerID) { value, context in context.delete(value) }
		let result = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now)
		let afterCopy = try stored()
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertEqual(try stored(), afterCopy)
		_ = try ActivityQuickRecorder.undo(token(result)); XCTAssertEqual(try stored().count, 1)
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: start, to: end, recordedAt: now))
	}

	func testExplicitShortCopyIsRetainedAndAutoNotePreferenceRefersOnlyToTheNewCopy() throws {
		settings.setAutoIgnoreEnabled(true); settings.setAutoIgnoreSeconds(60)
		for autoNote in [false, true] {
			let source = try completed(definition("Short \(autoNote)", autoNote: autoNote), note: "Template")
			let result = try copy(source, from: now.addingTimeInterval(-4), to: now.addingTimeInterval(-2))
			let copiedID = try XCTUnwrap(result.recording.startedActivityID), copied = try state(copiedID)
			XCTAssertEqual(try XCTUnwrap(copied.end).timeIntervalSince(copied.start), 2)
			XCTAssertEqual(result.recording.autoNoteActivityIDs, autoNote ? [copiedID] : [])
			let undone = try ActivityQuickRecorder.undo(token(result))
			XCTAssertTrue(undone.autoNoteActivityIDs.isEmpty); XCTAssertNotNil(try state(id(source)).end)
		}
	}

	func testInvalidDestinationAndRecordingDatesCannotChangeAnySavedRecord() throws {
		let source = try completed(definition("Work")), preview = try snapshot(source), before = try stored()
		let intervals: [(Date, Date)] = [
			(destinationStart, destinationStart), (destinationEnd, destinationStart), (destinationStart, now.addingTimeInterval(1)),
			(Date(timeIntervalSinceReferenceDate: .nan), destinationEnd),
			(destinationStart, Date(timeIntervalSinceReferenceDate: .infinity)),
			(Date.distantPast.addingTimeInterval(-1), destinationEnd),
		]
		for interval in intervals {
			XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: interval.0, to: interval.1, recordedAt: now))
			XCTAssertEqual(try stored(), before)
		}
		for date in [Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: .infinity), Date.distantFuture.addingTimeInterval(1)] {
			XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: date))
		}
		let result = try copy(source, from: destinationStart, to: now)
		XCTAssertEqual(try state(XCTUnwrap(result.recording.startedActivityID)).end, now)
	}

	func testSourceMustBeAValidCompletedSavedRecordAndRejectsMalformedIdentitiesAndDates() throws {
		let work = try definition("Work"), source = try completed(work), sourceID = id(source)
		for invalid in ["", "not-an-object-id", id(work), id(settings)] {
			XCTAssertThrowsError(try ActivityCopyService.snapshot(activityID: invalid, asOf: now))
		}
		for date in [Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: .infinity), Date.distantFuture.addingTimeInterval(1)] {
			XCTAssertThrowsError(try ActivityCopyService.snapshot(activityID: sourceID, asOf: date))
		}
		for interval: (Date, Date?) in [(start, nil), (start, start), (end, start), (start, now.addingTimeInterval(1))] {
			let invalid = try activity(work, from: interval.0, to: interval.1)
			XCTAssertThrowsError(try snapshot(invalid))
		}
		container.viewContext.delete(source); try container.viewContext.save()
		XCTAssertThrowsError(try ActivityCopyService.snapshot(activityID: sourceID, asOf: now))
	}

	func testLegacyDisplayConversionCannotShiftSourceOrExplicitDestinationInstants() throws {
		let source = try completed(definition("Legacy"), note: "Keep"), sourceID = id(source), before = try state(id(source))
		DependencyInjector.register([CopyDisplayShift()])
		XCTAssertGreaterThan(source.start, now)
		let preview = try snapshot(source)
		XCTAssertEqual(preview.start, start); XCTAssertEqual(preview.end, end)
		let result = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now)
		let copied = try state(XCTUnwrap(result.recording.startedActivityID))
		XCTAssertEqual(copied.start, destinationStart); XCTAssertEqual(copied.end, destinationEnd)
		XCTAssertEqual(try state(sourceID), before)
	}

	func testExplicitIntervalsAcrossDaylightSavingDaysKeepTheirExactElapsedLengths() throws {
		let source = try completed(definition("Work")), original = try state(id(source))
		var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "America/New_York")!
		for (month, day, hours) in [(3, 12, 23), (11, 5, 25)] {
			let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2023, month: month, day: day)))
			let last = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: first))
			let result = try copy(source, from: first, to: last), copied = try state(XCTUnwrap(result.recording.startedActivityID))
			XCTAssertEqual(copied.start, first); XCTAssertEqual(copied.end, last)
			XCTAssertEqual(try XCTUnwrap(copied.end).timeIntervalSince(copied.start), Double(hours * 3600))
		}
		XCTAssertEqual(try state(id(source)), original)
	}

	func testSavedSourceEditsInvalidateTheOldPreviewWithoutOverwritingTheNewerValues() throws {
		for kind in ["note", "start", "end", "metadata", "source", "tags"] {
			let source = try completed(definition("Stale \(kind)")), sourceID = id(source), preview = try snapshot(source)
			try mutate(sourceID) { value, context in
				switch kind {
				case "note": value.note = "Saved later"
				case "start": value.setValue(self.start.addingTimeInterval(0.125), forKey: "startDate")
				case "end": value.setValue(self.end.addingTimeInterval(-0.125), forKey: "endDate")
				case "metadata": value.setValue(nil, forKey: "endDateSetAt")
				case "source": value.setSource(.aTracker)
				default:
					let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Tag.entityName, in: context))
					let tag = Tag(entity: entity, insertInto: context); tag.name = "Later"; value.addToTags(tag)
				}
			}
			let newer = try stored()
			XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
			XCTAssertEqual(try stored(), newer)
		}
	}

	func testDeletedSourceDefinitionOrDirectTagInvalidatesTheSavedPreview() throws {
		for kind in ["source", "definition", "tag"] {
			let work = try definition("Delete \(kind)"), source = try completed(work), originalTag = try tag("Original \(kind)", on: source)
			let preview = try snapshot(source), writer = independentContext(); defer { writer.reset() }
			switch kind {
			case "source": writer.delete(try object(id(source), type: Activity.self, in: writer))
			case "definition": writer.delete(try object(id(work), type: ActivityDefinition.self, in: writer))
			default: writer.delete(try object(id(originalTag), type: Tag.self, in: writer))
			}
			try writer.save(); let newer = try stored()
			XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
			XCTAssertEqual(try stored(), newer)
		}
	}

	func testPendingSourceDefinitionAndTagEditsRemainPendingAndBlockCopy() throws {
		let work = try definition("Work"), source = try completed(work), originalTag = try tag("Original", on: source)
		let preview = try snapshot(source), before = try stored()
		for value in [source as NSManagedObject, work as NSManagedObject, originalTag as NSManagedObject] {
			let key = value is Activity ? "note" : "name"
			value.setValue("Pending draft", forKey: key)
			XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
			XCTAssertEqual(value.value(forKey: key) as? String, "Pending draft")
			XCTAssertTrue(container.viewContext.hasChanges); XCTAssertEqual(try stored(), before)
			container.viewContext.rollback()
		}
	}

	func testPendingRecordsWithCurrentOrCommittedAffectedDefinitionBlockCopyWithoutSavingThem() throws {
		let work = try definition("Work"), music = try definition("Music"), source = try completed(work)
		let other = try activity(work, from: now.addingTimeInterval(-1000), to: now.addingTimeInterval(-500))
		let preview = try snapshot(source), before = try stored()
		other.note = "Pending same-activity note"
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertEqual(other.note, "Pending same-activity note"); XCTAssertEqual(try stored(), before)
		container.viewContext.rollback()
		other.definition = music
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertTrue(container.viewContext.hasChanges); XCTAssertEqual(try stored(), before)
		container.viewContext.rollback()
		let pending = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
		pending.definition = work; pending.start = now; pending.note = "Unsaved new activity"
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertTrue(pending.isInserted); XCTAssertEqual(try stored(), before)
	}

	func testUnrelatedPendingRecordsAndTagsAreNeitherSavedNorDiscarded() throws {
		let source = try completed(definition("Work")), originalTag = try tag("Shared", on: source)
		let music = try definition("Music"), other = try activity(music, note: "Saved music"), otherID = id(other)
		let preview = try snapshot(source), beforeOther = try state(otherID)
		other.note = "Pending music"
		let pending = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
		pending.definition = music; pending.start = now; pending.note = "Pending other instance"; pending.addToTags(originalTag)
		let pendingTag = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pendingTag.name = "Pending tag"
		_ = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now)
		XCTAssertEqual(try stored().count, 3); XCTAssertEqual(try state(otherID), beforeOther)
		XCTAssertEqual(other.note, "Pending music"); XCTAssertTrue(pending.isInserted); XCTAssertTrue(pendingTag.isInserted)
		XCTAssertTrue(container.viewContext.hasChanges)
		XCTAssertFalse(try stored().contains { $0.note == "Pending other instance" })
	}

	func testUndoDeletesOnlyTheCopyEvenAfterTheOriginalWasEditedLater() throws {
		let source = try completed(definition("Work"), note: "Template"), sourceID = id(source)
		let result = try copy(source), copiedID = try XCTUnwrap(result.recording.startedActivityID), receipt = try token(result)
		try mutate(sourceID) { value, _ in value.note = "Keep this later original edit" }
		let newerOriginal = try state(sourceID), undone = try ActivityQuickRecorder.undo(receipt)
		XCTAssertEqual(undone.stoppedActivityIDs, [copiedID]); XCTAssertTrue(undone.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try stored(), [newerOriginal])
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt)); XCTAssertEqual(try stored(), [newerOriginal])
	}

	func testEditedDeletedCopyOrNewAffectedRunningInstancePreventsUndoWithoutLosingNewHistory() throws {
		for kind in ["note", "deleted", "running"] {
			let work = try definition("Undo \(kind)"), source = try completed(work), result = try copy(source)
			let copiedID = try XCTUnwrap(result.recording.startedActivityID)
			if kind == "running" { _ = try ActivityQuickRecorder.start(definitionID: id(work), at: now, recordedAt: now) }
			else { try mutate(copiedID) { value, context in if kind == "note" { value.note = "Saved copy edit" } else { context.delete(value) } } }
			let newer = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result))); XCTAssertEqual(try stored(), newer)
		}
	}

	func testFailedCopySavePublishesNoReceiptAndCannotLeakToALaterRootSave() throws {
		let source = try completed(definition("Work")), preview = try snapshot(source), before = try stored()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let writer = CopyFailingContext(concurrencyType: .mainQueueConcurrencyType)
		var published: ActivityUndoableRecordingResult?
		do {
			published = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd,
				recordedAt: now, contextFactory: { writer })
			XCTFail("A failed Copy save must throw")
		} catch { XCTAssertEqual((error as NSError).domain, "ActivityCopyWriteFailure") }
		XCTAssertNil(published); XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges)
		XCTAssertEqual(try stored(), before); XCTAssertTrue(pending.isInserted)
		try container.viewContext.save(); XCTAssertEqual(try stored(), before)
		let later = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now)
		_ = try ActivityQuickRecorder.undo(token(later)); XCTAssertEqual(try stored(), before)
	}

	func testFailedUndoSaveRollsBackAndOnlySuccessfulUndoConsumesItsReceipt() throws {
		let source = try completed(definition("Work")), before = try stored(), result = try copy(source), receipt = try token(result)
		let afterCopy = try stored(), writer = CopyFailingContext(concurrencyType: .mainQueueConcurrencyType)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt, contextFactory: { writer }))
		XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges); XCTAssertEqual(try stored(), afterCopy)
		_ = try ActivityQuickRecorder.undo(receipt); XCTAssertEqual(try stored(), before)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt)); XCTAssertEqual(try stored(), before)
	}

	func testAReplacedStoreCannotUseAnOldSourceSnapshot() throws {
		let source = try completed(definition("Work")), preview = try snapshot(source), originalDirectory = directory!
		try closeStore(); directory = originalDirectory.appendingPathComponent("replacement")
		defer { directory = originalDirectory }
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try openStore()
		_ = try completed(definition("Replacement"), note: "Keep replacement store")
		let replacement = try stored()
		XCTAssertThrowsError(try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd, recordedAt: now))
		XCTAssertEqual(try stored(), replacement)
		try closeStore(); directory = originalDirectory; try openStore()
	}

	func testCopyAndUndoEachPublishOneAtomicSaveWithOnlyTheNewRecordAddedOrRemoved() throws {
		let source = try completed(definition("Work")), preview = try snapshot(source), original = try stored()
		var publishedCounts: [Int] = []
		let observer = NotificationCenter.default.addObserver(forName: .activityRecordingChanged, object: nil, queue: nil) { _ in
			if let count = try? self.stored().count { publishedCounts.append(count) }
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		let copyWriter = CopyCountingContext(concurrencyType: .mainQueueConcurrencyType)
		let result = try ActivityCopyService.copy(preview, from: destinationStart, to: destinationEnd,
			recordedAt: now, contextFactory: { copyWriter })
		XCTAssertEqual(copyWriter.saveAttempts, 1); XCTAssertEqual(publishedCounts, [2])
		let undoWriter = CopyCountingContext(concurrencyType: .mainQueueConcurrencyType)
		_ = try ActivityQuickRecorder.undo(token(result), contextFactory: { undoWriter })
		XCTAssertEqual(undoWriter.saveAttempts, 1); XCTAssertEqual(publishedCounts, [2, 1])
		XCTAssertEqual(try stored(), original)
	}
}
