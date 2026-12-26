//
//  MedicationReminderService.swift
//  Samples
//
//  Copyright © 2026 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

import Common

/// Plans medication reminders from the saved settings and, when skipping is on, the doses recorded near now.
public enum MedicationReminderService {
	/// Call after the settings change, after a dose is recorded, changed or deleted, and when the app becomes active,
	/// so a skipped time gets its repeating reminder back once it has passed.
	public static func refresh(now: Date = Date(), preferences: MedicationReminderPreferences = .shared,
		scheduler: MedicationReminderScheduler = .shared, calendar: Calendar = .autoupdatingCurrent,
		completion: @escaping @Sendable (Error?) -> Void = { _ in }) {
		let settings: MedicationReminderSettings
		do { settings = try preferences.settings() } catch { completion(error); return }
		var doseDates: [Date] = []
		if settings.enabled && settings.skipAfterRecordedDose {
			do { doseDates = try recordedDoseDates(near: now) } catch {
				// Without the doses, keep every reminder rather than skip one wrongly.
				scheduler.replace(settings: settings, now: now, calendar: calendar) { _ in completion(error) }
				return
			}
		}
		scheduler.replace(settings: settings, doseDates: doseDates, now: now, calendar: calendar, completion: completion)
	}

	/// Variables read and written only on this queue.
	private static let observationQueue = DispatchQueue(label: "Introspective.medication-reminder-observer")
	nonisolated(unsafe) private static var observer: NSObjectProtocol?
	nonisolated(unsafe) private static var refreshScheduled = false

	/// Refreshes about a second after any saved change to doses, once for a burst of saves such as an import,
	/// and only while skipping is on, because otherwise doses don't change the plan.
	public static func observeDoseChanges(center: NotificationCenter = .default,
		preferences: MedicationReminderPreferences = .shared) {
		observationQueue.sync {
			guard observer == nil else { return }
			observer = center.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: nil) { notification in
				guard changesDoses(notification.userInfo) else { return }
				observationQueue.async {
					guard !refreshScheduled,
						let settings = try? preferences.settings(), settings.enabled, settings.skipAfterRecordedDose else { return }
					refreshScheduled = true
					observationQueue.asyncAfter(deadline: .now() + 1) {
						refreshScheduled = false
						refresh(preferences: preferences)
					}
				}
			}
		}
	}

	/// Reads only object IDs, whose entity is safe to read on the thread that posted the save.
	static func changesDoses(_ userInfo: [AnyHashable: Any]?) -> Bool {
		[NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey].contains { key in
			guard let objects = userInfo?[key] as? Set<NSManagedObject> else { return false }
			return objects.contains { $0.objectID.entity.name == MedicationDose.entityName }
		}
	}

	/// Dose times from `skipWindow` before `now` to a day after it, which covers every reminder time still ahead today.
	static func recordedDoseDates(near now: Date) throws -> [Date] {
		let start = now.addingTimeInterval(-MedicationReminderSettings.skipWindow) as NSDate
		let end = now.addingTimeInterval(24 * 60 * 60) as NSDate
		return try ActivityQuickRecorder.read { context, _ in
			let request = MedicationDose.fetchRequest()
			request.predicate = NSPredicate(format: "timestamp >= %@ AND timestamp <= %@", start, end)
			// The stored instant, without the display-time zone shift, as in DoseScheduleService.
			return try context.fetch(request).compactMap { $0.value(forKey: "timestamp") as? Date }
		}
	}
}
