//
//  DoseScheduleService.swift
//  Samples
//
//  Copyright © 2026 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

import Common

/// Reads medications and their doses on a private context, as plain values, for `DoseScheduleAnalysis`.
public enum DoseScheduleService {
	/// How many local calendar days, ending today, the check may look back over: 4, 13 or 52 weeks.
	public static let windowChoices = [28, 91, 364]

	public static func analyze(lastDays days: Int, asOf: Date = Date(),
		calendar: Calendar = .autoupdatingCurrent) throws -> DoseScheduleAnalysis {
		let interval = MoodReviewSummary.dateInterval(forLastDays: days, endingOn: asOf, calendar: calendar)
		let start = interval.start as NSDate, end = min(interval.end, asOf) as NSDate
		let medications = try ActivityQuickRecorder.read { context, _ -> [DoseScheduleMedication] in
			let doseRequest = MedicationDose.fetchRequest()
			doseRequest.predicate = NSPredicate(format: "timestamp >= %@ AND timestamp < %@", start, end)
			var doseDatesByMedication = [NSManagedObjectID: [Date]]()
			for dose in try context.fetch(doseRequest) {
				// The stored instant, without the display-time zone shift, so periods match the start date.
				guard let date = dose.value(forKey: "timestamp") as? Date else { continue }
				doseDatesByMedication[dose.medication.objectID, default: []].append(date)
			}
			return try context.fetch(Medication.fetchRequest()).map { medication in
				DoseScheduleMedication(
					id: medication.objectID.uriRepresentation().absoluteString,
					name: medication.name,
					timesPerTimeUnit: medication.frequency?.timesPerTimeUnit,
					timeUnit: medication.frequency?.timeUnit,
					startedOn: medication.storedStartedOn,
					doseDates: doseDatesByMedication[medication.objectID] ?? []
				)
			}
		}
		return DoseScheduleAnalysis(medications: medications, interval: interval, asOf: asOf, calendar: calendar)
	}
}
