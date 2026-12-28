import CoreData
import Foundation
import HealthKit

import Common
import DependencyInjection

/// Reads the records behind `MoodAssociationAnalysis` on a private context, as plain values, so the
/// analysis itself never touches managed objects.
public enum MoodAssociationService {
	/// How many local calendar days, ending today, the analysis may look back over.
	public static let windowChoices = [90, 180, 365]

	public static func analyze(lastDays days: Int, measurements: [MoodAssociationMeasurement] = [], asOf: Date = Date(),
		restfulMindfulTags: RestfulMindfulTags = RestfulMindfulTagPreferences.shared.tags,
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
			activityRequest.relationshipKeyPathsForPrefetching = ["definition", "tags", "definition.tags"]
			let activities = try context.fetch(activityRequest).map { activity in
				ActivityReviewRecord(id: identifier(activity), definitionID: identifier(activity.definition),
					name: activity.definition.name, start: activity.storedStartDate, end: activity.storedEndDate,
					tagNames: tagNames(of: activity))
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
			measurements: measurements, restfulMindfulTags: restfulMindfulTags, interval: interval, asOf: asOf,
			calendar: calendar)
	}

	/// The names of an activity's own tags and of its activity type's tags.
	static func tagNames(of activity: Activity) -> Set<String> {
		let tags = (activity.tags.allObjects + activity.definition.tags.allObjects).compactMap { $0 as? Tag }
		return Set(tags.map(\.name))
	}

	/// A Health quantity that Mood Links reads as one value per day.
	struct DailyHealthQuantity {
		let factor: MoodAssociationFactor
		let quantityType: HKQuantityType
		let unit: HKUnit
		let options: HKStatisticsOptions
	}

	/// Exercise minutes are summed per day; resting heart rate and heart rate variability are averaged per day.
	static var dailyHealthQuantities: [DailyHealthQuantity] {
		[
			DailyHealthQuantity(factor: MoodAssociationHealth.exercise,
				quantityType: HKQuantityType(.appleExerciseTime), unit: .minute(), options: .cumulativeSum),
			DailyHealthQuantity(factor: MoodAssociationHealth.restingHeartRate,
				quantityType: HKQuantityType(.restingHeartRate), unit: HKUnit(from: "count/min"), options: .discreteAverage),
			DailyHealthQuantity(factor: MoodAssociationHealth.heartRateVariability,
				quantityType: HKQuantityType(.heartRateVariabilitySDNN), unit: .secondUnit(with: .milli),
				options: .discreteAverage),
		]
	}

	/// The Apple Health types Mood Links reads.
	public static var healthReadPermissions: Set<HKObjectType> {
		Sleep.readPermissions.union(Steps.readPermissions).union(dailyHealthQuantities.map { $0.quantityType as HKObjectType })
	}

	/// Reads daily sleep, steps, exercise minutes, resting heart rate and heart rate variability from Apple Health
	/// for the same days as `analyze(lastDays:)`.
	///
	/// Sleep merges overlapping asleep samples from every source before adding them up, so a night that a
	/// watch and a phone both recorded counts once. The other types use Health's own daily statistics, which
	/// also remove overlaps between sources. Health doesn't say whether read access was denied, so a type with no
	/// access simply has no days. The completion runs on the main queue, with whatever could be read.
	public static func loadHealthMeasurements(lastDays days: Int, asOf: Date = Date(),
		calendar: Calendar = .autoupdatingCurrent,
		completion: @escaping ([MoodAssociationMeasurement]) -> Void) {
		let interval = MoodReviewSummary.dateInterval(forLastDays: days, endingOn: asOf, calendar: calendar)
		let end = min(interval.end, asOf)
		let healthKitUtil = injected(HealthKitUtil.self)
		healthKitUtil.requestReadAuthorization(for: healthReadPermissions) { _ in
			let lock = NSLock()
			var measurements = [MoodAssociationMeasurement]()
			let group = DispatchGroup()

			group.enter()
			_ = healthKitUtil.getSamples(for: Sleep.self, from: interval.start, to: end) { samples, _ in
				let asleep = (samples ?? []).compactMap { sample -> DateInterval? in
					guard let category = sample as? HKCategorySample, Sleep(category).isAsleep == true,
						category.endDate > category.startDate else { return nil }
					return DateInterval(start: category.startDate, end: category.endDate)
				}
				let sleep = MoodAssociationHealth.dailySleepHours(asleep: asleep, calendar: calendar)
				lock.lock(); measurements.append(contentsOf: sleep); lock.unlock()
				group.leave()
			}

			var dayStart = interval.start
			while dayStart < end, let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) {
				let day = dayStart
				group.enter()
				healthKitUtil.calculate(.cumulativeSum, Steps.self, from: day, to: min(dayEnd, end)) { value, _ in
					if let value = value, value.isFinite {
						lock.lock()
						measurements.append(MoodAssociationMeasurement(factor: MoodAssociationHealth.steps, day: day, value: value))
						lock.unlock()
					}
					group.leave()
				}
				dayStart = dayEnd
			}

			if let dailyReader = healthKitUtil as? HealthDailyStatisticsReading {
				for quantity in dailyHealthQuantities {
					group.enter()
					dailyReader.dailyStatistics(for: quantity.quantityType, unit: quantity.unit, options: quantity.options,
						from: interval.start, to: end, calendar: calendar) { valuesByDay in
						lock.lock()
						for (day, value) in valuesByDay {
							measurements.append(MoodAssociationMeasurement(factor: quantity.factor, day: day, value: value))
						}
						lock.unlock()
						group.leave()
					}
				}
			}

			group.notify(queue: .main) {
				lock.lock(); let result = measurements; lock.unlock()
				completion(result)
			}
		}
	}

	private static func identifier(_ object: NSManagedObject) -> String {
		object.objectID.uriRepresentation().absoluteString
	}
}
