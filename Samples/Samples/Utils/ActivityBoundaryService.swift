import CoreData
import Foundation

import Common
import DependencyInjection
import Persistence

/// Two saved records sharing one exact stored instant. The preview contains
/// values only; moving the boundary rechecks both records in a fresh writer.
public struct ActivityBoundarySnapshot: Equatable {
	public let firstID: String
	public let secondID: String
	public let firstName: String
	public let secondName: String
	public let start: Date
	public let boundary: Date
	public let end: Date?
	public var firstNote: String? { first.note }
	public var secondNote: String? { second.note }
	fileprivate let first: ActivityBoundaryState
	fileprivate let second: ActivityBoundaryState
	fileprivate let stores: [ActivityBoundaryStore]

	fileprivate init(firstID: String, secondID: String, firstName: String, secondName: String,
		first: ActivityBoundaryState, second: ActivityBoundaryState, stores: [ActivityBoundaryStore]) {
		self.firstID = firstID; self.secondID = secondID
		self.firstName = firstName; self.secondName = secondName
		start = first.start; boundary = second.start; end = second.end
		self.first = first; self.second = second; self.stores = stores
	}
}

fileprivate struct ActivityBoundaryState: Equatable {
	let definitionID: String
	let tagIDs: Set<String>
	let start: Date
	let startSetAt: Date?
	let startZone: String?
	let end: Date?
	let endSetAt: Date?
	let endZone: String?
	let note: String?
	let source: Int16
}

fileprivate struct ActivityBoundaryStore: Equatable {
	let uuid: String
	let type: String
	let url: URL?
}

/// Correct a remembered switch time without creating a gap or overlap between
/// its two records. Call on the main queue, like the activity recorder.
public enum ActivityBoundaryService {
	/// Read just the saved records touching either boundary of this instance.
	/// Different activity definitions and recording sources remain separate.
	public static func choices(activityID: String, asOf: Date = Date()) throws -> [ActivityBoundarySnapshot] {
		guard validDate(asOf) else { throw conflict() }
		return try ActivityQuickRecorder.read { context, coordinator in
			let source = try requiredActivity(activityID, in: context, coordinator: coordinator)
			let sourceState = try savedState(source)
			try rejectPendingChanges(activityIDs: [activityID], definitionIDs: [sourceState.definitionID],
				tagIDs: sourceState.tagIDs)
			guard validRecord(sourceState, asOf: asOf) else { return [] }
			let request = Activity.fetchRequest()
			var touching = [NSPredicate(format: "endDate == %@", sourceState.start as NSDate)]
			if let end = sourceState.end { touching.append(NSPredicate(format: "startDate == %@", end as NSDate)) }
			request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
				NSPredicate(format: "SELF != %@", source.objectID),
				NSCompoundPredicate(orPredicateWithSubpredicates: touching),
			])
			request.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: true)]
			let stores = try storeState(coordinator)
			var results: [ActivityBoundarySnapshot] = []
			for neighbor in try context.fetch(request) {
				let neighborState = try savedState(neighbor)
				let first: Activity, second: Activity
				let firstState: ActivityBoundaryState, secondState: ActivityBoundaryState
				if neighborState.end == sourceState.start {
					first = neighbor; firstState = neighborState; second = source; secondState = sourceState
				} else {
					first = source; firstState = sourceState; second = neighbor; secondState = neighborState
				}
				guard canAdjust(firstState, secondState, asOf: asOf) else { continue }
				try rejectPendingChanges(activityIDs: [identifier(first), identifier(second)],
					definitionIDs: [firstState.definitionID, secondState.definitionID],
					tagIDs: firstState.tagIDs.union(secondState.tagIDs))
				results.append(ActivityBoundarySnapshot(firstID: identifier(first), secondID: identifier(second),
					firstName: first.definition.name, secondName: second.definition.name,
					first: firstState, second: secondState, stores: stores))
			}
			return results.sorted {
				if $0.start != $1.start { return $0.start < $1.start }
				if $0.boundary != $1.boundary { return $0.boundary < $1.boundary }
				if $0.firstID != $1.firstID { return $0.firstID < $1.firstID }
				return $0.secondID < $1.secondID
			}
		}
	}

	@discardableResult public static func move(_ snapshot: ActivityBoundarySnapshot, to date: Date,
		recordedAt: Date = Date()) throws -> ActivityUndoableRecordingResult {
		try move(snapshot, to: date, recordedAt: recordedAt,
			contextFactory: { NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType) })
	}

	@discardableResult internal static func move(_ snapshot: ActivityBoundarySnapshot, to date: Date,
		recordedAt: Date, contextFactory: () -> NSManagedObjectContext) throws -> ActivityUndoableRecordingResult {
		guard validDate(date), validDate(recordedAt) else { throw invalidTime() }
		return try ActivityQuickRecorder.changeWithUndo(at: date, recordedAt: recordedAt,
			contextFactory: contextFactory, prepare: { context, coordinator in
				guard snapshot.firstID != snapshot.secondID,
					try storeState(coordinator) == snapshot.stores else { throw conflict() }
				let first = try requiredActivity(snapshot.firstID, in: context, coordinator: coordinator)
				let second = try requiredActivity(snapshot.secondID, in: context, coordinator: coordinator)
				return (activities: [first, second],
					definitionIDs: [snapshot.first.definitionID, snapshot.second.definitionID])
			}) { context, coordinator in
			let first = try requiredActivity(snapshot.firstID, in: context, coordinator: coordinator)
			let second = try requiredActivity(snapshot.secondID, in: context, coordinator: coordinator)
			let firstState = try savedState(first), secondState = try savedState(second)
			guard firstState == snapshot.first, secondState == snapshot.second,
				canAdjust(firstState, secondState, asOf: recordedAt) else { throw conflict() }
			try rejectPendingChanges(activityIDs: [snapshot.firstID, snapshot.secondID],
				definitionIDs: [firstState.definitionID, secondState.definitionID],
				tagIDs: firstState.tagIDs.union(secondState.tagIDs))
			guard date > firstState.start, date < (secondState.end ?? recordedAt) else { throw invalidTime() }
			// An unchanged choice neither updates provenance nor replaces Undo.
			guard date != snapshot.boundary else { return ActivityRecordingResult() }
			let zone = injected(CalendarUtil.self).currentTimeZone().identifier
			first.setValue(date, forKey: "endDate")
			first.setValue(recordedAt, forKey: "endDateSetAt")
			first.setValue(zone, forKey: "endDateTimeZoneId")
			second.setValue(date, forKey: "startDate")
			second.setValue(recordedAt, forKey: "startDateSetAt")
			second.setValue(zone, forKey: "startDateTimeZoneId")
			// No record is started, stopped, removed, or auto-ignored by this edit.
			return ActivityRecordingResult(didChange: true)
		}
	}

	private static func canAdjust(_ first: ActivityBoundaryState, _ second: ActivityBoundaryState, asOf: Date) -> Bool {
		validRecord(first, asOf: asOf) && validRecord(second, asOf: asOf) && first.end == second.start
	}
	private static func validRecord(_ value: ActivityBoundaryState, asOf: Date) -> Bool {
		guard validDate(value.start), value.start < asOf else { return false }
		if let end = value.end { return validDate(end) && end > value.start && end <= asOf }
		return true
	}
	private static func validDate(_ value: Date) -> Bool {
		value.timeIntervalSinceReferenceDate.isFinite && value >= .distantPast && value <= .distantFuture
	}
	private static func savedState(_ value: Activity) throws -> ActivityBoundaryState {
		guard let definition = value.value(forKey: "definition") as? ActivityDefinition,
			let start = value.value(forKey: "startDate") as? Date,
			let source = value.value(forKey: "source") as? NSNumber,
			let tags = value.value(forKey: "tags") as? NSSet else { throw conflict() }
		let tagObjects = tags.allObjects.compactMap { $0 as? Tag }
		guard tagObjects.count == tags.count, !definition.objectID.isTemporaryID,
			tagObjects.allSatisfy({ !$0.objectID.isTemporaryID }) else { throw conflict() }
		return ActivityBoundaryState(definitionID: identifier(definition), tagIDs: Set(tagObjects.map(identifier)),
			start: start, startSetAt: value.value(forKey: "startDateSetAt") as? Date,
			startZone: value.value(forKey: "startDateTimeZoneId") as? String,
			end: value.value(forKey: "endDate") as? Date, endSetAt: value.value(forKey: "endDateSetAt") as? Date,
			endZone: value.value(forKey: "endDateTimeZoneId") as? String,
			note: value.value(forKey: "note") as? String, source: source.int16Value)
	}
	private static func requiredActivity(_ id: String, in context: NSManagedObjectContext,
		coordinator: NSPersistentStoreCoordinator) throws -> Activity {
		let objectID = try ActivityQuickRecorder.objectID(id, entity: Activity.entityName, coordinator: coordinator)
		let request = Activity.fetchRequest(); request.predicate = NSPredicate(format: "SELF == %@", objectID); request.fetchLimit = 1
		guard let value = try context.fetch(request).first else { throw conflict() }
		return value
	}
	private static func rejectPendingChanges(activityIDs: Set<String>, definitionIDs: Set<String>, tagIDs: Set<String>) throws {
		let root = injected(Database.self).fetchedResultsController(type: Activity.self,
			sortDescriptors: [NSSortDescriptor(key: "startDate", ascending: true)]).managedObjectContext
		for object in root.insertedObjects.union(root.updatedObjects).union(root.deletedObjects) {
			let id = identifier(object)
			if activityIDs.contains(id) { throw conflict() }
			if definitionIDs.contains(id) || tagIDs.contains(id) {
				if object.isInserted || object.isDeleted ||
					!Set(object.changedValues().keys).subtracting(["activities"]).isEmpty { throw conflict() }
			}
		}
	}
	private static func storeState(_ coordinator: NSPersistentStoreCoordinator) throws -> [ActivityBoundaryStore] {
		try coordinator.persistentStores.map { store in
			guard let uuid = coordinator.metadata(for: store)[NSStoreUUIDKey] as? String else { throw conflict() }
			return ActivityBoundaryStore(uuid: uuid, type: store.type, url: store.url?.standardizedFileURL)
		}.sorted { ($0.uuid, $0.url?.absoluteString ?? "") < ($1.uuid, $1.url?.absoluteString ?? "") }
	}
	private static func conflict() -> ActivityRecordingError {
		ActivityRecordingError("These activities have changed or no longer meet at the same time. Finish or cancel pending edits, then reopen the shared time and try again.")
	}
	private static func invalidTime() -> ActivityRecordingError {
		ActivityRecordingError("Choose a shared time after the first activity's start and before the second activity's end or now.")
	}
	private static func identifier(_ value: NSManagedObject) -> String {
		value.objectID.uriRepresentation().absoluteString
	}
}
