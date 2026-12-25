import CoreData
import Foundation

import Common

/// Reads the records behind `MoodAssociationAnalysis` on a private context, as plain values, so the
/// analysis itself never touches managed objects.
public enum MoodAssociationService {
	/// How many local calendar days, ending today, the analysis may look back over.
	public static let windowChoices = [90, 180, 365]

	public static func analyze(lastDays days: Int, asOf: Date = Date(),
		calendar: Calendar = .autoupdatingCurrent) throws -> MoodAssociationAnalysis {
		let interval = MoodReviewSummary.dateInterval(forLastDays: days, endingOn: asOf, calendar: calendar)
		let start = interval.start as NSDate, end = min(interval.end, asOf) as NSDate
		let records = try ActivityQuickRecorder.read { context, _ -> (
			[MoodReviewObservation], [ActivityReviewRecord], [MoodAssociationDose]
		) in
			let moodRequest = MoodImpl.fetchRequest()
			moodRequest.predicate = NSPredicate(format: "timestamp >= %@ AND timestamp < %@", start, end)
			let moods = MoodWeeklyReview.observations(for: try context.fetch(moodRequest))

			let activityRequest = Activity.fetchRequest()
			activityRequest.predicate = NSPredicate(format: "definition != nil AND startDate < %@ AND (endDate == nil OR endDate > %@)",
				end, start)
			activityRequest.relationshipKeyPathsForPrefetching = ["definition"]
			let activities = try context.fetch(activityRequest).map { activity in
				ActivityReviewRecord(id: identifier(activity), definitionID: identifier(activity.definition),
					name: activity.definition.name, start: activity.storedStartDate, end: activity.storedEndDate)
			}

			let doseRequest = MedicationDose.fetchRequest()
			doseRequest.predicate = NSPredicate(format: "timestamp >= %@ AND timestamp < %@", start, end)
			doseRequest.relationshipKeyPathsForPrefetching = ["medication"]
			let doses = try context.fetch(doseRequest).compactMap { dose -> MoodAssociationDose? in
				// The stored instant, without the display-time zone shift, so days match the other records.
				guard let date = dose.value(forKey: "timestamp") as? Date else { return nil }
				return MoodAssociationDose(medicationID: identifier(dose.medication), name: dose.medication.name, date: date)
			}
			return (moods, activities, doses)
		}
		return MoodAssociationAnalysis(moods: records.0, activities: records.1, doses: records.2,
			interval: interval, asOf: asOf, calendar: calendar)
	}

	private static func identifier(_ object: NSManagedObject) -> String {
		object.objectID.uriRepresentation().absoluteString
	}
}
