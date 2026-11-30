import XCTest
import CoreData
import Common
import DependencyInjection
@testable import Persistence
@testable import Samples
import Settings

private final class BoundaryTestProvider: InjectionProvider {
	let types: [Any.Type] = [Database.self, Settings.self]
	let database: Database
	let settings: Settings
	init(database: Database, settings: Settings) { self.database = database; self.settings = settings }
	func get<T>(_ type: T.Type) throws -> T {
		if type == Database.self { return database as! T }
		if type == Settings.self { return settings as! T }
		throw GenericError("Unexpected activity boundary dependency")
	}
}

private final class BoundaryFailingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		throw NSError(domain: "ActivityBoundaryWriteFailure", code: 1)
	}
}

private final class BoundaryCountingContext: NSManagedObjectContext {
	private(set) var saveAttempts = 0
	override func save() throws {
		saveAttempts += 1
		try super.save()
	}
}

private final class BoundaryDisplayShift: CoreDataSampleUtil, InjectionProvider {
	let types: [Any.Type] = [CoreDataSampleUtil.self]
	func get<T>(_ type: T.Type) throws -> T { self as! T }
	func convertTimeZoneIfApplicable(for date: Date, timeZoneId: String?) -> Date {
		date.addingTimeInterval(2 * 86400)
	}
}

final class ActivityBoundaryServiceTests: XCTestCase {
	private static let model = NSManagedObjectModel.mergedModel(from: [Bundle(for: ActivityBoundaryServiceTests.self)])!
	private var container: NSPersistentContainer!
	private var directory: URL!
	private var settings: SettingsImpl!
	private let now = Date(timeIntervalSince1970: 1_700_000_023.875)
	private var start: Date { now.addingTimeInterval(-7200.75) }
	private var boundary: Date { now.addingTimeInterval(-3600.5) }
	private var end: Date { now.addingTimeInterval(-600.125) }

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
		container = NSPersistentContainer(name: "ActivityBoundaryServiceTests", managedObjectModel: Self.model)
		let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("boundary.sqlite"))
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
			BoundaryTestProvider(database: DatabaseImpl(container), settings: settings)])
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
	private func choice(_ first: Activity, _ second: Activity) throws -> ActivityBoundarySnapshot {
		try XCTUnwrap(ActivityBoundaryService.choices(activityID: id(first), asOf: now).first {
			$0.firstID == id(first) && $0.secondID == id(second)
		})
	}
	private func token(_ result: ActivityUndoableRecordingResult) throws -> ActivityRecordingUndoToken {
		XCTAssertTrue(result.recording.didChange)
		return try XCTUnwrap(result.undoToken)
	}
	private var movedBoundary: Date { boundary.addingTimeInterval(900.125) }

	func testChoicesFindBothDirectionsAcrossDaysAndKeepDifferentDefinitionsAndSources() throws {
		let work = try definition("Work"), walk = try definition("Walk"), lunch = try definition("Lunch")
		let first = try activity(work, from: start.addingTimeInterval(-86400.125), to: start)
		let middle = try activity(walk, to: boundary), last = try activity(lunch, from: boundary, to: end)
		first.setSource(.aTracker); try container.viewContext.save()
		let before = try stored(), choices = try ActivityBoundaryService.choices(activityID: id(middle), asOf: now)
		XCTAssertEqual(choices.count, 2)
		XCTAssertTrue(choices.contains { $0.firstID == id(first) && $0.secondID == id(middle) })
		let next = try XCTUnwrap(choices.first { $0.firstID == id(middle) && $0.secondID == id(last) })
		XCTAssertEqual(next.firstName, "Walk"); XCTAssertEqual(next.secondName, "Lunch")
		XCTAssertEqual(next.start, start); XCTAssertEqual(next.boundary, boundary); XCTAssertEqual(next.end, end)
		let fromLast = try ActivityBoundaryService.choices(activityID: id(last), asOf: now)
		XCTAssertEqual(fromLast.count, 1); XCTAssertEqual(fromLast.first?.firstID, id(middle))
		XCTAssertEqual(try stored(), before)
		let writer = independentContext(); defer { writer.reset() }
		try object(id(walk), type: ActivityDefinition.self, in: writer).name = "Renamed walk"
		try object(id(lunch), type: ActivityDefinition.self, in: writer).name = "Renamed lunch"
		try writer.save()
		let refreshed = try choice(middle, last)
		XCTAssertEqual(refreshed.firstName, "Renamed walk"); XCTAssertEqual(refreshed.secondName, "Renamed lunch")
	}

	func testSeveralNeighborsRemainSeparateIdentityBasedChoicesWithStableOrdering() throws {
		let work = try definition("Work"), walk = try definition("Walk")
		let first = try activity(work, to: boundary), anotherFirst = try activity(work, to: boundary, note: "Overlap")
		let second = try activity(walk, from: boundary, to: end)
		let choices = try ActivityBoundaryService.choices(activityID: id(second), asOf: now)
		XCTAssertEqual(choices.count, 2)
		XCTAssertEqual(choices.map { $0.firstID }, [id(first), id(anotherFirst)].sorted())
		XCTAssertTrue(choices.allSatisfy { $0.secondID == id(second) })
		let beforeOther = try state(id(anotherFirst))
		_ = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
		XCTAssertEqual(try state(id(anotherFirst)), beforeOther)
	}

	func testGapsOverlapsZeroLengthFutureAndJustStartedIntervalsAreNotSharedBoundaries() throws {
		let first = try activity(definition("Work"), to: boundary), walk = try definition("Walk")
		_ = try activity(walk, from: boundary.addingTimeInterval(0.125), to: end)
		_ = try activity(walk, from: boundary.addingTimeInterval(-0.125), to: end)
		_ = try activity(walk, from: boundary, to: boundary)
		_ = try activity(walk, from: boundary, to: boundary.addingTimeInterval(-1))
		_ = try activity(walk, from: boundary, to: now.addingTimeInterval(1))
		XCTAssertTrue(try ActivityBoundaryService.choices(activityID: id(first), asOf: now).isEmpty)
		let endingNow = try activity(definition("Ending now"), to: now)
		_ = try activity(walk, from: now)
		XCTAssertTrue(try ActivityBoundaryService.choices(activityID: id(endingNow), asOf: now).isEmpty)
	}

	func testMovingCompletedBoundaryChangesOnlyBothInnerBoundsAndTheirRecordingMetadata() throws {
		let first = try activity(definition("Imported work"), to: boundary, note: " First note\n  "), firstID = id(first)
		let second = try activity(definition("Walk"), from: boundary, to: end), secondID = id(second)
		_ = try tag("Only first", on: first); _ = try tag("Only second", on: second)
		first.setSource(.aTracker)
		first.setValue(nil, forKey: "startDateSetAt"); first.setValue(nil, forKey: "startDateTimeZoneId")
		first.setValue(nil, forKey: "endDateSetAt"); first.setValue("Asia/Tokyo", forKey: "endDateTimeZoneId")
		second.setValue(nil, forKey: "startDateSetAt"); second.setValue(nil, forKey: "startDateTimeZoneId")
		second.setValue(now.addingTimeInterval(-0.125), forKey: "endDateSetAt")
		second.setValue("Pacific/Honolulu", forKey: "endDateTimeZoneId")
		try container.viewContext.save()
		var expectedFirst = try state(firstID), expectedSecond = try state(secondID)
		let result = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
		let zone = injected(CalendarUtil.self).currentTimeZone().identifier
		expectedFirst.end = movedBoundary; expectedFirst.endSetAt = now; expectedFirst.endZone = zone
		expectedSecond.start = movedBoundary; expectedSecond.startSetAt = now; expectedSecond.startZone = zone
		XCTAssertTrue(result.recording.didChange); XCTAssertNil(result.recording.startedActivityID)
		XCTAssertTrue(result.recording.stoppedActivityIDs.isEmpty); XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try stored().count, 2)
		XCTAssertEqual(try state(firstID), expectedFirst); XCTAssertEqual(try state(secondID), expectedSecond)
		try closeStore(); try openStore()
		XCTAssertEqual(try state(firstID), expectedFirst); XCTAssertEqual(try state(secondID), expectedSecond)
	}

	func testUndoAfterReopeningRestoresBothExactOriginalPayloadsUnderTheirExistingIdentities() throws {
		let first = try activity(definition("Work"), to: boundary, note: "First"), firstID = id(first)
		let second = try activity(definition("Walk"), from: boundary, to: end, note: "Second"), secondID = id(second)
		_ = try tag("First", on: first); _ = try tag("Second", on: second)
		for value in [first, second] {
			for key in ["startDateSetAt", "startDateTimeZoneId", "endDateSetAt", "endDateTimeZoneId"] { value.setValue(nil, forKey: key) }
		}
		try container.viewContext.save()
		let before = try stored(), result = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
		let receipt = try token(result)
		try closeStore(); try openStore()
		let undone = try ActivityQuickRecorder.undo(receipt)
		XCTAssertTrue(undone.didChange); XCTAssertTrue(undone.stoppedActivityIDs.isEmpty)
		XCTAssertNil(undone.startedActivityID); XCTAssertTrue(undone.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try stored(), before)
		XCTAssertEqual(Set(try stored().map { $0.id }), [firstID, secondID])
	}

	func testMovingAndUndoingRunningBoundaryKeepsBothIdentitiesAndOtherTimersUntouched() throws {
		let work = try definition("Work"), walk = try definition("Walk")
		let first = try activity(work, to: boundary, note: "Earlier"), firstID = id(first)
		let second = try activity(walk, from: boundary, note: "Still going"), secondID = id(second)
		let concurrent = try activity(walk, from: start.addingTimeInterval(60.125), note: "Other Walk")
		let music = try activity(definition("Music"), note: "Independent")
		let otherBefore = try state(id(concurrent)), musicBefore = try state(id(music)), before = try stored()
		let result = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
		XCTAssertEqual(try state(firstID).end, movedBoundary); XCTAssertEqual(try state(secondID).start, movedBoundary)
		XCTAssertNil(try state(secondID).end)
		XCTAssertEqual(try state(id(concurrent)), otherBefore); XCTAssertEqual(try state(id(music)), musicBefore)
		_ = try ActivityQuickRecorder.undo(token(result))
		XCTAssertEqual(try stored(), before); XCTAssertNil(try state(secondID).end)
	}

	func testMinuteBackdatingZerosTheNewSharedBoundaryWithoutRoundingOuterDates() throws {
		let first = try activity(definition("Work"), to: boundary), firstID = id(first)
		let second = try activity(definition("Walk"), from: boundary, to: end), secondID = id(second)
		var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		let chosen = try ActivityBackdate.date(value: 30, unit: .minute, now: now, calendar: calendar)
		let before = try stored(), result = try ActivityBoundaryService.move(choice(first, second), to: chosen, recordedAt: now)
		XCTAssertEqual(calendar.component(.second, from: chosen), 0)
		XCTAssertEqual(chosen.timeIntervalSince1970.rounded(.down), chosen.timeIntervalSince1970)
		XCTAssertEqual(try state(firstID).end, chosen); XCTAssertEqual(try state(secondID).start, chosen)
		XCTAssertEqual(try state(firstID).start, start); XCTAssertEqual(try state(secondID).end, end)
		_ = try ActivityQuickRecorder.undo(token(result)); XCTAssertEqual(try stored(), before)
	}

	func testExplicitShortPartsOfTheSameActivityBypassAutoIgnoreAndAutoNote() throws {
		settings.setAutoIgnoreEnabled(true); settings.setAutoIgnoreSeconds(60)
		let work = try definition("Short", autoNote: true)
		let first = try activity(work, from: now.addingTimeInterval(-10), to: now.addingTimeInterval(-6))
		let second = try activity(work, from: now.addingTimeInterval(-6), to: now.addingTimeInterval(-2))
		let result = try ActivityBoundaryService.move(choice(first, second), to: now.addingTimeInterval(-8), recordedAt: now)
		XCTAssertEqual(try stored().count, 2); XCTAssertTrue(result.recording.autoNoteActivityIDs.isEmpty)
		XCTAssertEqual(try state(id(first)).end, now.addingTimeInterval(-8))
		XCTAssertEqual(try state(id(second)).start, now.addingTimeInterval(-8))
	}

	func testLegacyDisplayConversionCannotShiftTheSharedOrOuterStoredInstants() throws {
		let first = try activity(definition("Work"), to: boundary), firstID = id(first)
		let second = try activity(definition("Walk"), from: boundary, to: end), secondID = id(second)
		let before = try stored()
		DependencyInjector.register([BoundaryDisplayShift()])
		XCTAssertGreaterThan(first.start, now)
		let preview = try choice(first, second)
		XCTAssertEqual(preview.start, start); XCTAssertEqual(preview.boundary, boundary); XCTAssertEqual(preview.end, end)
		let result = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now)
		XCTAssertEqual(try state(firstID).start, start); XCTAssertEqual(try state(secondID).end, end)
		XCTAssertEqual(try state(firstID).end, movedBoundary); XCTAssertEqual(try state(secondID).start, movedBoundary)
		_ = try ActivityQuickRecorder.undo(token(result)); XCTAssertEqual(try stored(), before)
	}

	func testUnchangedBoundaryDoesNotSaveNotifyOrPublishAReceiptAndStillRejectsStaleData() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let preview = try choice(first, second), before = try stored()
		var notifications = 0
		let observer = NotificationCenter.default.addObserver(forName: .activityRecordingChanged, object: nil, queue: nil) { _ in notifications += 1 }
		defer { NotificationCenter.default.removeObserver(observer) }
		let writer = BoundaryCountingContext(concurrencyType: .mainQueueConcurrencyType)
		let result = try ActivityBoundaryService.move(preview, to: boundary, recordedAt: now, contextFactory: { writer })
		XCTAssertFalse(result.recording.didChange); XCTAssertNil(result.undoToken)
		XCTAssertEqual(writer.saveAttempts, 0); XCTAssertEqual(notifications, 0); XCTAssertEqual(try stored(), before)
		try mutate(id(second)) { value, _ in value.note = "Saved after preview" }
		XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: boundary, recordedAt: now))
	}

	func testInvalidSelectionsEmptyNewPartsAndInvalidRecordingDatesCannotChangeEitherRecord() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let preview = try choice(first, second), before = try stored()
		for invalidID in ["", "not-an-object-id", id(first.definition), id(settings)] {
			XCTAssertThrowsError(try ActivityBoundaryService.choices(activityID: invalidID, asOf: now))
			XCTAssertEqual(try stored(), before)
		}
		for chosen in [start.addingTimeInterval(-1), start, end, end.addingTimeInterval(0.125), now,
			Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: .infinity), Date.distantFuture.addingTimeInterval(1)] {
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: chosen, recordedAt: now))
			XCTAssertEqual(try stored(), before)
		}
		for invalid in [Date(timeIntervalSinceReferenceDate: .nan), Date(timeIntervalSinceReferenceDate: .infinity), Date.distantFuture.addingTimeInterval(1)] {
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: invalid))
			XCTAssertThrowsError(try ActivityBoundaryService.choices(activityID: id(first), asOf: invalid))
			XCTAssertEqual(try stored(), before)
		}
	}

	func testRunningSecondPartCannotBeMovedToNowOrTheFuture() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary)
		let preview = try choice(first, second), before = try stored()
		for chosen in [start, now, now.addingTimeInterval(0.125)] {
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: chosen, recordedAt: now))
		}
		XCTAssertEqual(try stored(), before)
	}

	func testSavedEditsToEitherRecordRejectThePreviewAndPreserveEveryNewValue() throws {
		for firstHalf in [true, false] {
			for kind in ["note", "boundary", "metadata", "source", "tags", "definition"] {
				let first = try activity(definition("First \(firstHalf)-\(kind)"), to: boundary)
				let second = try activity(definition("Second \(firstHalf)-\(kind)"), from: boundary, to: end)
				let replacement = try definition("Replacement \(firstHalf)-\(kind)"), replacementID = id(replacement)
				let preview = try choice(first, second), editedID = id(firstHalf ? first : second)
				try mutate(editedID) { value, context in
					switch kind {
					case "note": value.note = "Saved later"
					case "boundary": value.setValue(value.storedStartDate.addingTimeInterval(0.125), forKey: "startDate")
					case "metadata": value.setValue(nil, forKey: "endDateSetAt")
					case "source": value.setSource(.aTracker)
					case "definition": value.definition = try self.object(replacementID, type: ActivityDefinition.self, in: context)
					default:
						let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: Tag.entityName, in: context))
						let tag = Tag(entity: entity, insertInto: context); tag.name = "Saved later"; value.addToTags(tag)
					}
				}
				let newer = try stored()
				XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now))
				XCTAssertEqual(try stored(), newer)
			}
		}
	}

	func testDeletingEitherRecordOrAReferencedDefinitionOrTagInvalidatesThePreview() throws {
		for kind in ["first", "second", "first definition", "second definition", "tag"] {
			let firstDefinition = try definition("First \(kind)"), secondDefinition = try definition("Second \(kind)")
			let first = try activity(firstDefinition, to: boundary), second = try activity(secondDefinition, from: boundary, to: end)
			let originalTag = try tag("Saved tag \(kind)", on: second)
			let preview = try choice(first, second), writer = independentContext(); defer { writer.reset() }
			switch kind {
			case "first": writer.delete(try object(id(first), type: Activity.self, in: writer))
			case "second": writer.delete(try object(id(second), type: Activity.self, in: writer))
			case "first definition": writer.delete(try object(id(firstDefinition), type: ActivityDefinition.self, in: writer))
			case "second definition": writer.delete(try object(id(secondDefinition), type: ActivityDefinition.self, in: writer))
			default: writer.delete(try object(id(originalTag), type: Tag.self, in: writer))
			}
			try writer.save()
			let newer = try stored()
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now))
			XCTAssertEqual(try stored(), newer)
		}
	}

	func testPendingEditsOnEitherRecordStayPendingAndMovingWorksAfterDiscardingThem() throws {
		for firstHalf in [true, false] {
			let first = try activity(definition("First \(firstHalf)"), to: boundary)
			let second = try activity(definition("Second \(firstHalf)"), from: boundary, to: end)
			let preview = try choice(first, second), before = try stored(), pending = firstHalf ? first : second
			pending.note = "Unsaved editor text"
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now))
			XCTAssertEqual(pending.note, "Unsaved editor text"); XCTAssertTrue(container.viewContext.hasChanges)
			XCTAssertEqual(try stored(), before)
			container.viewContext.rollback()
			_ = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now)
			XCTAssertEqual(try state(id(first)).end, movedBoundary); XCTAssertEqual(try state(id(second)).start, movedBoundary)
		}
	}

	func testPendingDefinitionOrTagEditsAreNotSavedOrDiscardedByBoundaryMovement() throws {
		let firstDefinition = try definition("Work"), secondDefinition = try definition("Walk")
		let first = try activity(firstDefinition, to: boundary), second = try activity(secondDefinition, from: boundary, to: end)
		let firstTag = try tag("First tag", on: first), secondTag = try tag("Second tag", on: second)
		let preview = try choice(first, second), before = try stored()
		for object in [firstDefinition as NSManagedObject, secondDefinition as NSManagedObject, firstTag as NSManagedObject, secondTag as NSManagedObject] {
			object.setValue("Pending rename", forKey: "name")
			XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now))
			XCTAssertEqual(object.value(forKey: "name") as? String, "Pending rename")
			XCTAssertEqual(try stored(), before); XCTAssertTrue(container.viewContext.hasChanges)
			container.viewContext.rollback()
		}
	}

	func testUnrelatedPendingNotesAndSharedInverseCollectionsRemainUnsaved() throws {
		let work = try definition("Work"), first = try activity(work, to: boundary)
		let second = try activity(definition("Walk"), from: boundary, to: end), shared = try tag("Shared", on: first)
		let music = try activity(definition("Music"), note: "Saved music"), musicID = id(music)
		let preview = try choice(first, second)
		music.note = "Pending music"
		let pending = Activity(entity: try entity(Activity.entityName), insertInto: container.viewContext)
		pending.definition = work; pending.start = now; pending.note = "Pending Work"; pending.addToTags(shared)
		let pendingTag = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pendingTag.name = "Pending tag"
		_ = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now)
		XCTAssertEqual(try stored().count, 3); XCTAssertEqual(try state(musicID).note, "Saved music")
		XCTAssertEqual(music.note, "Pending music"); XCTAssertTrue(pending.isInserted); XCTAssertTrue(pendingTag.isInserted)
		XCTAssertTrue(container.viewContext.hasChanges)
		XCTAssertFalse(try stored().contains { $0.note == "Pending Work" })
	}

	func testAReplacedStoreCannotUseTheOldBoundarySnapshot() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let preview = try choice(first, second), original = try stored(), originalDirectory = directory!
		try closeStore()
		directory = originalDirectory.appendingPathComponent("replacement")
		defer { directory = originalDirectory }
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try openStore()
		_ = try activity(definition("Replacement record"), note: "Keep replacement store")
		let replacement = try stored()
		XCTAssertThrowsError(try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now))
		XCTAssertEqual(try stored(), replacement)
		try closeStore(); directory = originalDirectory; try openStore()
		XCTAssertEqual(try stored(), original)
	}

	func testFailedMoveSaveRollsBackBothBoundsAndCannotPublishAReceiptOrLeakToRootSave() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let preview = try choice(first, second), before = try stored()
		let pending = Tag(entity: try entity(Tag.entityName), insertInto: container.viewContext); pending.name = "Pending"
		let writer = BoundaryFailingContext(concurrencyType: .mainQueueConcurrencyType)
		var published: ActivityUndoableRecordingResult?
		do {
			published = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now, contextFactory: { writer })
			XCTFail("A failed boundary save must throw")
		} catch { XCTAssertEqual((error as NSError).domain, "ActivityBoundaryWriteFailure") }
		XCTAssertNil(published); XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges)
		XCTAssertEqual(try stored(), before); XCTAssertTrue(pending.isInserted)
		try container.viewContext.save(); XCTAssertEqual(try stored(), before)
		let later = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now)
		_ = try ActivityQuickRecorder.undo(token(later)); XCTAssertEqual(try stored(), before)
	}

	func testFailedUndoSavePreservesBothMovedRecordsAndOnlySuccessfulUndoConsumesTheReceipt() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let before = try stored(), result = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
		let receipt = try token(result), afterMove = try stored(), writer = BoundaryFailingContext(concurrencyType: .mainQueueConcurrencyType)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt, contextFactory: { writer })) { error in
			XCTAssertEqual((error as NSError).domain, "ActivityBoundaryWriteFailure")
		}
		XCTAssertEqual(writer.saveAttempts, 1); XCTAssertFalse(writer.hasChanges); XCTAssertEqual(try stored(), afterMove)
		_ = try ActivityQuickRecorder.undo(receipt); XCTAssertEqual(try stored(), before)
		XCTAssertThrowsError(try ActivityQuickRecorder.undo(receipt)); XCTAssertEqual(try stored(), before)
	}

	func testNewSavedEditsOrAnAffectedRestartBlockUndoWithoutOverwritingNewHistory() throws {
		for kind in ["first note", "second note", "restart"] {
			let work = try definition("Work \(kind)"), walk = try definition("Walk \(kind)")
			let first = try activity(work, to: boundary), second = try activity(walk, from: boundary, to: end)
			let result = try ActivityBoundaryService.move(choice(first, second), to: movedBoundary, recordedAt: now)
			if kind == "restart" { _ = try ActivityQuickRecorder.start(definitionID: id(walk), at: now, recordedAt: now) }
			else { try mutate(id(kind == "first note" ? first : second)) { value, _ in value.note = "Saved after moving" } }
			let newer = try stored()
			XCTAssertThrowsError(try ActivityQuickRecorder.undo(token(result)))
			XCTAssertEqual(try stored(), newer)
		}
	}

	func testMoveAndUndoEachPublishAfterOneAtomicSaveWithBothSharedBoundsConsistent() throws {
		let first = try activity(definition("Work"), to: boundary), second = try activity(definition("Walk"), from: boundary, to: end)
		let preview = try choice(first, second), before = try stored()
		var observed: [[StoredActivity]] = []
		let observer = NotificationCenter.default.addObserver(forName: .activityRecordingChanged, object: nil, queue: nil) { _ in
			if let saved = try? self.stored() { observed.append(saved) }
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		let writer = BoundaryCountingContext(concurrencyType: .mainQueueConcurrencyType)
		let result = try ActivityBoundaryService.move(preview, to: movedBoundary, recordedAt: now, contextFactory: { writer })
		let afterMove = try stored()
		XCTAssertEqual(writer.saveAttempts, 1); XCTAssertEqual(observed, [afterMove])
		XCTAssertEqual(try state(id(first)).end, try state(id(second)).start)
		let undoWriter = BoundaryCountingContext(concurrencyType: .mainQueueConcurrencyType)
		_ = try ActivityQuickRecorder.undo(token(result), contextFactory: { undoWriter })
		XCTAssertEqual(undoWriter.saveAttempts, 1); XCTAssertEqual(observed, [afterMove, before])
		XCTAssertEqual(try stored(), before)
	}
}
