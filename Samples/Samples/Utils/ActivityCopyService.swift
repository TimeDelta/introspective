import CoreData
import Foundation

import Common
import DependencyInjection
import Persistence

/// A completed saved activity used as a template. Destination times remain an
/// explicit choice; source timestamps and import provenance are never cloned.
public struct ActivityCopySnapshot: Equatable {
	public let activityID: String
	public let definitionID: String
	public let name: String
	public let start: Date
	public let end: Date
	public var note: String? { state.note }
	public let tagNames: [String]
	fileprivate let state: ActivityCopyState
	fileprivate let stores: [ActivityCopyStore]

	fileprivate init(activityID: String, name: String, state: ActivityCopyState, end: Date,
		tagNames: [String], stores: [ActivityCopyStore]) {
		self.activityID = activityID; definitionID = state.definitionID; self.name = name
		start = state.start; self.end = end; self.tagNames = tagNames
		self.state = state; self.stores = stores
	}
}

fileprivate struct ActivityCopyState: Equatable {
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

fileprivate struct ActivityCopyStore: Equatable {
	let uuid: String
	let type: String
	let url: URL?
}

/// Reuse a completed activity's content for a new explicit interval. Call on
/// the main queue, like the recorder. The original is never changed or saved.
public enum ActivityCopyService {
	public static func snapshot(activityID: String, asOf: Date = Date()) throws -> ActivityCopySnapshot {
		guard validDate(asOf) else { throw invalidSource() }
		return try ActivityQuickRecorder.read { context, coordinator in
			let source = try requiredActivity(activityID, in: context, coordinator: coordinator)
			let state = try savedState(source)
			guard validSource(state, asOf: asOf), let end = state.end else { throw invalidSource() }
			try rejectPendingChanges(activityID: activityID, definitionID: state.definitionID, tagIDs: state.tagIDs)
			let tagNames = source.tagsArray().sorted {
				let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
				return comparison == .orderedSame ? identifier($0) < identifier($1) : comparison == .orderedAscending
			}.map { $0.name }
			return ActivityCopySnapshot(activityID: activityID, name: source.definition.name, state: state,
				end: end, tagNames: tagNames, stores: try storeState(coordinator))
		}
	}

	@discardableResult public static func copy(_ snapshot: ActivityCopySnapshot, from start: Date,
		to end: Date, recordedAt: Date = Date()) throws -> ActivityUndoableRecordingResult {
		try copy(snapshot, from: start, to: end, recordedAt: recordedAt,
			contextFactory: { NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType) })
	}

	@discardableResult internal static func copy(_ snapshot: ActivityCopySnapshot, from start: Date,
		to end: Date, recordedAt: Date, contextFactory: () -> NSManagedObjectContext) throws -> ActivityUndoableRecordingResult {
		guard validDate(start), validDate(end), validDate(recordedAt), start < end, end <= recordedAt else {
			throw invalidTime()
		}
		return try ActivityQuickRecorder.changeWithUndo(at: start, recordedAt: recordedAt,
			contextFactory: contextFactory, prepare: { _, coordinator in
				guard try storeState(coordinator) == snapshot.stores else { throw conflict() }
				// Undo owns only the newly created record. The source remains
				// independent after a successful copy and may be edited later.
				return (activities: [], definitionIDs: [snapshot.definitionID])
			}) { context, coordinator in
			let source = try requiredActivity(snapshot.activityID, in: context, coordinator: coordinator)
			let current = try savedState(source)
			guard current == snapshot.state, validSource(current, asOf: recordedAt) else { throw conflict() }
			try rejectPendingChanges(activityID: snapshot.activityID,
				definitionID: current.definitionID, tagIDs: current.tagIDs)
			let occupied = Activity.fetchRequest()
			occupied.predicate = NSPredicate(format:
				"definition == %@ AND startDate < %@ AND (endDate == nil OR (endDate > startDate AND endDate > %@))",
				source.definition, end as NSDate, start as NSDate)
			occupied.fetchLimit = 1
			guard try context.fetch(occupied).isEmpty else {
				throw ActivityRecordingError("This time overlaps another record of this activity. Choose a separate interval for the copy.")
			}
			guard let entity = NSEntityDescription.entity(forEntityName: Activity.entityName, in: context) else {
				throw ActivityRecordingError("Open Introspective to set up activity recording.")
			}
			let value = Activity(entity: entity, insertInto: context)
			let zone = injected(CalendarUtil.self).currentTimeZone().identifier
			value.definition = source.definition
			value.setSource(.introspective)
			value.setValue(start, forKey: "startDate")
			value.setValue(recordedAt, forKey: "startDateSetAt")
			value.setValue(zone, forKey: "startDateTimeZoneId")
			value.setValue(end, forKey: "endDate")
			value.setValue(recordedAt, forKey: "endDateSetAt")
			value.setValue(zone, forKey: "endDateTimeZoneId")
			value.setValue(current.note, forKey: "note")
			value.setValue(source.tags, forKey: "tags")
			try context.obtainPermanentIDs(for: [value])
			let id = identifier(value)
			return ActivityRecordingResult(startedActivityID: id,
				autoNoteActivityIDs: source.definition.autoNote ? [id] : [], didChange: true)
		}
	}

	private static func validSource(_ value: ActivityCopyState, asOf: Date) -> Bool {
		guard validDate(value.start), let end = value.end, validDate(end) else { return false }
		return value.start < end && end <= asOf
	}
	private static func validDate(_ value: Date) -> Bool {
		value.timeIntervalSinceReferenceDate.isFinite && value >= .distantPast && value <= .distantFuture
	}
	private static func savedState(_ value: Activity) throws -> ActivityCopyState {
		guard let definition = value.value(forKey: "definition") as? ActivityDefinition,
			let start = value.value(forKey: "startDate") as? Date,
			let source = value.value(forKey: "source") as? NSNumber,
			let tags = value.value(forKey: "tags") as? NSSet else { throw conflict() }
		let tagObjects = tags.allObjects.compactMap { $0 as? Tag }
		guard tagObjects.count == tags.count, !definition.objectID.isTemporaryID,
			tagObjects.allSatisfy({ !$0.objectID.isTemporaryID }) else { throw conflict() }
		return ActivityCopyState(definitionID: identifier(definition), tagIDs: Set(tagObjects.map(identifier)),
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
	private static func rejectPendingChanges(activityID: String, definitionID: String, tagIDs: Set<String>) throws {
		let root = injected(Database.self).fetchedResultsController(type: Activity.self,
			sortDescriptors: [NSSortDescriptor(key: "startDate", ascending: true)]).managedObjectContext
		for object in root.insertedObjects.union(root.updatedObjects).union(root.deletedObjects) {
			let id = identifier(object)
			if id == activityID { throw conflict() }
			if id == definitionID || tagIDs.contains(id) {
				if object.isInserted || object.isDeleted ||
					!Set(object.changedValues().keys).subtracting(["activities"]).isEmpty { throw conflict() }
			}
			if object.entity.name == Activity.entityName {
				let current = relationshipID(object.value(forKey: "definition"))
				let committed = relationshipID(object.committedValues(forKeys: ["definition"])["definition"])
				if current == definitionID || committed == definitionID { throw conflict() }
			}
		}
	}
	private static func relationshipID(_ value: Any?) -> String? {
		if let object = value as? NSManagedObject { return identifier(object) }
		if let objectID = value as? NSManagedObjectID { return objectID.uriRepresentation().absoluteString }
		return nil
	}
	private static func storeState(_ coordinator: NSPersistentStoreCoordinator) throws -> [ActivityCopyStore] {
		try coordinator.persistentStores.map { store in
			guard let uuid = coordinator.metadata(for: store)[NSStoreUUIDKey] as? String else { throw conflict() }
			return ActivityCopyStore(uuid: uuid, type: store.type, url: store.url?.standardizedFileURL)
		}.sorted { ($0.uuid, $0.url?.absoluteString ?? "") < ($1.uuid, $1.url?.absoluteString ?? "") }
	}
	private static func invalidSource() -> ActivityRecordingError {
		ActivityRecordingError("Choose a completed activity with a positive interval ending at or before now.")
	}
	private static func invalidTime() -> ActivityRecordingError {
		ActivityRecordingError("Choose a positive activity interval ending at or before now for the copy.")
	}
	private static func conflict() -> ActivityRecordingError {
		ActivityRecordingError("This activity has changed. Finish or cancel pending edits, then reopen Copy and try again.")
	}
	private static func identifier(_ value: NSManagedObject) -> String {
		value.objectID.uriRepresentation().absoluteString
	}
}
