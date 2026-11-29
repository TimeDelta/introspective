import CoreData
import Foundation

import DependencyInjection
import Persistence

/// Two saved instances that meet at exactly one stored instant. The preview
/// contains values only; merging rechecks both records in a fresh writer.
public struct ActivityMergeSnapshot: Equatable {
	public let firstID: String
	public let secondID: String
	public let name: String
	public let start: Date
	public let boundary: Date
	public let end: Date?
	public let firstNote: String?
	public let secondNote: String?
	public let mergedNote: String?
	public let tagNames: [String]
	fileprivate let first: ActivityMergeState
	fileprivate let second: ActivityMergeState
	fileprivate let stores: [ActivityMergeStore]

	fileprivate init(firstID: String, secondID: String, name: String, first: ActivityMergeState,
		second: ActivityMergeState, mergedNote: String?, tagNames: [String], stores: [ActivityMergeStore]) {
		self.firstID = firstID; self.secondID = secondID; self.name = name
		start = first.start; boundary = second.start; end = second.end
		firstNote = first.note; secondNote = second.note; self.mergedNote = mergedNote
		self.tagNames = tagNames; self.first = first; self.second = second; self.stores = stores
	}
}

fileprivate struct ActivityMergeState: Equatable {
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

fileprivate struct ActivityMergeStore: Equatable {
	let uuid: String
	let type: String
	let url: URL?
}

/// Call on the main queue. Explicit history repair keeps short records and
/// does not request Auto-Note. Other overlapping activities remain independent.
public enum ActivityMergeService {
	/// Read just the records touching either boundary of this saved instance.
	/// A gap, however small, is never silently added to the recorded interval.
	public static func choices(activityID: String, asOf: Date = Date()) throws -> [ActivityMergeSnapshot] {
		guard validDate(asOf) else { throw conflict() }
		return try ActivityQuickRecorder.read { context, coordinator in
			let source = try requiredActivity(activityID, in: context, coordinator: coordinator)
			let sourceState = try savedState(source)
			try rejectPendingChanges(activityIDs: [activityID], definitionID: sourceState.definitionID,
				tagIDs: sourceState.tagIDs)
			guard validRecord(sourceState, asOf: asOf) else { return [] }
			let request = Activity.fetchRequest()
			var touching = [NSPredicate(format: "endDate == %@", sourceState.start as NSDate)]
			if let end = sourceState.end { touching.append(NSPredicate(format: "startDate == %@", end as NSDate)) }
			request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
				NSPredicate(format: "SELF != %@ AND definition == %@ AND source == %@",
					source.objectID, source.definition, NSNumber(value: sourceState.source)),
				NSCompoundPredicate(orPredicateWithSubpredicates: touching),
			])
			request.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: true)]
			let stores = try storeState(coordinator)
			var results: [ActivityMergeSnapshot] = []
			for neighbor in try context.fetch(request) {
				let neighborState = try savedState(neighbor)
				let first: Activity, second: Activity
				let firstState: ActivityMergeState, secondState: ActivityMergeState
				if neighborState.end == sourceState.start {
					first = neighbor; firstState = neighborState; second = source; secondState = sourceState
				} else {
					first = source; firstState = sourceState; second = neighbor; secondState = neighborState
				}
				guard canMerge(firstState, secondState, asOf: asOf) else { continue }
				try rejectPendingChanges(activityIDs: [identifier(first), identifier(second)],
					definitionID: firstState.definitionID, tagIDs: firstState.tagIDs.union(secondState.tagIDs))
				let tags = mergedTags(first, second)
				let tagNames = tags.sorted {
					let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
					return comparison == .orderedSame ? identifier($0) < identifier($1) : comparison == .orderedAscending
				}.map { $0.name }
				results.append(ActivityMergeSnapshot(firstID: identifier(first), secondID: identifier(second),
					name: first.definition.name, first: firstState, second: secondState,
					mergedNote: mergeNotes(firstState.note, secondState.note), tagNames: tagNames, stores: stores))
			}
			return results.sorted {
				if $0.start != $1.start { return $0.start < $1.start }
				if $0.boundary != $1.boundary { return $0.boundary < $1.boundary }
				if $0.firstID != $1.firstID { return $0.firstID < $1.firstID }
				return $0.secondID < $1.secondID
			}
		}
	}

	@discardableResult public static func merge(_ snapshot: ActivityMergeSnapshot,
		recordedAt: Date = Date()) throws -> ActivityUndoableRecordingResult {
		try merge(snapshot, recordedAt: recordedAt,
			contextFactory: { NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType) })
	}

	@discardableResult internal static func merge(_ snapshot: ActivityMergeSnapshot, recordedAt: Date,
		contextFactory: () -> NSManagedObjectContext) throws -> ActivityUndoableRecordingResult {
		guard validDate(recordedAt) else { throw conflict() }
		return try ActivityQuickRecorder.changeWithUndo(at: snapshot.boundary, recordedAt: recordedAt,
			contextFactory: contextFactory, prepare: { context, coordinator in
				guard snapshot.firstID != snapshot.secondID,
					try storeState(coordinator) == snapshot.stores else { throw conflict() }
				let first = try requiredActivity(snapshot.firstID, in: context, coordinator: coordinator)
				let second = try requiredActivity(snapshot.secondID, in: context, coordinator: coordinator)
				return (activities: [first, second], definitionIDs: [snapshot.first.definitionID])
			}) { context, coordinator in
			let first = try requiredActivity(snapshot.firstID, in: context, coordinator: coordinator)
			let second = try requiredActivity(snapshot.secondID, in: context, coordinator: coordinator)
			let firstState = try savedState(first), secondState = try savedState(second)
			guard firstState == snapshot.first, secondState == snapshot.second,
				canMerge(firstState, secondState, asOf: recordedAt) else { throw conflict() }
			try rejectPendingChanges(activityIDs: [snapshot.firstID, snapshot.secondID],
				definitionID: firstState.definitionID, tagIDs: firstState.tagIDs.union(secondState.tagIDs))
			let tags = mergedTags(first, second)
			// Preserve raw outer provenance, including nil legacy values. No new
			// boundary is estimated, so no date passes through a rounding helper.
			first.setValue(secondState.end, forKey: "endDate")
			first.setValue(secondState.endSetAt, forKey: "endDateSetAt")
			first.setValue(secondState.endZone, forKey: "endDateTimeZoneId")
			first.setValue(mergeNotes(firstState.note, secondState.note), forKey: "note")
			first.setValue(NSSet(array: tags), forKey: "tags")
			context.delete(second)
			return ActivityRecordingResult(startedActivityID: secondState.end == nil ? snapshot.firstID : nil,
				stoppedActivityIDs: [snapshot.secondID], didChange: true)
		}
	}

	private static func canMerge(_ first: ActivityMergeState, _ second: ActivityMergeState, asOf: Date) -> Bool {
		first.definitionID == second.definitionID && first.source == second.source &&
			validRecord(first, asOf: asOf) && validRecord(second, asOf: asOf) && first.end == second.start
	}
	private static func validRecord(_ value: ActivityMergeState, asOf: Date) -> Bool {
		guard validDate(value.start), value.start < asOf else { return false }
		if let end = value.end { return validDate(end) && end > value.start && end <= asOf }
		return true
	}
	private static func validDate(_ value: Date) -> Bool {
		value.timeIntervalSinceReferenceDate.isFinite && value >= .distantPast && value <= .distantFuture
	}
	private static func mergeNotes(_ first: String?, _ second: String?) -> String? {
		if first == second { return first }
		if first?.isEmpty != false { return second ?? first }
		if second?.isEmpty != false { return first }
		return first! + "\n\n" + second!
	}
	private static func mergedTags(_ first: Activity, _ second: Activity) -> [Tag] {
		var byID: [String: Tag] = [:]
		for tag in first.tagsArray() + second.tagsArray() { byID[identifier(tag)] = tag }
		return byID.keys.sorted().compactMap { byID[$0] }
	}

	private static func savedState(_ value: Activity) throws -> ActivityMergeState {
		guard let definition = value.value(forKey: "definition") as? ActivityDefinition,
			let start = value.value(forKey: "startDate") as? Date,
			let source = value.value(forKey: "source") as? NSNumber,
			let tags = value.value(forKey: "tags") as? NSSet else { throw conflict() }
		let tagObjects = tags.allObjects.compactMap { $0 as? Tag }
		guard tagObjects.count == tags.count, !definition.objectID.isTemporaryID,
			tagObjects.allSatisfy({ !$0.objectID.isTemporaryID }) else { throw conflict() }
		return ActivityMergeState(definitionID: identifier(definition), tagIDs: Set(tagObjects.map(identifier)),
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
	private static func rejectPendingChanges(activityIDs: Set<String>, definitionID: String, tagIDs: Set<String>) throws {
		let root = injected(Database.self).fetchedResultsController(type: Activity.self,
			sortDescriptors: [NSSortDescriptor(key: "startDate", ascending: true)]).managedObjectContext
		for object in root.insertedObjects.union(root.updatedObjects).union(root.deletedObjects) {
			let id = identifier(object)
			if activityIDs.contains(id) { throw conflict() }
			if id == definitionID || tagIDs.contains(id) {
				if object.isInserted || object.isDeleted ||
					!Set(object.changedValues().keys).subtracting(["activities"]).isEmpty { throw conflict() }
			}
		}
	}
	private static func storeState(_ coordinator: NSPersistentStoreCoordinator) throws -> [ActivityMergeStore] {
		try coordinator.persistentStores.map { store in
			guard let uuid = coordinator.metadata(for: store)[NSStoreUUIDKey] as? String else { throw conflict() }
			return ActivityMergeStore(uuid: uuid, type: store.type, url: store.url?.standardizedFileURL)
		}.sorted { ($0.uuid, $0.url?.absoluteString ?? "") < ($1.uuid, $1.url?.absoluteString ?? "") }
	}
	private static func conflict() -> ActivityRecordingError {
		ActivityRecordingError("These activities have changed or no longer meet at the same time. Finish or cancel pending edits, then reopen Merge and try again.")
	}
	private static func identifier(_ value: NSManagedObject) -> String {
		value.objectID.uriRepresentation().absoluteString
	}
}
