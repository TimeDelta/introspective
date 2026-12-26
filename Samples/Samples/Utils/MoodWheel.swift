import CoreData
import Foundation

import Common
import DependencyInjection
import Persistence

public enum MoodWheelEmotion: String, CaseIterable, Codable, Sendable {
	case joy, interest, calm, sadness, fear, anger, disgust, surprise
	case confidence, boredom, anticipation, attraction, neutral

	private static let pairs: [(MoodWheelEmotion, MoodWheelEmotion)] = [
		(.joy, .sadness), (.interest, .boredom), (.confidence, .fear),
		(.calm, .anger), (.anticipation, .surprise), (.attraction, .disgust),
	]

	/// Start at the top and move clockwise. Each paired feeling is half a turn away.
	public static let wheelOrder = pairs.map { $0.0 } + pairs.map { $0.1 }

	public var opposite: MoodWheelEmotion? {
		guard let index = Self.wheelOrder.firstIndex(of: self) else { return nil }
		return Self.wheelOrder[(index + Self.pairs.count) % Self.wheelOrder.count]
	}

	public var title: String { rawValue.capitalized }
}

public struct MoodWheelFeeling: Codable, Equatable {
	public let emotion: MoodWheelEmotion
	public let level: Int

	public init(emotion: MoodWheelEmotion, level: Int) {
		self.emotion = emotion
		self.level = level
	}
}

public struct MoodWheelDraft: Equatable {
	public var feelings: [MoodWheelFeeling]
	public var note: String

	public init(feelings: [MoodWheelFeeling] = [], note: String = "") {
		self.feelings = feelings
		self.note = note
	}

	public func validate() throws {
		guard !feelings.isEmpty else { throw MoodTrackingError("Choose at least one feeling.") }
		guard Set(feelings.map(\.emotion)).count == feelings.count else {
			throw MoodTrackingError("Choose each feeling only once.")
		}
		if let neutral = feelings.first(where: { $0.emotion == .neutral }) {
			guard feelings.count == 1, neutral.level == 0 else {
				throw MoodTrackingError("Choose Neutral on its own at intensity zero.")
			}
		} else if !feelings.allSatisfy({ (1...5).contains($0.level) }) {
			throw MoodTrackingError("Choose an intensity from 1 to 5 for each feeling.")
		}
	}
}

public struct MoodWheelEntry: Equatable {
	public let id: NSManagedObjectID
	public let date: Date
	public let draft: MoodWheelDraft
}

final class MoodWheelCheckIn: NSManagedObject {
	static let entityName = "MoodWheelCheckIn"
	@NSManaged var timestamp: Date
	@NSManaged var feelingsData: Data
	@NSManaged var note: String?
}

/// Call on the main queue. Each read and write uses a fresh context on the app store.
public enum MoodWheelStore {
	@discardableResult public static func save(_ draft: MoodWheelDraft, editing: MoodWheelEntry? = nil,
		at date: Date = Date()) throws -> MoodWheelEntry {
		try draft.validate()
		let encoder = PropertyListEncoder()
		encoder.outputFormat = .binary
		let feelingsData = try encoder.encode(draft.feelings)
		return try withContext { context, entity in
			let checkIn: MoodWheelCheckIn
			if let editing = editing {
				checkIn = try currentRecord(for: editing, in: context)
			} else {
				guard date.timeIntervalSinceReferenceDate.isFinite else {
					throw MoodTrackingError("Choose a valid check-in time.")
				}
				checkIn = MoodWheelCheckIn(entity: entity, insertInto: context)
				checkIn.timestamp = date
			}
			checkIn.feelingsData = feelingsData
			checkIn.note = draft.note.isEmpty ? nil : draft.note
			try context.save()
			return MoodWheelEntry(id: checkIn.objectID, date: checkIn.timestamp, draft: draft)
		}
	}

	public static func checkIns(from start: Date, to end: Date) throws -> [MoodWheelEntry] {
		guard start.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
			start <= end else { throw MoodTrackingError("Choose a valid check-in date range.") }
		guard start < end else { return [] }
		return try withContext { context, entity in
			let request = NSFetchRequest<MoodWheelCheckIn>(entityName: MoodWheelCheckIn.entityName)
			request.entity = entity
			request.predicate = NSPredicate(format: "timestamp >= %@ AND timestamp < %@", start as NSDate, end as NSDate)
			request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
			return try context.fetch(request).map(snapshot)
		}
	}

	public static func delete(_ entry: MoodWheelEntry) throws {
		try withContext { context, _ in
			let checkIn = try currentRecord(for: entry, in: context)
			context.delete(checkIn)
			try context.save()
		}
	}

	private static func currentRecord(for entry: MoodWheelEntry, in context: NSManagedObjectContext) throws -> MoodWheelCheckIn {
		guard !entry.id.isTemporaryID, entry.id.entity.name == MoodWheelCheckIn.entityName,
			let store = entry.id.persistentStore, store.persistentStoreCoordinator === context.persistentStoreCoordinator,
			let record = try? context.existingObject(with: entry.id) as? MoodWheelCheckIn, !record.isDeleted else {
			throw MoodTrackingError("This check-in is no longer available. Reload your check-ins and try again.")
		}
		guard try snapshot(record) == entry else {
			throw MoodTrackingError("This check-in has changed. Reload your check-ins before editing or deleting it.")
		}
		return record
	}

	private static func snapshot(_ checkIn: MoodWheelCheckIn) throws -> MoodWheelEntry {
		let feelings = try PropertyListDecoder().decode([MoodWheelFeeling].self, from: checkIn.feelingsData)
		let draft = MoodWheelDraft(feelings: feelings, note: checkIn.note ?? "")
		try draft.validate()
		return MoodWheelEntry(id: checkIn.objectID, date: checkIn.timestamp, draft: draft)
	}

	private static func withContext<Value>(_ body: (NSManagedObjectContext, NSEntityDescription) throws -> Value) throws -> Value {
		guard Thread.isMainThread else { throw MoodTrackingError("Open mood check-ins on the main queue.") }
		let root = injected(Database.self).fetchedResultsController(type: MoodImpl.self,
			sortDescriptors: [NSSortDescriptor(key: "timestamp", ascending: true)]).managedObjectContext
		guard let coordinator = root.persistentStoreCoordinator else {
			throw MoodTrackingError("The mood check-in store is unavailable.")
		}
		let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
		context.persistentStoreCoordinator = coordinator
		context.mergePolicy = NSMergePolicy(merge: .errorMergePolicyType)
		guard let entity = NSEntityDescription.entity(forEntityName: MoodWheelCheckIn.entityName, in: context),
			entity.managedObjectClassName == NSStringFromClass(MoodWheelCheckIn.self) else {
			throw MoodTrackingError("The mood check-in store is unavailable.")
		}
		do {
			return try body(context, entity)
		} catch {
			context.rollback()
			throw error
		}
	}
}
