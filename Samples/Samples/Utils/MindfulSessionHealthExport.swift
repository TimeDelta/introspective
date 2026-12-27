//
//  MindfulSessionHealthExport.swift
//  Samples
//

import CoreData
import Foundation
import HealthKit

import Common

/// Saves the time on finished activities with a mindful tag to Apple Health as mindful sessions.
///
/// Each save first deletes the mindful sessions that Introspective saved before, then saves the current ones, so
/// edited, deleted and retagged activities are reflected and nothing is saved twice. HealthKit only lets an app
/// delete what it saved itself, so sessions from other apps are never touched.
///
/// Unchecked because HKHealthStore, documented as thread-safe, isn't marked Sendable in this SDK; its only stored
/// property is a constant. Completions are called on the main queue.
public final class MindfulSessionHealthExport: @unchecked Sendable {
	public enum ExportError: LocalizedError, Equatable {
		case unavailable, authorizationFailed, writeDenied, saveFailed
		public var errorDescription: String? {
			switch self {
			case .unavailable: return String(localized: "Health data is not available on this device.")
			case .authorizationFailed: return String(localized: "Health authorization could not be completed.")
			case .writeDenied:
				return String(localized: "Allow Introspective to write Mindful Minutes in Health Settings, then try again.")
			case .saveFailed: return String(localized: "Health could not save the mindful sessions. Please try again.")
			}
		}
	}

	public static let exportMarker = "com.bnova.Introspective.mindfulExport"
	private let store = SharedHealthStore.store
	private let type = HKCategoryType(.mindfulSession)

	public init() {}

	/// The mindful sessions to save, from activities with any of the tags. Activities still under way are left out.
	public static func sessions(tags: RestfulMindfulTags) throws -> [MindfulSession] {
		let activities = try ActivityQuickRecorder.read { context, _ -> [MindfulSession] in
			let request = Activity.fetchRequest()
			request.predicate = NSPredicate(format: "definition != nil AND endDate != nil")
			request.relationshipKeyPathsForPrefetching = ["definition", "tags", "definition.tags"]
			return try context.fetch(request).compactMap { activity in
				guard let end = activity.storedEndDate,
					tags.isMindful(tagNames: MoodAssociationService.tagNames(of: activity)) else { return nil }
				return MindfulSession(activityID: activity.objectID.uriRepresentation().absoluteString,
					start: activity.storedStartDate, end: end)
			}
		}
		return MindfulSession.sessions(from: activities)
	}

	public static func sample(for session: MindfulSession, type: HKCategoryType) -> HKCategorySample {
		HKCategorySample(type: type, value: HKCategoryValue.notApplicable.rawValue, start: session.start, end: session.end,
			metadata: [
				HKMetadataKeySyncIdentifier: "mindful:" + session.activityID,
				HKMetadataKeySyncVersion: 1,
				exportMarker: true,
			])
	}

	/// Replaces the mindful sessions Introspective saved before with the current ones, and passes on how many were saved.
	public func save(tags: RestfulMindfulTags = RestfulMindfulTagPreferences.shared.tags,
		completion: @escaping (Result<Int, Error>) -> Void) {
		nonisolated(unsafe) let completion = completion
		guard HKHealthStore.isHealthDataAvailable() else {
			DispatchQueue.main.async { completion(.failure(ExportError.unavailable)) }
			return
		}
		let type = self.type
		store.requestAuthorization(toShare: [type], read: []) { success, error in
			DispatchQueue.main.async {
				if let error = error { completion(.failure(error)); return }
				guard success else { completion(.failure(ExportError.authorizationFailed)); return }
				guard self.store.authorizationStatus(for: type) == .sharingAuthorized else {
					completion(.failure(ExportError.writeDenied)); return
				}
				let built: [HKCategorySample]
				do { built = try Self.sessions(tags: tags).map { Self.sample(for: $0, type: type) } }
				catch { completion(.failure(error)); return }
				// Built here and only handed to HealthKit after this; nothing changes them.
				nonisolated(unsafe) let samples = built
				let ours = HKQuery.predicateForObjects(withMetadataKey: Self.exportMarker)
				self.store.deleteObjects(of: type, predicate: ours) { _, _, deleteError in
					if let deleteError = deleteError, (deleteError as? HKError)?.code != .errorNoData {
						DispatchQueue.main.async { completion(.failure(deleteError)) }
						return
					}
					guard !samples.isEmpty else {
						DispatchQueue.main.async { completion(.success(0)) }
						return
					}
					self.store.save(samples) { saved, saveError in
						DispatchQueue.main.async {
							if let saveError = saveError { completion(.failure(saveError)); return }
							completion(saved ? .success(samples.count) : .failure(ExportError.saveFailed))
						}
					}
				}
			}
		}
	}
}
